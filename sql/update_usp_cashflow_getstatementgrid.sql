-- ============================================================================
-- CPCL TREASURY MANAGEMENT — DECOUPLE STATEMENT GRID FROM DATE CLASSIFICATIONS
-- Updates dbo.usp_CashFlow_GetStatementGrid to retrieve:
--   1. Actual daily values directly from dbo.CashFlowDailyValues (ValueType = 'Actual')
--   2. Projected daily values directly from dbo.FinTeamProjectedMaster
--   3. Category metadata for all active categories
-- Does not require dbo.CashFlowDateClassifications rows for data visibility.
-- Preserves dbo.CashFlowDateClassifications table and data untouched.
-- ============================================================================

USE [CPCL_CashFlow_Local];
GO

CREATE OR ALTER PROCEDURE dbo.usp_CashFlow_GetStatementGrid
    @FinancialYearId INT,
    @FromDate        DATE,
    @ToDate          DATE,
    @ValueType       VARCHAR(12) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    -- 1. Active Category Metadata (ensures all active categories are present even when empty)
    SELECT
        c.CategoryId,
        c.CategoryName,
        c.SectionName,
        c.DisplayOrder,
        c.RowType,
        CAST(NULL AS DATE)         AS EntryDate,
        CAST(NULL AS VARCHAR(12))  AS ValueType,
        CAST(NULL AS DECIMAL(19,4)) AS Amount,
        CAST(NULL AS VARBINARY(8)) AS [RowVersion]
    FROM dbo.CashFlowCategories c
    WHERE c.IsActive = 1

    UNION ALL

    -- 2. Actual Daily Values (from dbo.CashFlowDailyValues where ValueType = 'Actual')
    SELECT
        c.CategoryId,
        c.CategoryName,
        c.SectionName,
        c.DisplayOrder,
        c.RowType,
        d.EntryDate,
        'Actual' AS ValueType,
        d.Amount,
        CAST(d.[RowVersion] AS VARBINARY(8)) AS [RowVersion]
    FROM dbo.CashFlowDailyValues d
    INNER JOIN dbo.CashFlowCategories c
        ON  c.CategoryId = d.CategoryId
        AND c.IsActive   = 1
    WHERE d.FinancialYearId = @FinancialYearId
      AND d.ValueType       = 'Actual'
      AND d.EntryDate      >= @FromDate
      AND d.EntryDate      <= @ToDate
      AND (@ValueType IS NULL OR @ValueType = 'All' OR @ValueType = 'Actual')

    UNION ALL

    -- 3. Projected Daily Values (from dbo.FinTeamProjectedMaster)
    SELECT
        c.CategoryId,
        c.CategoryName,
        c.SectionName,
        c.DisplayOrder,
        c.RowType,
        p.EntryDate,
        'Projected' AS ValueType,
        p.ProjectedAmount AS Amount,
        CAST(NULL AS VARBINARY(8)) AS [RowVersion]
    FROM dbo.FinTeamProjectedMaster p
    INNER JOIN dbo.CashFlowCategories c
        ON  c.CategoryId = p.CategoryId
        AND c.IsActive   = 1
    WHERE p.FinancialYearId = @FinancialYearId
      AND p.EntryDate      >= @FromDate
      AND p.EntryDate      <= @ToDate
      AND (@ValueType IS NULL OR @ValueType = 'All' OR @ValueType = 'Projected')

    ORDER BY SectionName, DisplayOrder, CategoryId, EntryDate;
END;
GO

