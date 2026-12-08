-- ==============================================================================
-- CPCL TREASURY MANAGEMENT SYSTEM - DATABASE MIGRATION SCRIPT
-- Migration: Add Continuous SerialNumber Column to CashFlowCategories
-- Database: CPCL_CashFlow_Local / CPCL_CashFlow_Test
-- Target Server: Microsoft SQL Server 2016+ / Azure SQL
-- ==============================================================================
-- SAFETY NOTICE:
-- 1. This script modifies metadata in dbo.CashFlowCategories ONLY.
-- 2. It DOES NOT insert, update, or delete any records in dbo.CashFlowDailyValues.
-- 3. Existing CategoryIds and foreign key relationships are strictly preserved.
-- 4. Default mode is @DryRun = 1 (Reports proposed changes without committing).
--    Change @DryRun = 0 only after review and explicit user approval.
-- ==============================================================================

USE [CPCL_CashFlow_Local];
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;

DECLARE @DryRun BIT = 1;                     -- 1 = REPORT ONLY / VALIDATION, 0 = COMMIT AND APPLY CHANGES
DECLARE @Scheme VARCHAR(20) = 'DETAIL_ONLY'; -- Allowed values: 'DETAIL_ONLY' (1..55) or 'ALL_ROWS' (1..70)

PRINT '================================================================================';
PRINT 'CPCL TREASURY - SERIAL NUMBER MIGRATION';
PRINT 'Timestamp:   ' + CONVERT(VARCHAR(30), GETDATE(), 120);
PRINT 'Dry Run:     ' + CASE WHEN @DryRun = 1 THEN 'YES (Report / Validation Mode)' ELSE 'NO (LIVE APPLICATION MODE)' END;
PRINT 'Scheme:      ' + ISNULL(@Scheme, 'NULL');
PRINT '================================================================================';

-- ------------------------------------------------------------------------------
-- 1. Scheme Parameter Validation (Mandatory Step 0)
-- ------------------------------------------------------------------------------
IF @Scheme IS NULL OR @Scheme NOT IN ('DETAIL_ONLY', 'ALL_ROWS')
BEGIN
    RAISERROR('FATAL CONFIGURATION ERROR: Invalid @Scheme ''%s''. Allowed values are strictly ''DETAIL_ONLY'' and ''ALL_ROWS''. Execution aborted.', 16, 1, @Scheme);
    RETURN;
END;

-- ------------------------------------------------------------------------------
-- 2. SQL Server Version Compatibility Verification
-- ------------------------------------------------------------------------------
DECLARE @ProductVersion NVARCHAR(128) = CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(128));
DECLARE @MajorVersion INT = CAST(PARSENAME(@ProductVersion, 4) AS INT);
DECLARE @BuildNumber INT = CAST(PARSENAME(@ProductVersion, 2) AS INT);

PRINT '1. SQL Server Version & Compatibility Check:';
PRINT '   - Target Version: ' + CAST(SERVERPROPERTY('ProductVersion') AS VARCHAR(30)) + ' (' + CAST(SERVERPROPERTY('ProductLevel') AS VARCHAR(30)) + ') ' + CAST(SERVERPROPERTY('Edition') AS VARCHAR(50));

IF (@MajorVersion < 13) OR (@MajorVersion = 13 AND @BuildNumber < 4001)
BEGIN
    PRINT '   [NOTE] Target SQL Server major version < 13 (2016 SP1). Procedure updates will use backward-compatible ALTER PROCEDURE.';
END
ELSE
BEGIN
    PRINT '   [SUCCESS] Target SQL Server supports CREATE OR ALTER PROCEDURE (SQL Server 2016 SP1+ / 2017 / 2019 / 2022).';
END;

-- ------------------------------------------------------------------------------
-- 3. Pre-Flight Baseline Safety Check on CashFlowDailyValues
-- ------------------------------------------------------------------------------
DECLARE @BaselineDailyValuesCount INT;
SELECT @BaselineDailyValuesCount = COUNT(*) FROM dbo.CashFlowDailyValues;

PRINT '2. Pre-Flight Verification:';
PRINT '   - Current records in dbo.CashFlowDailyValues: ' + CAST(@BaselineDailyValuesCount AS VARCHAR(10));

IF @BaselineDailyValuesCount <> 74
BEGIN
    RAISERROR('FATAL SAFETY AUDIT: Expected exactly 74 records in dbo.CashFlowDailyValues, but found %d. Execution aborted to prevent inconsistent state.', 16, 1, @BaselineDailyValuesCount);
    RETURN;
END
ELSE
BEGIN
    PRINT '   [SUCCESS] dbo.CashFlowDailyValues baseline verified at exactly 74 records (including preserved Record 77).';
END;

-- ------------------------------------------------------------------------------
-- 4. Execution Block with Complete TRY / CATCH and Transaction Scope
-- ------------------------------------------------------------------------------
BEGIN TRY
    BEGIN TRANSACTION;

    -- A. Acquire Exclusive Application Lock for Migration
    DECLARE @LockResult INT;
    EXEC @LockResult = sp_getapplock 
        @Resource    = 'CPCL_CashFlow_CategoryMigration',
        @LockMode    = 'Exclusive',
        @LockOwner   = 'Transaction',
        @LockTimeout = 5000;

    IF @LockResult < 0
    BEGIN
        RAISERROR('Failed to acquire exclusive migration lock (Error %d). Another session may be modifying categories.', 16, 1, @LockResult);
    END;

    PRINT '   [SUCCESS] Exclusive application lock acquired.';

    -- B. Schema Alteration: Add SerialNumber Column (if not already present)
    IF NOT EXISTS (
        SELECT 1 
        FROM INFORMATION_SCHEMA.COLUMNS 
        WHERE TABLE_SCHEMA = 'dbo' 
          AND TABLE_NAME = 'CashFlowCategories' 
          AND COLUMN_NAME = 'SerialNumber'
    )
    BEGIN
        PRINT '3. Schema Change:';
        PRINT '   - Column SerialNumber does not exist. Adding SerialNumber INT NULL...';
        EXEC('ALTER TABLE dbo.CashFlowCategories ADD SerialNumber INT NULL;');
        PRINT '   [SUCCESS] Column SerialNumber added to dbo.CashFlowCategories.';
    END
    ELSE
    BEGIN
        PRINT '3. Schema Change:';
        PRINT '   - Column SerialNumber already exists in dbo.CashFlowCategories.';
    END;

    -- C. Reset all serial numbers to NULL before populating chosen scheme
    EXEC('UPDATE dbo.CashFlowCategories SET SerialNumber = NULL;');

    -- D. Populate Serial Numbers According to Selected Scheme
    IF @Scheme = 'DETAIL_ONLY'
    BEGIN
        -- Scheme A: Operational Detail rows receive continuous 1..55 sequence.
        -- Subtotals, totals, opening balance, closing balance and ratios remain NULL.
        EXEC('
        WITH RankedCategories AS (
            SELECT 
                CategoryId,
                ROW_NUMBER() OVER (
                    ORDER BY 
                        CASE SectionName 
                            WHEN ''Inflow'' THEN 1 
                            WHEN ''Outflow'' THEN 2 
                            WHEN ''Borrowing'' THEN 3 
                            ELSE 4 
                        END,
                        DisplayOrder,
                        CategoryId
                ) AS NewSNo
            FROM dbo.CashFlowCategories
            WHERE IsActive = 1
              AND RowType = ''Detail''
        )
        UPDATE c
        SET c.SerialNumber = rc.NewSNo
        FROM dbo.CashFlowCategories c
        INNER JOIN RankedCategories rc ON c.CategoryId = rc.CategoryId;
        ');

        PRINT '4. Populating Continuous Serial Numbers:';
        PRINT '   - Scheme: DETAIL_ONLY (1 to 55).';
        PRINT '   - Inflow Detail rows:    1 to 18';
        PRINT '   - Outflow Detail rows:  19 to 44';
        PRINT '   - Borrowing Detail rows: 45 to 55';
        PRINT '   - Subtotal, Total, Opening, Closing and Ratio rows set to NULL (unnumbered).';
    END
    ELSE IF @Scheme = 'ALL_ROWS'
    BEGIN
        -- Scheme B: All 70 active categories receive continuous 1..70 sequence.
        EXEC('
        WITH RankedCategories AS (
            SELECT 
                CategoryId,
                ROW_NUMBER() OVER (
                    ORDER BY 
                        CASE SectionName 
                            WHEN ''Inflow'' THEN 1 
                            WHEN ''Outflow'' THEN 2 
                            WHEN ''Borrowing'' THEN 3 
                            ELSE 4 
                        END,
                        DisplayOrder,
                        CategoryId
                ) AS NewSNo
            FROM dbo.CashFlowCategories
            WHERE IsActive = 1
        )
        UPDATE c
        SET c.SerialNumber = rc.NewSNo
        FROM dbo.CashFlowCategories c
        INNER JOIN RankedCategories rc ON c.CategoryId = rc.CategoryId;
        ');

        PRINT '4. Populating Continuous Serial Numbers:';
        PRINT '   - Scheme: ALL_ROWS (1 to 70 across all active categories).';
    END;

    -- E. Create or Verify Filtered Unique Index on SerialNumber
    PRINT '5. Index Validation & Creation:';
    DECLARE @IndexValid BIT = 0;

    IF EXISTS (
        SELECT 1 
        FROM sys.indexes i
        INNER JOIN sys.index_columns ic ON i.object_id = ic.object_id AND i.index_id = ic.index_id
        INNER JOIN sys.columns c ON ic.object_id = c.object_id AND ic.column_id = c.column_id
        WHERE i.object_id = OBJECT_ID('dbo.CashFlowCategories')
          AND i.name = 'UQ_CashFlowCategories_SerialNumber'
          AND i.is_unique = 1
          AND ic.key_ordinal = 1
          AND c.name = 'SerialNumber'
          AND i.has_filter = 1
          AND i.filter_definition LIKE '%[SerialNumber]%IS%NOT%NULL%'
          AND i.filter_definition LIKE '%[IsActive]%1%'
    )
    BEGIN
        SET @IndexValid = 1;
        PRINT '   [SUCCESS] Filtered unique index UQ_CashFlowCategories_SerialNumber exists and fully verified (Uniqueness=1, Key=SerialNumber, Filter=(SerialNumber IS NOT NULL AND IsActive = 1)).';
    END
    ELSE IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.CashFlowCategories') AND name = 'UQ_CashFlowCategories_SerialNumber')
    BEGIN
        PRINT '   [WARNING] Index UQ_CashFlowCategories_SerialNumber exists but has invalid definition. Re-creating index...';
        EXEC('DROP INDEX UQ_CashFlowCategories_SerialNumber ON dbo.CashFlowCategories;');
        SET @IndexValid = 0;
    END;

    IF @IndexValid = 0
    BEGIN
        EXEC('
        SET ANSI_NULLS ON;
        SET QUOTED_IDENTIFIER ON;
        CREATE UNIQUE NONCLUSTERED INDEX UQ_CashFlowCategories_SerialNumber
            ON dbo.CashFlowCategories (SerialNumber)
            WHERE SerialNumber IS NOT NULL AND IsActive = 1;
        ');
        PRINT '   [SUCCESS] Filtered unique index UQ_CashFlowCategories_SerialNumber created successfully.';
    END;

    -- --------------------------------------------------------------------------
    -- F. Rigorous Bidirectional Validation of Serial Numbers & Metadata
    -- --------------------------------------------------------------------------
    PRINT '6. Rigorous Bidirectional Post-Assignment Validation:';

    -- Temporary table to hold expected categories and serial numbers
    CREATE TABLE #ExpectedCategories (
        CategoryId INT PRIMARY KEY,
        ExpectedSNo INT,
        ExpectedSection VARCHAR(20),
        ExpectedRowType VARCHAR(20)
    );

    IF @Scheme = 'DETAIL_ONLY'
    BEGIN
        -- 18 Inflow Detail Categories
        INSERT INTO #ExpectedCategories VALUES (26, 1,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (27, 2,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (28, 3,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (29, 4,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (30, 5,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (31, 6,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (32, 7,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (33, 8,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (34, 9,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (35, 10, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (90, 11, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (91, 12, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (36, 13, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (37, 14, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (38, 15, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (39, 16, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (40, 17, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (41, 18, 'Inflow', 'Detail');

        -- 26 Outflow Detail Categories
        INSERT INTO #ExpectedCategories VALUES (46, 19, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (47, 20, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (48, 21, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (49, 22, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (50, 23, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (51, 24, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (52, 25, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (53, 26, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (54, 27, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (55, 28, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (56, 29, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (57, 30, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (92, 31, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (93, 32, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (58, 33, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (59, 34, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (60, 35, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (61, 36, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (62, 37, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (63, 38, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (64, 39, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (65, 40, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (66, 41, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (67, 42, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (68, 43, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (69, 44, 'Outflow', 'Detail');

        -- 11 Borrowing Detail Categories
        INSERT INTO #ExpectedCategories VALUES (72, 45, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (73, 46, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (74, 47, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (76, 48, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (77, 49, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (94, 50, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (95, 51, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (81, 52, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (82, 53, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (85, 54, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (86, 55, 'Borrowing', 'Detail');
    END
    ELSE IF @Scheme = 'ALL_ROWS'
    BEGIN
        -- All 70 active categories in exact display order
        INSERT INTO #ExpectedCategories VALUES (20, 1,  'Inflow', 'Opening');
        INSERT INTO #ExpectedCategories VALUES (26, 2,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (27, 3,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (28, 4,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (29, 5,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (30, 6,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (31, 7,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (32, 8,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (33, 9,  'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (34, 10, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (35, 11, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (90, 12, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (91, 13, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (36, 14, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (37, 15, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (38, 16, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (39, 17, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (40, 18, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (41, 19, 'Inflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (42, 20, 'Inflow', 'Total');
        INSERT INTO #ExpectedCategories VALUES (46, 21, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (47, 22, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (48, 23, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (49, 24, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (50, 25, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (51, 26, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (52, 27, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (53, 28, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (54, 29, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (55, 30, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (56, 31, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (57, 32, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (92, 33, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (93, 34, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (58, 35, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (59, 36, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (60, 37, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (61, 38, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (62, 39, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (63, 40, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (64, 41, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (65, 42, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (66, 43, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (67, 44, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (68, 45, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (69, 46, 'Outflow', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (70, 47, 'Outflow', 'Total');
        INSERT INTO #ExpectedCategories VALUES (71, 48, 'Borrowing', 'Closing');
        INSERT INTO #ExpectedCategories VALUES (72, 49, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (73, 50, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (74, 51, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (75, 52, 'Borrowing', 'Subtotal');
        INSERT INTO #ExpectedCategories VALUES (76, 53, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (77, 54, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (94, 55, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (95, 56, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (78, 57, 'Borrowing', 'Subtotal');
        INSERT INTO #ExpectedCategories VALUES (79, 58, 'Borrowing', 'Subtotal');
        INSERT INTO #ExpectedCategories VALUES (80, 59, 'Borrowing', 'Subtotal');
        INSERT INTO #ExpectedCategories VALUES (81, 60, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (82, 61, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (83, 62, 'Borrowing', 'Subtotal');
        INSERT INTO #ExpectedCategories VALUES (84, 63, 'Borrowing', 'Subtotal');
        INSERT INTO #ExpectedCategories VALUES (85, 64, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (86, 65, 'Borrowing', 'Detail');
        INSERT INTO #ExpectedCategories VALUES (87, 66, 'Borrowing', 'Subtotal');
        INSERT INTO #ExpectedCategories VALUES (88, 67, 'Borrowing', 'Total');
        INSERT INTO #ExpectedCategories VALUES (89, 68, 'Borrowing', 'Ratio');
        INSERT INTO #ExpectedCategories VALUES (98, 69, 'Borrowing', 'Subtotal');
        INSERT INTO #ExpectedCategories VALUES (99, 70, 'Borrowing', 'Ratio');
    END;

    -- Aggregate Validation Variables
    DECLARE @TotalAssigned INT;
    DECLARE @MinSNo INT;
    DECLARE @MaxSNo INT;
    DECLARE @DuplicateCount INT;
    DECLARE @ExpectedCount INT;

    SELECT @ExpectedCount = COUNT(*) FROM #ExpectedCategories;

    CREATE TABLE #AuditSummary (
        TotalAssigned INT,
        MinSNo INT,
        MaxSNo INT,
        DuplicateCount INT
    );

    EXEC('
    INSERT INTO #AuditSummary (TotalAssigned, MinSNo, MaxSNo, DuplicateCount)
    SELECT 
        COUNT(SerialNumber),
        ISNULL(MIN(SerialNumber), 0),
        ISNULL(MAX(SerialNumber), 0),
        (
            SELECT COUNT(*)
            FROM (
                SELECT SerialNumber
                FROM dbo.CashFlowCategories
                WHERE SerialNumber IS NOT NULL AND IsActive = 1
                GROUP BY SerialNumber
                HAVING COUNT(*) > 1
            ) dupes
        )
    FROM dbo.CashFlowCategories
    WHERE IsActive = 1;
    ');

    SELECT 
        @TotalAssigned  = TotalAssigned,
        @MinSNo         = MinSNo,
        @MaxSNo         = MaxSNo,
        @DuplicateCount = DuplicateCount
    FROM #AuditSummary;

    DROP TABLE #AuditSummary;

    PRINT '   - Total rows assigned SerialNumber: ' + CAST(@TotalAssigned AS VARCHAR(10)) + ' (Expected: ' + CAST(@ExpectedCount AS VARCHAR(10)) + ')';
    PRINT '   - Minimum SerialNumber:             ' + CAST(@MinSNo AS VARCHAR(10)) + ' (Expected: 1)';
    PRINT '   - Maximum SerialNumber:             ' + CAST(@MaxSNo AS VARCHAR(10)) + ' (Expected: ' + CAST(@ExpectedCount AS VARCHAR(10)) + ')';
    PRINT '   - Duplicate SerialNumber Count:     ' + CAST(@DuplicateCount AS VARCHAR(10)) + ' (Expected: 0)';

    -- Check 1: Duplicate check
    IF @DuplicateCount > 0
    BEGIN
        RAISERROR('FATAL AUDIT FAILURE: %d duplicate SerialNumbers detected.', 16, 1, @DuplicateCount);
    END;

    -- Check 2: Exact assigned count check
    IF @TotalAssigned <> @ExpectedCount
    BEGIN
        RAISERROR('FATAL AUDIT FAILURE: Total assigned count %d does not match expected count %d for scheme ''%s''.', 16, 1, @TotalAssigned, @ExpectedCount, @Scheme);
    END;

    -- Check 3: Strict min/max boundary check
    IF @MinSNo <> 1 OR @MaxSNo <> @ExpectedCount
    BEGIN
        RAISERROR('FATAL AUDIT FAILURE: Sequence boundary mismatch. Min=%d (Expected 1), Max=%d (Expected %d).', 16, 1, @MinSNo, @MaxSNo, @ExpectedCount);
    END;

    -- Check 4: Continuity gap check
    IF (@MaxSNo - @MinSNo + 1) <> @TotalAssigned
    BEGIN
        RAISERROR('FATAL AUDIT FAILURE: SerialNumber sequence contains gaps or is not strictly continuous.', 16, 1);
    END;

    -- Check 5: DIRECTION 1 Validation - CategoryId, ExpectedSNo, ExpectedSection, ExpectedRowType
    DECLARE @Direction1Mismatches INT = 0;
    EXEC sp_executesql N'
        SELECT @cnt = COUNT(*)
        FROM #ExpectedCategories e
        LEFT JOIN dbo.CashFlowCategories c ON e.CategoryId = c.CategoryId AND c.IsActive = 1
        WHERE c.SerialNumber IS NULL 
           OR c.SerialNumber <> e.ExpectedSNo
           OR c.SectionName <> e.ExpectedSection
           OR c.RowType <> e.ExpectedRowType;',
        N'@cnt INT OUTPUT',
        @cnt = @Direction1Mismatches OUTPUT;

    IF @Direction1Mismatches > 0
    BEGIN
        RAISERROR('FATAL AUDIT FAILURE: Direction 1 validation failed. %d expected categories are missing or have mismatched SerialNumber, SectionName, or RowType.', 16, 1, @Direction1Mismatches);
    END
    ELSE
    BEGIN
        PRINT '   [SUCCESS] Direction 1: All ' + CAST(@ExpectedCount AS VARCHAR(10)) + ' expected categories match CategoryId, SerialNumber, SectionName, and RowType.';
    END;

    -- Check 6: DIRECTION 2 Validation - No unexpected active category has a SerialNumber assigned
    DECLARE @Direction2Unexpected INT = 0;
    EXEC sp_executesql N'
        SELECT @cnt = COUNT(*)
        FROM dbo.CashFlowCategories c
        WHERE c.IsActive = 1
          AND c.SerialNumber IS NOT NULL
          AND c.CategoryId NOT IN (SELECT CategoryId FROM #ExpectedCategories);',
        N'@cnt INT OUTPUT',
        @cnt = @Direction2Unexpected OUTPUT;

    IF @Direction2Unexpected > 0
    BEGIN
        RAISERROR('FATAL AUDIT FAILURE: Direction 2 validation failed. %d categories have unexpected SerialNumbers assigned.', 16, 1, @Direction2Unexpected);
    END
    ELSE
    BEGIN
        PRINT '   [SUCCESS] Direction 2: Zero unexpected categories have SerialNumbers assigned.';
    END;

    -- Check 7: Inactive Category Safety - No inactive category has a SerialNumber assigned
    DECLARE @InactiveWithSNo INT = 0;
    EXEC sp_executesql N'
        SELECT @cnt = COUNT(*)
        FROM dbo.CashFlowCategories
        WHERE IsActive = 0 AND SerialNumber IS NOT NULL;',
        N'@cnt INT OUTPUT',
        @cnt = @InactiveWithSNo OUTPUT;

    IF @InactiveWithSNo > 0
    BEGIN
        RAISERROR('FATAL AUDIT FAILURE: %d inactive categories have non-null SerialNumbers.', 16, 1, @InactiveWithSNo);
    END
    ELSE
    BEGIN
        PRINT '   [SUCCESS] Inactive category check: Zero inactive categories have SerialNumbers.';
    END;

    -- Check 8: For DETAIL_ONLY, ensure all 15 Non-Detail categories remain NULL
    IF @Scheme = 'DETAIL_ONLY'
    BEGIN
        DECLARE @NonDetailWithSNo INT = 0;
        EXEC sp_executesql N'
            SELECT @cnt = COUNT(*)
            FROM dbo.CashFlowCategories
            WHERE IsActive = 1 AND RowType <> ''Detail'' AND SerialNumber IS NOT NULL;',
            N'@cnt INT OUTPUT',
            @cnt = @NonDetailWithSNo OUTPUT;

        IF @NonDetailWithSNo > 0
        BEGIN
            RAISERROR('FATAL AUDIT FAILURE: %d non-detail (subtotal/opening/closing/ratio) rows have non-null SerialNumbers in DETAIL_ONLY scheme.', 16, 1, @NonDetailWithSNo);
        END
        ELSE
        BEGIN
            PRINT '   [SUCCESS] Non-detail check: All 15 subtotal/total/opening/closing/ratio rows remain unnumbered (NULL).';
        END;
    END;

    DROP TABLE #ExpectedCategories;

    -- Check 9: Verify CashFlowDailyValues record count is completely untouched
    DECLARE @PostDailyValuesCount INT;
    SELECT @PostDailyValuesCount = COUNT(*) FROM dbo.CashFlowDailyValues;

    IF @PostDailyValuesCount <> @BaselineDailyValuesCount
    BEGIN
        RAISERROR('FATAL SAFETY VIOLATION: CashFlowDailyValues count changed from %d to %d. Modifying operational financial data is strictly forbidden.', 16, 1, @BaselineDailyValuesCount, @PostDailyValuesCount);
    END
    ELSE
    BEGIN
        PRINT '   [SUCCESS] Zero modification to dbo.CashFlowDailyValues confirmed (' + CAST(@PostDailyValuesCount AS VARCHAR(10)) + ' records).';
    END;

    -- --------------------------------------------------------------------------
    -- G. Update Stored Procedures
    -- --------------------------------------------------------------------------
    PRINT '7. Stored Procedure Synchronization:';

    -- Procedure 1: usp_CashFlow_GetCategories
    PRINT '   - Synchronizing dbo.usp_CashFlow_GetCategories to return SerialNumber...';
    IF NOT EXISTS (SELECT 1 FROM sys.procedures WHERE name = 'usp_CashFlow_GetCategories' AND schema_id = SCHEMA_ID('dbo'))
    BEGIN
        EXEC('CREATE PROCEDURE dbo.usp_CashFlow_GetCategories AS BEGIN SET NOCOUNT ON; END;');
    END;

    EXEC('
    ALTER PROCEDURE dbo.usp_CashFlow_GetCategories
    AS
    BEGIN
        SET NOCOUNT ON;

        SELECT
            CategoryId,
            CategoryName,
            SectionName,
            DisplayOrder,
            RowType,
            SerialNumber
        FROM dbo.CashFlowCategories
        WHERE IsActive = 1
        ORDER BY 
            CASE SectionName 
                WHEN N''Inflow'' THEN 1 
                WHEN N''Outflow'' THEN 2 
                WHEN N''Borrowing'' THEN 3 
                ELSE 4 
            END,
            DisplayOrder,
            CategoryId;
    END;
    ');

    -- Procedure 2: usp_CashFlow_GetStatementGrid
    PRINT '   - Synchronizing dbo.usp_CashFlow_GetStatementGrid to project SerialNumber...';
    IF NOT EXISTS (SELECT 1 FROM sys.procedures WHERE name = 'usp_CashFlow_GetStatementGrid' AND schema_id = SCHEMA_ID('dbo'))
    BEGIN
        EXEC('CREATE PROCEDURE dbo.usp_CashFlow_GetStatementGrid AS BEGIN SET NOCOUNT ON; END;');
    END;

    EXEC('
    ALTER PROCEDURE dbo.usp_CashFlow_GetStatementGrid
        @FinancialYearId INT,
        @FromDate        DATE,
        @ToDate          DATE,
        @ValueType       VARCHAR(12) = NULL
    AS
    BEGIN
        SET NOCOUNT ON;

        -- Detail rows with RowVersion projected as varbinary(8)
        SELECT
            c.CategoryId,
            c.CategoryName,
            c.SectionName,
            c.DisplayOrder,
            c.RowType,
            c.SerialNumber,
            d.EntryDate,
            ISNULL(d.ValueType, ISNULL(@ValueType, ''Actual'')) AS ValueType,
            d.Amount,
            CAST(d.[RowVersion] AS VARBINARY(8)) AS [RowVersion]
        FROM dbo.CashFlowCategories c
        LEFT JOIN dbo.CashFlowDailyValues d
            ON  d.CategoryId       = c.CategoryId
            AND d.FinancialYearId  = @FinancialYearId
            AND (@ValueType IS NULL OR @ValueType = ''All'' OR d.ValueType = @ValueType)
            AND d.EntryDate       >= @FromDate
            AND d.EntryDate       <= @ToDate
        WHERE c.IsActive = 1
          AND c.RowType  = ''Detail''

        UNION ALL

        -- Dynamic Section Total for Inflow (Category 42)
        SELECT
            42,
            ''Total Cash Inflow'',
            ''Inflow'',
            999,
            ''Total'',
            (SELECT SerialNumber FROM dbo.CashFlowCategories WHERE CategoryId = 42),
            d.EntryDate,
            d.ValueType,
            SUM(d.Amount),
            NULL AS [RowVersion]
        FROM dbo.CashFlowDailyValues d
        INNER JOIN dbo.CashFlowCategories c
            ON  c.CategoryId = d.CategoryId
            AND c.SectionName = ''Inflow''
            AND c.IsActive    = 1
            AND c.RowType     = ''Detail''
        WHERE d.FinancialYearId = @FinancialYearId
          AND (@ValueType IS NULL OR @ValueType = ''All'' OR d.ValueType = @ValueType)
          AND d.EntryDate      >= @FromDate
          AND d.EntryDate      <= @ToDate
        GROUP BY d.EntryDate, d.ValueType

        UNION ALL

        -- Dynamic Section Total for Outflow (Category 70)
        SELECT
            70,
            ''Total Cash Outflow'',
            ''Outflow'',
            999,
            ''Total'',
            (SELECT SerialNumber FROM dbo.CashFlowCategories WHERE CategoryId = 70),
            d.EntryDate,
            d.ValueType,
            SUM(d.Amount),
            NULL AS [RowVersion]
        FROM dbo.CashFlowDailyValues d
        INNER JOIN dbo.CashFlowCategories c
            ON  c.CategoryId = d.CategoryId
            AND c.SectionName = ''Outflow''
            AND c.IsActive    = 1
            AND c.RowType     = ''Detail''
        WHERE d.FinancialYearId = @FinancialYearId
          AND (@ValueType IS NULL OR @ValueType = ''All'' OR d.ValueType = @ValueType)
          AND d.EntryDate      >= @FromDate
          AND d.EntryDate      <= @ToDate
        GROUP BY d.EntryDate, d.ValueType

        UNION ALL

        -- Non-Detail Categories (Subtotal, Total, Ratio in Borrowing or elsewhere)
        SELECT
            c.CategoryId,
            c.CategoryName,
            c.SectionName,
            c.DisplayOrder,
            c.RowType,
            c.SerialNumber,
            d.EntryDate,
            ISNULL(d.ValueType, ISNULL(@ValueType, ''Actual'')) AS ValueType,
            d.Amount,
            CAST(d.[RowVersion] AS VARBINARY(8)) AS [RowVersion]
        FROM dbo.CashFlowCategories c
        LEFT JOIN dbo.CashFlowDailyValues d
            ON  d.CategoryId       = c.CategoryId
            AND d.FinancialYearId  = @FinancialYearId
            AND (@ValueType IS NULL OR @ValueType = ''All'' OR d.ValueType = @ValueType)
            AND d.EntryDate       >= @FromDate
            AND d.EntryDate       <= @ToDate
        WHERE c.IsActive = 1
          AND c.RowType <> ''Detail''
          AND c.CategoryId NOT IN (42, 70)

        ORDER BY SectionName, DisplayOrder, CategoryId, EntryDate;
    END;
    ');

    PRINT '   [SUCCESS] Stored procedures synchronized successfully.';

    -- --------------------------------------------------------------------------
    -- H. Output Result Set for Review (Mandatory Requirement)
    -- --------------------------------------------------------------------------
    PRINT '8. Generating Review Result Set:';
    EXEC('
    SELECT 
        CategoryId,
        CategoryName,
        SectionName,
        DisplayOrder,
        RowType,
        SerialNumber
    FROM dbo.CashFlowCategories
    WHERE IsActive = 1
    ORDER BY 
        CASE SectionName 
            WHEN ''Inflow'' THEN 1 
            WHEN ''Outflow'' THEN 2 
            WHEN ''Borrowing'' THEN 3 
            ELSE 4 
        END, 
        DisplayOrder, 
        CategoryId;
    ');

    -- --------------------------------------------------------------------------
    -- I. Safe Rollback on @DryRun = 1 or Commit on @DryRun = 0
    -- --------------------------------------------------------------------------
    IF @DryRun = 1
    BEGIN
        ROLLBACK TRANSACTION;
        PRINT '================================================================================';
        PRINT 'DRY RUN COMPLETE: Transaction rolled back successfully.';
        PRINT 'Zero permanent changes applied to CPCL_CashFlow_Local.';
        PRINT 'To apply these changes permanently after review, execute with @DryRun = 0.';
        PRINT '================================================================================';
    END
    ELSE
    BEGIN
        COMMIT TRANSACTION;
        PRINT '================================================================================';
        PRINT 'MIGRATION COMPLETE: Transaction committed successfully.';
        PRINT 'dbo.CashFlowCategories schema, serial numbers, and procedures updated.';
        PRINT '================================================================================';
    END;

END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
    BEGIN
        ROLLBACK TRANSACTION;
    END;

    DECLARE @ErrorMessage NVARCHAR(4000) = ERROR_MESSAGE();
    DECLARE @ErrorLine INT = ERROR_LINE();

    PRINT '================================================================================';
    PRINT 'MIGRATION FAILED - TRANSACTION ROLLED BACK AUTOMATICALLY';
    PRINT 'Error Message: ' + @ErrorMessage;
    PRINT 'Error Line:    ' + CAST(@ErrorLine AS VARCHAR(10));
    PRINT '================================================================================';

    THROW;
END CATCH;
GO
