-- ============================================================================
-- CPCL TREASURY MANAGEMENT — TEAM A PROJECTED MASTER TABLE MIGRATION
-- Creates dbo.FinTeamProjectedMaster for Team A projected values
-- Updates dbo.usp_CashFlow_GetProjectedAmounts to query FinTeamProjectedMaster
-- Preserves all existing tables, categories, financial years, and audit logs.
-- ============================================================================

USE [CPCL_CashFlow_Local];
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRANSACTION;

BEGIN TRY
    IF OBJECT_ID('dbo.FinTeamProjectedMaster', 'U') IS NULL
    BEGIN
        CREATE TABLE dbo.FinTeamProjectedMaster
        (
            ProjectedMasterId BIGINT IDENTITY(1,1) NOT NULL
                CONSTRAINT PK_FinTeamProjectedMaster PRIMARY KEY CLUSTERED,
            FinancialYearId   INT NOT NULL
                CONSTRAINT FK_FinTeamProjectedMaster_FinancialYears
                FOREIGN KEY REFERENCES dbo.CashFlowFinancialYears(FinancialYearId),
            CategoryId        INT NOT NULL
                CONSTRAINT FK_FinTeamProjectedMaster_Categories
                FOREIGN KEY REFERENCES dbo.CashFlowCategories(CategoryId),
            EntryDate         DATE NOT NULL,
            ProjectedAmount   DECIMAL(19, 4) NOT NULL,
            CreatedAt         DATETIME2 NOT NULL
                CONSTRAINT DF_FinTeamProjectedMaster_CreatedAt DEFAULT (GETUTCDATE()),
            UpdatedAt         DATETIME2 NULL,
            CONSTRAINT UQ_FinTeamProjectedMaster_FY_Cat_Date
                UNIQUE NONCLUSTERED (FinancialYearId, CategoryId, EntryDate)
        );

        CREATE NONCLUSTERED INDEX IX_FinTeamProjectedMaster_FY_Date
            ON dbo.FinTeamProjectedMaster (FinancialYearId, EntryDate)
            INCLUDE (CategoryId, ProjectedAmount);

        PRINT 'Created table dbo.FinTeamProjectedMaster with unique constraint and index.';
    END
    ELSE
    BEGIN
        PRINT 'Table dbo.FinTeamProjectedMaster already exists.';
    END;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;
    PRINT 'ERROR ' + CAST(ERROR_NUMBER() AS VARCHAR(10)) + ': ' + ERROR_MESSAGE();
    THROW;
END CATCH;
GO

CREATE OR ALTER PROCEDURE dbo.usp_CashFlow_GetProjectedAmounts
    @FinancialYearId INT,
    @EntryDate       DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        p.FinancialYearId,
        p.CategoryId,
        c.CategoryName,
        c.SectionName,
        c.RowType,
        p.EntryDate,
        p.ProjectedAmount AS Amount
    FROM dbo.FinTeamProjectedMaster p
    INNER JOIN dbo.CashFlowCategories c
        ON c.CategoryId = p.CategoryId
       AND c.IsActive   = 1
    WHERE p.FinancialYearId = @FinancialYearId
      AND (@EntryDate IS NULL OR p.EntryDate = @EntryDate)
    ORDER BY c.SectionName, c.DisplayOrder, c.CategoryId, p.EntryDate;
END;
GO

