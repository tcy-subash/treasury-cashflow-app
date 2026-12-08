-- ==============================================================================
-- CPCL TREASURY MANAGEMENT SYSTEM - CALCULATION ENGINE CATEGORIES PATCH
-- Database: CPCL_CashFlow_Local
-- Purpose: Adds synthetic calculation and ratio row metadata (IDs 20, 71, 98, 99)
--          without colliding with existing categories (IDs 1-89, 90-95).
-- ==============================================================================

USE [CPCL_CashFlow_Local];
GO

SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO

IF EXISTS (SELECT 1 FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = 'CashFlowCategories')
BEGIN
    SET IDENTITY_INSERT dbo.CashFlowCategories ON;

    -- Row 20: OPENING BALANCE
    IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowCategories WHERE CategoryId = 20)
    BEGIN
        INSERT INTO dbo.CashFlowCategories (CategoryId, CategoryName, SectionName, DisplayOrder, RowType, IsActive)
        VALUES (20, N'OPENING BALANCE', N'Inflow', 1, N'Opening', 1);
        PRINT 'Added Category 20: OPENING BALANCE';
    END

    -- Row 71: CLOSING BALANCE
    IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowCategories WHERE CategoryId = 71)
    BEGIN
        INSERT INTO dbo.CashFlowCategories (CategoryId, CategoryName, SectionName, DisplayOrder, RowType, IsActive)
        VALUES (71, N'CLOSING BALANCE', N'Borrowing', 1, N'Closing', 1);
        PRINT 'Added Category 71: CLOSING BALANCE';
    END

    -- Row 98: Short Term Borrowing - WCDL exl TREPS
    IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowCategories WHERE CategoryId = 98)
    BEGIN
        INSERT INTO dbo.CashFlowCategories (CategoryId, CategoryName, SectionName, DisplayOrder, RowType, IsActive)
        VALUES (98, N'Short Term Borrowing - WCDL exl TREPS', N'Borrowing', 996, N'Subtotal', 1);
        PRINT 'Added Category 98: Short Term Borrowing - WCDL exl TREPS';
    END

    -- Row 99: SBI UTILISATION FOR THE QUARTER AS ON DATE
    IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowCategories WHERE CategoryId = 99)
    BEGIN
        INSERT INTO dbo.CashFlowCategories (CategoryId, CategoryName, SectionName, DisplayOrder, RowType, IsActive)
        VALUES (99, N'SBI UTILISATION FOR THE QUARTER AS ON DATE', N'Borrowing', 997, N'Ratio', 1);
        PRINT 'Added Category 99: SBI UTILISATION FOR THE QUARTER AS ON DATE';
    END

    SET IDENTITY_INSERT dbo.CashFlowCategories OFF;
END
GO

