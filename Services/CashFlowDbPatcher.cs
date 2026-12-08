using System.Data;
using Microsoft.Data.SqlClient;

namespace DotNetMvcTest.Services;

/// <summary>
/// Idempotent database patcher that ensures the database schema and stored procedures
/// for Cash Flow allow optional Remark on batch save and audit logging.
/// </summary>
public static class CashFlowDbPatcher
{
    public static async Task PatchAsync(IServiceProvider services)
    {
        var config = services.GetRequiredService<IConfiguration>();
        var logger = services.GetRequiredService<ILoggerFactory>().CreateLogger("CashFlowDbPatcher");

        var connectionString = config.GetConnectionString("CashFlowDb");
        if (string.IsNullOrWhiteSpace(connectionString))
        {
            logger.LogWarning("Cannot patch database: CashFlowDb connection string is not configured.");
            return;
        }

        try
        {
            await using var connection = new SqlConnection(connectionString);
            await connection.OpenAsync();

            // 1. Ensure Remark column in CashFlowAuditLog allows NULL
            const string alterColumnSql = @"
                IF EXISTS (
                    SELECT 1 
                    FROM sys.columns c
                    INNER JOIN sys.tables t ON c.object_id = t.object_id
                    WHERE t.name = 'CashFlowAuditLog' AND c.name = 'Remark' AND c.is_nullable = 0
                )
                BEGIN
                    ALTER TABLE dbo.CashFlowAuditLog ALTER COLUMN Remark NVARCHAR(1000) NULL;
                END";

            await using (var cmd = new SqlCommand(alterColumnSql, connection))
            {
                await cmd.ExecuteNonQueryAsync();
            }

            // 2. Ensure TREPS and HDFC TAX CARD categories exist in dbo.CashFlowCategories for Inflow, Outflow, and Borrowings
            const string seedCategoriesSql = @"
                IF EXISTS (SELECT 1 FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = 'CashFlowCategories')
                BEGIN
                    SET IDENTITY_INSERT dbo.CashFlowCategories ON;

                    IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowCategories WHERE CategoryId = 90)
                        INSERT INTO dbo.CashFlowCategories (CategoryId, CategoryName, SectionName, DisplayOrder, RowType, IsActive)
                        VALUES (90, N'TREPS', N'Inflow', 93, N'Detail', 1);

                    IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowCategories WHERE CategoryId = 91)
                        INSERT INTO dbo.CashFlowCategories (CategoryId, CategoryName, SectionName, DisplayOrder, RowType, IsActive)
                        VALUES (91, N'HDFC TAX CARD', N'Inflow', 96, N'Detail', 1);

                    IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowCategories WHERE CategoryId = 92)
                        INSERT INTO dbo.CashFlowCategories (CategoryId, CategoryName, SectionName, DisplayOrder, RowType, IsActive)
                        VALUES (92, N'TREPS', N'Outflow', 113, N'Detail', 1);

                    IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowCategories WHERE CategoryId = 93)
                        INSERT INTO dbo.CashFlowCategories (CategoryId, CategoryName, SectionName, DisplayOrder, RowType, IsActive)
                        VALUES (93, N'HDFC TAX CARD', N'Outflow', 116, N'Detail', 1);

                    IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowCategories WHERE CategoryId = 94)
                        INSERT INTO dbo.CashFlowCategories (CategoryId, CategoryName, SectionName, DisplayOrder, RowType, IsActive)
                        VALUES (94, N'TREPS', N'Borrowing', 63, N'Detail', 1);

                    IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowCategories WHERE CategoryId = 95)
                        INSERT INTO dbo.CashFlowCategories (CategoryId, CategoryName, SectionName, DisplayOrder, RowType, IsActive)
                        VALUES (95, N'HDFC TAX CARD', N'Borrowing', 66, N'Detail', 1);

                    -- Synthetic calculated and ratio rows (Phase 5)
                    IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowCategories WHERE CategoryId = 20)
                        INSERT INTO dbo.CashFlowCategories (CategoryId, CategoryName, SectionName, DisplayOrder, RowType, IsActive)
                        VALUES (20, N'OPENING BALANCE', N'Inflow', 1, N'Opening', 1);

                    IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowCategories WHERE CategoryId = 71)
                        INSERT INTO dbo.CashFlowCategories (CategoryId, CategoryName, SectionName, DisplayOrder, RowType, IsActive)
                        VALUES (71, N'CLOSING BALANCE', N'Borrowing', 1, N'Closing', 1);

                    IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowCategories WHERE CategoryId = 98)
                        INSERT INTO dbo.CashFlowCategories (CategoryId, CategoryName, SectionName, DisplayOrder, RowType, IsActive)
                        VALUES (98, N'Short Term Borrowing - WCDL exl TREPS', N'Borrowing', 996, N'Subtotal', 1);

                    IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowCategories WHERE CategoryId = 99)
                        INSERT INTO dbo.CashFlowCategories (CategoryId, CategoryName, SectionName, DisplayOrder, RowType, IsActive)
                        VALUES (99, N'SBI UTILISATION FOR THE QUARTER AS ON DATE', N'Borrowing', 997, N'Ratio', 1);

                    SET IDENTITY_INSERT dbo.CashFlowCategories OFF;
                END";

            await using (var cmd = new SqlCommand(seedCategoriesSql, connection))
            {
                await cmd.ExecuteNonQueryAsync();
            }

            // 3. Ensure usp_CashFlow_SaveBatch has optional @Remark and no mandatory remark validation
            const string updateProcedureSql = @"
CREATE OR ALTER PROCEDURE dbo.usp_CashFlow_SaveBatch
    @FinancialYearId  INT,
    @PrNumber         NVARCHAR(100),
    @Remark           NVARCHAR(1000) = NULL,
    @ModifiedByUserId NVARCHAR(450),
    @ModifiedByEmail  NVARCHAR(256),
    @BatchId          UNIQUEIDENTIFIER,
    @Cells            dbo.CashFlowCellSaveType READONLY
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    -- -----------------------------------------------------------------
    -- 1. Pre-Transaction Validations
    -- -----------------------------------------------------------------
    IF @FinancialYearId <= 0
        THROW 50003, 'Invalid FinancialYearId. Must be greater than zero.', 1;

    IF LTRIM(RTRIM(ISNULL(@PrNumber, ''))) = ''
        THROW 50003, 'PR number is mandatory.', 1;

    -- NOTE: Remark is optional. Mandatory check removed per CPCL specifications.

    IF LTRIM(RTRIM(ISNULL(@ModifiedByUserId, ''))) = '' OR LTRIM(RTRIM(ISNULL(@ModifiedByEmail, ''))) = ''
        THROW 50003, 'Authenticated identity context is required. Save rejected.', 1;

    IF NOT EXISTS (SELECT 1 FROM @Cells)
        THROW 50004, 'Submission batch is empty. No cells provided.', 1;

    -- Reject duplicate cells within submission
    IF EXISTS (
        SELECT CategoryId, EntryDate, ValueType 
        FROM @Cells 
        GROUP BY CategoryId, EntryDate, ValueType 
        HAVING COUNT(*) > 1
    )
        THROW 50003, 'Duplicate cell entries detected in submission batch.', 1;

    -- Validate FY Date Range
    DECLARE @FyStart DATE, @FyEnd DATE;
    SELECT @FyStart = StartDate, @FyEnd = EndDate 
    FROM dbo.CashFlowFinancialYears 
    WHERE FinancialYearId = @FinancialYearId;

    IF @FyStart IS NULL
        THROW 50003, 'Financial year does not exist.', 1;

    IF EXISTS (
        SELECT 1 FROM @Cells 
        WHERE EntryDate < @FyStart OR EntryDate > @FyEnd
    )
        THROW 50003, 'One or more cell dates fall outside the financial year boundaries.', 1;

    -- Validate Categories: Must exist, be active, and be 'Detail' type
    IF EXISTS (
        SELECT 1 
        FROM @Cells c
        LEFT JOIN dbo.CashFlowCategories cat ON c.CategoryId = cat.CategoryId
        WHERE cat.CategoryId IS NULL 
           OR cat.IsActive = 0 
           OR cat.RowType <> 'Detail'
    )
        THROW 50003, 'Only active Detail categories can be modified. Formula rows cannot be edited.', 1;

    -- Validate ValueType
    IF EXISTS (
        SELECT 1 FROM @Cells 
        WHERE ValueType NOT IN ('Actual', 'Projected')
    )
        THROW 50003, 'Invalid ValueType. Must be Actual or Projected.', 1;

    -- Validate Negative Values (Negative values not permitted for Detail lines)
    IF EXISTS (
        SELECT 1 FROM @Cells 
        WHERE NewAmount IS NOT NULL AND NewAmount < 0
    )
        THROW 50005, 'Negative amounts are not permitted for Cash Flow detail entries.', 1;

    -- -----------------------------------------------------------------
    -- 2. Atomic Transaction Execution
    -- -----------------------------------------------------------------
    BEGIN TRY
        BEGIN TRANSACTION;

        -- Concurrency Check: Stale Existing Rows
        IF EXISTS (
            SELECT 1 
            FROM @Cells c
            INNER JOIN dbo.CashFlowDailyValues d WITH (UPDLOCK, HOLDLOCK)
                ON d.FinancialYearId = @FinancialYearId
               AND d.CategoryId = c.CategoryId
               AND d.EntryDate = c.EntryDate
               AND d.ValueType = c.ValueType
            WHERE c.RowVersion IS NULL 
               OR d.[RowVersion] <> c.RowVersion
        )
        BEGIN
            THROW 50001, 'Concurrency conflict: One or more records have been updated by another user since you loaded the statement.', 1;
        END

        -- Concurrency Check: Concurrent New Rows (RowVersion IS NULL but row was inserted concurrently)
        IF EXISTS (
            SELECT 1 
            FROM @Cells c
            INNER JOIN dbo.CashFlowDailyValues d WITH (UPDLOCK, HOLDLOCK)
                ON d.FinancialYearId = @FinancialYearId
               AND d.CategoryId = c.CategoryId
               AND d.EntryDate = c.EntryDate
               AND d.ValueType = c.ValueType
            WHERE c.RowVersion IS NULL
        )
        BEGIN
            THROW 50002, 'Concurrency conflict: A value for one or more cells was inserted by another user.', 1;
        END

        -- Identify genuinely changed cells vs identical submissions (no-op auditing filter)
        DECLARE @Diff TABLE
        (
            CategoryId INT           NOT NULL,
            EntryDate  DATE          NOT NULL,
            ValueType  VARCHAR(12)   NOT NULL,
            OldAmount  DECIMAL(19,4) NULL,
            NewAmount  DECIMAL(19,4) NULL,
            IsExisting BIT           NOT NULL,
            HasChanged BIT           NOT NULL
        );

        INSERT INTO @Diff (CategoryId, EntryDate, ValueType, OldAmount, NewAmount, IsExisting, HasChanged)
        SELECT 
            c.CategoryId,
            c.EntryDate,
            c.ValueType,
            d.Amount AS OldAmount,
            c.NewAmount,
            CASE WHEN d.CashFlowDailyValueId IS NOT NULL THEN 1 ELSE 0 END,
            CASE 
                WHEN d.Amount IS NULL AND c.NewAmount IS NULL THEN 0
                WHEN d.Amount IS NULL AND c.NewAmount IS NOT NULL THEN 1
                WHEN d.Amount IS NOT NULL AND c.NewAmount IS NULL THEN 1
                WHEN d.Amount <> c.NewAmount THEN 1
                ELSE 0
            END AS HasChanged
        FROM @Cells c
        LEFT JOIN dbo.CashFlowDailyValues d WITH (UPDLOCK, HOLDLOCK)
            ON d.FinancialYearId = @FinancialYearId
           AND d.CategoryId = c.CategoryId
           AND d.EntryDate = c.EntryDate
           AND d.ValueType = c.ValueType;

        -- 1. UPDATE existing changed rows
        UPDATE d
        SET 
            d.Amount = diff.NewAmount,
            d.UpdatedAt = SYSUTCDATETIME()
        FROM dbo.CashFlowDailyValues d
        INNER JOIN @Diff diff
            ON d.FinancialYearId = @FinancialYearId
           AND d.CategoryId = diff.CategoryId
           AND d.EntryDate = diff.EntryDate
           AND d.ValueType = diff.ValueType
        WHERE diff.IsExisting = 1 
          AND diff.HasChanged = 1;

        -- 2. INSERT new changed rows (skip inserting if new cell is NULL -> NULL)
        INSERT INTO dbo.CashFlowDailyValues
        (
            FinancialYearId,
            CategoryId,
            EntryDate,
            ValueType,
            Amount,
            CreatedAt,
            UpdatedAt
        )
        SELECT 
            @FinancialYearId,
            diff.CategoryId,
            diff.EntryDate,
            diff.ValueType,
            diff.NewAmount,
            SYSUTCDATETIME(),
            SYSUTCDATETIME()
        FROM @Diff diff
        WHERE diff.IsExisting = 0 
          AND diff.HasChanged = 1;

        -- 3. INSERT Audit entries strictly for rows that actually changed
        INSERT INTO dbo.CashFlowAuditLog
        (
            BatchId,
            FinancialYearId,
            CategoryId,
            EntryDate,
            ValueType,
            OldAmount,
            NewAmount,
            PrNumber,
            Remark,
            ModifiedByUserId,
            ModifiedByEmail,
            ModifiedAtUtc
        )
        SELECT 
            @BatchId,
            @FinancialYearId,
            CategoryId,
            EntryDate,
            ValueType,
            OldAmount,
            NewAmount,
            @PrNumber,
            @Remark,
            @ModifiedByUserId,
            @ModifiedByEmail,
            SYSUTCDATETIME()
        FROM @Diff
        WHERE HasChanged = 1;

        DECLARE @RowsModified INT;
        SELECT @RowsModified = COUNT(*) FROM @Diff WHERE HasChanged = 1;

        COMMIT TRANSACTION;

        -- Return modified count and batch ID
        SELECT 
            @RowsModified AS RowsModified, 
            @BatchId AS BatchId;

    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;
    END CATCH
END";

            await using (var cmd = new SqlCommand(updateProcedureSql, connection))
            {
                await cmd.ExecuteNonQueryAsync();
            }

            logger.LogInformation("CashFlowDbPatcher: Successfully ensured Remark column is nullable and usp_CashFlow_SaveBatch has optional Remark.");
        }
        catch (Exception ex)
        {
            logger.LogError(ex, "CashFlowDbPatcher: Error occurred while patching CashFlowDb.");
        }
    }
}

