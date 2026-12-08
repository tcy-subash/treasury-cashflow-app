-- ================================================================================
-- CPCL TREASURY MANAGEMENT SYSTEM - FY 2026-2027 DATA MIGRATION SCRIPT
-- Script: migrate_treasury_full_year_2026_27.sql
-- Target Database: CPCL_CashFlow_Local
-- Source File: Treasury 26-27.xlsx ('CASH FLOW' sheet, Cols E to NE)
-- Financial Year: 2026-2027 (FinancialYearId = 1)
-- Generated Date: 2026-11-16 16:23:16
-- Total Operational Entries Staged: 1630
-- Inflow Expected Control Sum  : 97592.9200 Cr
-- Outflow Expected Control Sum : 97626.1797 Cr
-- Grand Total Control Sum      : 195219.0997 Cr
-- ================================================================================

USE [CPCL_CashFlow_Local];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

-- ================================================================================
-- BACKUP PREREQUISITE NOTICE
-- ================================================================================
-- 1. FULL PHYSICAL DATABASE BACKUP (.bak):
--    Prior to executing this script in any modifying mode ('CLEANSE_AND_MIGRATE'),
--    the DBA MUST execute a verified full SQL Server database backup:
--    BACKUP DATABASE [CPCL_CashFlow_Local] TO DISK = 'D:\Backups\CPCL_PreMigration.bak' WITH INIT, COMPRESSION;
--
-- 2. TABLE-LEVEL SNAPSHOT (dbo.CashFlowDailyValues_Backup_...):
--    In addition to the database backup, this script automatically creates an
--    internal table snapshot within the migration transaction before any write.
-- ================================================================================

-- ================================================================================
-- CONFIGURATION PARAMETERS
-- ================================================================================
DECLARE @TargetFinancialYearId INT = 1;
DECLARE @TargetValueType VARCHAR(12) = 'Actual'; -- Approved operational daily timeline
DECLARE @ExecutionMode VARCHAR(20) = 'REPORT_ONLY'; -- Strictly 'REPORT_ONLY' by default. Allowed: 'REPORT_ONLY', 'CLEANSE_AND_MIGRATE'
DECLARE @MigrationId NVARCHAR(100) = N'MIGRATE_TREASURY_FY2026_2027_FULLYEAR_V1';
DECLARE @SourceWorkbookName NVARCHAR(260) = N'Treasury 26-27.xlsx';

-- STRICT EXECUTION MODE VALIDATION
IF @ExecutionMode NOT IN ('REPORT_ONLY', 'CLEANSE_AND_MIGRATE')
BEGIN
    THROW 51000, 'CRITICAL CONFIGURATION ERROR: Invalid @ExecutionMode. Permitted values are strictly ''REPORT_ONLY'' and ''CLEANSE_AND_MIGRATE''. Execution aborted.', 1;
END;

PRINT '================================================================================';
PRINT 'STARTING CPCL TREASURY FULL-YEAR DATA MIGRATION PRE-FLIGHT VALIDATION';
PRINT '================================================================================';

-- 1. PRE-FLIGHT ENVIRONMENT & METADATA VALIDATIONS
IF DB_NAME() <> 'CPCL_CashFlow_Local'
BEGIN
    THROW 51001, 'ERROR: Invalid database context! Script must run on CPCL_CashFlow_Local.', 1;
END;

IF NOT EXISTS (SELECT 1 FROM dbo.CashFlowFinancialYears WHERE FinancialYearId = @TargetFinancialYearId)
BEGIN
    THROW 51002, 'ERROR: Target FinancialYearId = 1 does not exist in CashFlowFinancialYears.', 1;
END;

DECLARE @PreFyStart DATE, @PreFyEnd DATE, @PreFyDays INT;
SELECT @PreFyStart = StartDate, @PreFyEnd = EndDate, @PreFyDays = DATEDIFF(day, StartDate, EndDate) + 1 FROM dbo.CashFlowFinancialYears WHERE FinancialYearId = @TargetFinancialYearId;
IF @PreFyStart <> '2026-04-01' OR @PreFyEnd <> '2027-03-31' OR @PreFyDays <> 365
BEGIN
    THROW 51003, 'ERROR: Target financial year dates must be 2026-04-01 to 2027-03-31 (exactly 365 calendar days).', 1;
END;

-- Verify all 40 editable detail categories exist and are active
IF EXISTS (
    SELECT c.CategoryId FROM (VALUES
        (26),
        (27),
        (28),
        (29),
        (30),
        (31),
        (32),
        (33),
        (34),
        (35),
        (36),
        (37),
        (38),
        (39),
        (40),
        (41),
        (46),
        (47),
        (48),
        (49),
        (50),
        (51),
        (52),
        (53),
        (54),
        (55),
        (56),
        (57),
        (58),
        (59),
        (60),
        (61),
        (62),
        (63),
        (64),
        (65),
        (66),
        (67),
        (68),
        (69)
    ) AS req(CategoryId)
    LEFT JOIN dbo.CashFlowCategories c ON c.CategoryId = req.CategoryId AND c.IsActive = 1 AND c.RowType = 'Detail'
    WHERE c.CategoryId IS NULL
)
BEGIN
    THROW 51003, 'ERROR: One or more target CategoryIds do not exist or are inactive in CashFlowCategories.', 1;
END;
PRINT '>> Pre-flight metadata validations passed successfully (all 40 categories verified active).';

-- Check initial database record count for reporting
DECLARE @InitialTotalCount INT;
SELECT @InitialTotalCount = COUNT(*) FROM dbo.CashFlowDailyValues WHERE FinancialYearId = @TargetFinancialYearId;
PRINT '>> Pre-migration record count in CashFlowDailyValues: ' + CAST(@InitialTotalCount AS VARCHAR(10)) + ';';

-- 2. AUDITED PURGE TARGET DEFINITION (EXACT-KEY MATCHING)
IF OBJECT_ID('tempdb..#PurgeTargetKeys') IS NOT NULL DROP TABLE #PurgeTargetKeys;
CREATE TABLE #PurgeTargetKeys (
    CashFlowDailyValueId BIGINT NOT NULL PRIMARY KEY,
    FinancialYearId      INT NOT NULL,
    CategoryId           INT NOT NULL,
    EntryDate            DATE NOT NULL,
    ValueType            VARCHAR(12) NOT NULL,
    Amount               DECIMAL(18, 4) NOT NULL,
    RecordType           VARCHAR(30) NOT NULL
);

-- Populate the exact 39 smoke-test records and 6 calculated borrowing seeds
INSERT INTO #PurgeTargetKeys (CashFlowDailyValueId, FinancialYearId, CategoryId, EntryDate, ValueType, Amount, RecordType) VALUES
    (29, 1, 73, '2026-04-02', 'Actual', 1952.0013, 'CALCULATED_SEED'),
    (46, 1, 73, '2026-04-02', 'Projected', 1952.0013, 'CALCULATED_SEED'),
    (30, 1, 76, '2026-04-02', 'Actual', 1954.9482, 'CALCULATED_SEED'),
    (47, 1, 76, '2026-04-02', 'Projected', 1954.9482, 'CALCULATED_SEED'),
    (31, 1, 85, '2026-04-02', 'Actual', 764.3720, 'CALCULATED_SEED'),
    (48, 1, 85, '2026-04-02', 'Projected', 764.3720, 'CALCULATED_SEED'),
    (73, 1, 73, '2026-09-30', 'Actual', 12.0000, 'SMOKE_TEST'),
    (74, 1, 73, '2026-10-01', 'Actual', 12.0000, 'SMOKE_TEST'),
    (1, 1, 1, '2026-10-02', 'Actual', 125000.0000, 'SMOKE_TEST'),
    (4, 1, 1, '2026-10-02', 'Projected', 130000.0000, 'SMOKE_TEST'),
    (7, 1, 3, '2026-10-02', 'Actual', 45000.0000, 'SMOKE_TEST'),
    (10, 1, 3, '2026-10-02', 'Projected', 48000.0000, 'SMOKE_TEST'),
    (51, 1, 26, '2026-10-02', 'Actual', 88.5000, 'SMOKE_TEST'),
    (53, 1, 27, '2026-10-02', 'Actual', 2323.0000, 'SMOKE_TEST'),
    (76, 1, 28, '2026-10-02', 'Actual', 90.0000, 'SMOKE_TEST'),
    (66, 1, 35, '2026-10-02', 'Actual', 12.0000, 'SMOKE_TEST'),
    (67, 1, 90, '2026-10-02', 'Actual', 16.5000, 'SMOKE_TEST'),
    (68, 1, 91, '2026-10-02', 'Actual', 26.7500, 'SMOKE_TEST'),
    (69, 1, 92, '2026-10-02', 'Actual', 36.2000, 'SMOKE_TEST'),
    (70, 1, 93, '2026-10-02', 'Actual', 46.1000, 'SMOKE_TEST'),
    (71, 1, 94, '2026-10-02', 'Actual', 56.0000, 'SMOKE_TEST'),
    (72, 1, 95, '2026-10-02', 'Actual', 66.5000, 'SMOKE_TEST'),
    (2, 1, 1, '2026-10-03', 'Actual', 150000.0000, 'SMOKE_TEST'),
    (5, 1, 1, '2026-10-03', 'Projected', 155000.0000, 'SMOKE_TEST'),
    (8, 1, 3, '2026-10-03', 'Actual', 50000.0000, 'SMOKE_TEST'),
    (11, 1, 3, '2026-10-03', 'Projected', 52000.0000, 'SMOKE_TEST'),
    (52, 1, 26, '2026-10-03', 'Actual', 250.7500, 'SMOKE_TEST'),
    (54, 1, 27, '2026-10-03', 'Actual', 123.0000, 'SMOKE_TEST'),
    (55, 1, 28, '2026-10-03', 'Actual', 343.0000, 'SMOKE_TEST'),
    (56, 1, 29, '2026-10-03', 'Actual', 232.0000, 'SMOKE_TEST'),
    (57, 1, 30, '2026-10-03', 'Actual', 11.0000, 'SMOKE_TEST'),
    (58, 1, 31, '2026-10-03', 'Actual', 9.0000, 'SMOKE_TEST'),
    (59, 1, 32, '2026-10-03', 'Actual', 67.0000, 'SMOKE_TEST'),
    (60, 1, 33, '2026-10-03', 'Actual', 435.0000, 'SMOKE_TEST'),
    (61, 1, 34, '2026-10-03', 'Actual', 34.0000, 'SMOKE_TEST'),
    (62, 1, 36, '2026-10-03', 'Actual', 23.0000, 'SMOKE_TEST'),
    (3, 1, 1, '2026-10-04', 'Actual', 175000.0000, 'SMOKE_TEST'),
    (6, 1, 1, '2026-10-04', 'Projected', 180000.0000, 'SMOKE_TEST'),
    (9, 1, 3, '2026-10-04', 'Actual', 55000.0000, 'SMOKE_TEST'),
    (12, 1, 3, '2026-10-04', 'Projected', 58000.0000, 'SMOKE_TEST'),
    (63, 1, 26, '2026-10-04', 'Actual', 12.0000, 'SMOKE_TEST'),
    (64, 1, 27, '2026-10-04', 'Actual', 100.0000, 'SMOKE_TEST'),
    (65, 1, 28, '2026-10-04', 'Actual', 120.0000, 'SMOKE_TEST'),
    (75, 1, 27, '2026-10-05', 'Actual', 89.0000, 'SMOKE_TEST'),
    (50, 1, 26, '2026-10-27', 'Actual', 300.0000, 'SMOKE_TEST');

-- 3. CREATE STAGING TABLE
IF OBJECT_ID('tempdb..#ExcelMigrationStaging') IS NOT NULL DROP TABLE #ExcelMigrationStaging;
CREATE TABLE #ExcelMigrationStaging (
    FinancialYearId INT NOT NULL,
    CategoryId      INT NOT NULL,
    EntryDate       DATE NOT NULL,
    ValueType       VARCHAR(12) NOT NULL,
    Amount          DECIMAL(18, 4) NOT NULL,
    PRIMARY KEY (FinancialYearId, CategoryId, EntryDate, ValueType)
);

PRINT '>> Ingesting 1,630 verified operational values into staging...';

INSERT INTO #ExcelMigrationStaging (FinancialYearId, CategoryId, EntryDate, ValueType, Amount) VALUES
    (@TargetFinancialYearId, 26, '2026-04-01', @TargetValueType, 3.4100),
    (@TargetFinancialYearId, 26, '2026-04-02', @TargetValueType, 8.3400),
    (@TargetFinancialYearId, 26, '2026-04-03', @TargetValueType, 7.1100),
    (@TargetFinancialYearId, 26, '2026-04-04', @TargetValueType, 6.8500),
    (@TargetFinancialYearId, 26, '2026-04-06', @TargetValueType, 9.0500),
    (@TargetFinancialYearId, 26, '2026-04-07', @TargetValueType, 4.9000),
    (@TargetFinancialYearId, 26, '2026-04-08', @TargetValueType, 3.6000),
    (@TargetFinancialYearId, 26, '2026-04-09', @TargetValueType, 5.8700),
    (@TargetFinancialYearId, 26, '2026-04-10', @TargetValueType, 5.8500),
    (@TargetFinancialYearId, 26, '2026-04-11', @TargetValueType, 2.6100),
    (@TargetFinancialYearId, 26, '2026-04-12', @TargetValueType, 0.0600),
    (@TargetFinancialYearId, 26, '2026-04-13', @TargetValueType, 18.8800),
    (@TargetFinancialYearId, 26, '2026-04-14', @TargetValueType, 4.1700),
    (@TargetFinancialYearId, 26, '2026-04-15', @TargetValueType, 6.1200),
    (@TargetFinancialYearId, 26, '2026-04-16', @TargetValueType, 16.0000),
    (@TargetFinancialYearId, 26, '2026-04-17', @TargetValueType, 12.0200),
    (@TargetFinancialYearId, 26, '2026-04-18', @TargetValueType, 2.9000),
    (@TargetFinancialYearId, 26, '2026-04-20', @TargetValueType, 4.7700),
    (@TargetFinancialYearId, 26, '2026-04-21', @TargetValueType, 5.3100),
    (@TargetFinancialYearId, 26, '2026-04-22', @TargetValueType, 13.1500),
    (@TargetFinancialYearId, 26, '2026-04-23', @TargetValueType, 6.5200),
    (@TargetFinancialYearId, 26, '2026-04-24', @TargetValueType, 12.4600),
    (@TargetFinancialYearId, 26, '2026-04-25', @TargetValueType, 2.3000),
    (@TargetFinancialYearId, 26, '2026-04-26', @TargetValueType, 1.0400),
    (@TargetFinancialYearId, 26, '2026-04-27', @TargetValueType, 10.8900),
    (@TargetFinancialYearId, 26, '2026-04-28', @TargetValueType, 18.4000),
    (@TargetFinancialYearId, 26, '2026-04-29', @TargetValueType, 7.9400),
    (@TargetFinancialYearId, 26, '2026-04-30', @TargetValueType, 43.0700),
    (@TargetFinancialYearId, 26, '2026-05-01', @TargetValueType, 0.1100),
    (@TargetFinancialYearId, 26, '2026-05-02', @TargetValueType, 10.7100),
    (@TargetFinancialYearId, 26, '2026-05-03', @TargetValueType, 0.7200),
    (@TargetFinancialYearId, 26, '2026-05-04', @TargetValueType, 7.7000),
    (@TargetFinancialYearId, 26, '2026-05-05', @TargetValueType, 288.3000),
    (@TargetFinancialYearId, 26, '2026-05-06', @TargetValueType, 8.4800),
    (@TargetFinancialYearId, 26, '2026-05-07', @TargetValueType, 11.4300),
    (@TargetFinancialYearId, 26, '2026-05-08', @TargetValueType, 3.3400),
    (@TargetFinancialYearId, 26, '2026-05-09', @TargetValueType, 2.6500),
    (@TargetFinancialYearId, 26, '2026-05-10', @TargetValueType, 0.3000),
    (@TargetFinancialYearId, 26, '2026-05-11', @TargetValueType, 13.3200),
    (@TargetFinancialYearId, 26, '2026-05-12', @TargetValueType, 8.1500),
    (@TargetFinancialYearId, 26, '2026-05-13', @TargetValueType, 5.7900),
    (@TargetFinancialYearId, 26, '2026-05-14', @TargetValueType, 21.1700),
    (@TargetFinancialYearId, 26, '2026-05-15', @TargetValueType, 29.2000),
    (@TargetFinancialYearId, 26, '2026-05-16', @TargetValueType, 42.8600),
    (@TargetFinancialYearId, 26, '2026-05-17', @TargetValueType, 1.2800),
    (@TargetFinancialYearId, 26, '2026-05-18', @TargetValueType, 21.7000),
    (@TargetFinancialYearId, 26, '2026-05-19', @TargetValueType, 15.7200),
    (@TargetFinancialYearId, 26, '2026-05-20', @TargetValueType, 13.9600),
    (@TargetFinancialYearId, 26, '2026-05-21', @TargetValueType, 15.6100),
    (@TargetFinancialYearId, 26, '2026-05-22', @TargetValueType, 18.5400),
    (@TargetFinancialYearId, 26, '2026-05-23', @TargetValueType, 5.8500),
    (@TargetFinancialYearId, 26, '2026-05-24', @TargetValueType, 0.0700),
    (@TargetFinancialYearId, 26, '2026-05-25', @TargetValueType, 19.0800),
    (@TargetFinancialYearId, 26, '2026-05-26', @TargetValueType, 21.6700),
    (@TargetFinancialYearId, 26, '2026-05-27', @TargetValueType, 9.7700),
    (@TargetFinancialYearId, 26, '2026-05-28', @TargetValueType, 17.9400),
    (@TargetFinancialYearId, 26, '2026-05-29', @TargetValueType, 40.0500),
    (@TargetFinancialYearId, 26, '2026-05-30', @TargetValueType, 41.0100),
    (@TargetFinancialYearId, 26, '2026-06-01', @TargetValueType, 11.8700),
    (@TargetFinancialYearId, 26, '2026-06-02', @TargetValueType, 22.4300),
    (@TargetFinancialYearId, 26, '2026-06-03', @TargetValueType, 12.3600),
    (@TargetFinancialYearId, 26, '2026-06-04', @TargetValueType, 16.6800),
    (@TargetFinancialYearId, 26, '2026-06-05', @TargetValueType, 35.6100),
    (@TargetFinancialYearId, 26, '2026-06-06', @TargetValueType, 9.0300),
    (@TargetFinancialYearId, 26, '2026-06-07', @TargetValueType, 0.1900),
    (@TargetFinancialYearId, 26, '2026-06-08', @TargetValueType, 14.4200),
    (@TargetFinancialYearId, 26, '2026-06-09', @TargetValueType, 13.0700),
    (@TargetFinancialYearId, 26, '2026-06-10', @TargetValueType, 8.0000),
    (@TargetFinancialYearId, 26, '2026-06-11', @TargetValueType, 18.4000),
    (@TargetFinancialYearId, 26, '2026-06-12', @TargetValueType, 15.3900),
    (@TargetFinancialYearId, 26, '2026-06-13', @TargetValueType, 3.6200),
    (@TargetFinancialYearId, 26, '2026-06-14', @TargetValueType, 0.3500),
    (@TargetFinancialYearId, 26, '2026-06-15', @TargetValueType, 11.0800),
    (@TargetFinancialYearId, 26, '2026-06-16', @TargetValueType, 102.3000),
    (@TargetFinancialYearId, 26, '2026-06-17', @TargetValueType, 15.0600),
    (@TargetFinancialYearId, 26, '2026-06-18', @TargetValueType, 11.4600),
    (@TargetFinancialYearId, 26, '2026-06-19', @TargetValueType, 29.0500),
    (@TargetFinancialYearId, 26, '2026-06-20', @TargetValueType, 16.3000),
    (@TargetFinancialYearId, 26, '2026-06-21', @TargetValueType, 0.1200),
    (@TargetFinancialYearId, 26, '2026-06-22', @TargetValueType, 15.2200),
    (@TargetFinancialYearId, 26, '2026-06-23', @TargetValueType, 18.0000),
    (@TargetFinancialYearId, 26, '2026-06-24', @TargetValueType, 10.0800),
    (@TargetFinancialYearId, 26, '2026-06-25', @TargetValueType, 13.5900),
    (@TargetFinancialYearId, 26, '2026-06-26', @TargetValueType, 12.8900),
    (@TargetFinancialYearId, 26, '2026-06-27', @TargetValueType, 3.8300),
    (@TargetFinancialYearId, 26, '2026-06-29', @TargetValueType, 11.1500),
    (@TargetFinancialYearId, 26, '2026-06-30', @TargetValueType, 55.6600),
    (@TargetFinancialYearId, 26, '2026-07-01', @TargetValueType, 23.0900),
    (@TargetFinancialYearId, 26, '2026-07-02', @TargetValueType, 25.1800),
    (@TargetFinancialYearId, 26, '2026-07-03', @TargetValueType, 33.5100),
    (@TargetFinancialYearId, 26, '2026-07-04', @TargetValueType, 13.3500),
    (@TargetFinancialYearId, 26, '2026-07-05', @TargetValueType, 0.3900),
    (@TargetFinancialYearId, 26, '2026-07-06', @TargetValueType, 23.1200),
    (@TargetFinancialYearId, 26, '2026-07-07', @TargetValueType, 28.4600),
    (@TargetFinancialYearId, 26, '2026-07-08', @TargetValueType, 20.0100),
    (@TargetFinancialYearId, 26, '2026-07-09', @TargetValueType, 22.2600),
    (@TargetFinancialYearId, 26, '2026-07-10', @TargetValueType, 27.9000),
    (@TargetFinancialYearId, 26, '2026-07-11', @TargetValueType, 6.6600),
    (@TargetFinancialYearId, 26, '2026-07-12', @TargetValueType, 2.9400),
    (@TargetFinancialYearId, 26, '2026-07-13', @TargetValueType, 29.2300),
    (@TargetFinancialYearId, 26, '2026-07-14', @TargetValueType, 18.7200),
    (@TargetFinancialYearId, 26, '2026-07-15', @TargetValueType, 27.7800),
    (@TargetFinancialYearId, 26, '2026-07-16', @TargetValueType, 63.1600),
    (@TargetFinancialYearId, 26, '2026-07-17', @TargetValueType, 17.4800),
    (@TargetFinancialYearId, 26, '2026-07-18', @TargetValueType, 16.9100),
    (@TargetFinancialYearId, 26, '2026-07-19', @TargetValueType, 1.6400),
    (@TargetFinancialYearId, 26, '2026-07-20', @TargetValueType, 24.6900),
    (@TargetFinancialYearId, 26, '2026-07-21', @TargetValueType, 19.7500),
    (@TargetFinancialYearId, 26, '2026-07-22', @TargetValueType, 21.9800),
    (@TargetFinancialYearId, 26, '2026-07-23', @TargetValueType, 13.6500),
    (@TargetFinancialYearId, 26, '2026-07-24', @TargetValueType, 14.4000),
    (@TargetFinancialYearId, 26, '2026-07-25', @TargetValueType, 11.7500),
    (@TargetFinancialYearId, 26, '2026-07-26', @TargetValueType, 3.0300),
    (@TargetFinancialYearId, 26, '2026-07-27', @TargetValueType, 16.7200),
    (@TargetFinancialYearId, 26, '2026-07-28', @TargetValueType, 10.1500),
    (@TargetFinancialYearId, 26, '2026-07-29', @TargetValueType, 9.3600),
    (@TargetFinancialYearId, 26, '2026-07-30', @TargetValueType, 10.7100),
    (@TargetFinancialYearId, 26, '2026-07-31', @TargetValueType, 47.3200),
    (@TargetFinancialYearId, 26, '2026-08-01', @TargetValueType, 8.0600),
    (@TargetFinancialYearId, 26, '2026-08-02', @TargetValueType, 0.2800),
    (@TargetFinancialYearId, 26, '2026-08-03', @TargetValueType, 12.2900),
    (@TargetFinancialYearId, 26, '2026-08-04', @TargetValueType, 18.0500),
    (@TargetFinancialYearId, 26, '2026-08-05', @TargetValueType, 33.9500),
    (@TargetFinancialYearId, 26, '2026-08-06', @TargetValueType, 8.3900),
    (@TargetFinancialYearId, 26, '2026-08-07', @TargetValueType, 14.4500),
    (@TargetFinancialYearId, 26, '2026-08-08', @TargetValueType, 5.2100),
    (@TargetFinancialYearId, 26, '2026-08-09', @TargetValueType, 0.2000),
    (@TargetFinancialYearId, 26, '2026-08-10', @TargetValueType, 11.4700),
    (@TargetFinancialYearId, 26, '2026-08-11', @TargetValueType, 15.9500),
    (@TargetFinancialYearId, 26, '2026-08-12', @TargetValueType, 4.7200),
    (@TargetFinancialYearId, 26, '2026-08-13', @TargetValueType, 9.2000),
    (@TargetFinancialYearId, 26, '2026-08-14', @TargetValueType, 7.9700),
    (@TargetFinancialYearId, 26, '2026-08-15', @TargetValueType, 0.4100),
    (@TargetFinancialYearId, 26, '2026-08-16', @TargetValueType, 0.8200),
    (@TargetFinancialYearId, 26, '2026-08-17', @TargetValueType, 72.1200),
    (@TargetFinancialYearId, 26, '2026-08-18', @TargetValueType, 9.7400),
    (@TargetFinancialYearId, 26, '2026-08-19', @TargetValueType, 4.8600),
    (@TargetFinancialYearId, 26, '2026-08-20', @TargetValueType, 24.4400),
    (@TargetFinancialYearId, 26, '2026-08-21', @TargetValueType, 11.6700),
    (@TargetFinancialYearId, 26, '2026-08-22', @TargetValueType, 4.1600),
    (@TargetFinancialYearId, 26, '2026-08-23', @TargetValueType, 0.9200),
    (@TargetFinancialYearId, 26, '2026-08-24', @TargetValueType, 13.8500),
    (@TargetFinancialYearId, 26, '2026-08-25', @TargetValueType, 14.8800),
    (@TargetFinancialYearId, 26, '2026-08-26', @TargetValueType, 9.9800),
    (@TargetFinancialYearId, 26, '2026-08-27', @TargetValueType, 14.7100),
    (@TargetFinancialYearId, 26, '2026-08-28', @TargetValueType, 10.1900),
    (@TargetFinancialYearId, 26, '2026-08-29', @TargetValueType, 10.7100),
    (@TargetFinancialYearId, 26, '2026-08-30', @TargetValueType, 0.6000),
    (@TargetFinancialYearId, 26, '2026-08-31', @TargetValueType, 49.2900),
    (@TargetFinancialYearId, 26, '2026-09-01', @TargetValueType, 4.0500),
    (@TargetFinancialYearId, 26, '2026-09-02', @TargetValueType, 9.5600),
    (@TargetFinancialYearId, 26, '2026-09-03', @TargetValueType, 8.0000),
    (@TargetFinancialYearId, 26, '2026-09-04', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 26, '2026-09-05', @TargetValueType, 11.0000),
    (@TargetFinancialYearId, 26, '2026-09-07', @TargetValueType, 9.0000),
    (@TargetFinancialYearId, 26, '2026-09-08', @TargetValueType, 8.0000),
    (@TargetFinancialYearId, 26, '2026-09-09', @TargetValueType, 8.0000),
    (@TargetFinancialYearId, 26, '2026-09-10', @TargetValueType, 8.0000),
    (@TargetFinancialYearId, 26, '2026-09-11', @TargetValueType, 8.0000),
    (@TargetFinancialYearId, 26, '2026-09-12', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-09-14', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-09-15', @TargetValueType, 8.0000),
    (@TargetFinancialYearId, 26, '2026-09-16', @TargetValueType, 43.0000),
    (@TargetFinancialYearId, 26, '2026-09-17', @TargetValueType, 8.0000),
    (@TargetFinancialYearId, 26, '2026-09-18', @TargetValueType, 8.0000),
    (@TargetFinancialYearId, 26, '2026-09-19', @TargetValueType, 11.0000),
    (@TargetFinancialYearId, 26, '2026-09-21', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-09-22', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-09-23', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-09-24', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-09-25', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-09-26', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-09-28', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-09-29', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-09-30', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-01', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-02', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-03', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-10-05', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-06', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-07', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-08', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-09', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-10', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-10-12', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-13', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-14', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-15', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-16', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-17', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-10-19', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-20', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-21', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-22', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-23', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-24', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-10-26', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-27', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-28', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-29', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-30', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-10-31', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-11-02', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-03', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-04', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-05', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-06', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-07', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-11-09', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-10', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-11', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-12', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-13', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-14', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-11-16', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-17', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-18', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-19', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-20', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-21', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-11-23', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-24', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-25', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-26', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-27', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-11-28', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-11-30', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-01', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-02', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-03', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-04', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-05', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-12-07', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-08', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-09', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-10', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-11', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-12', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-12-14', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-15', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-16', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-17', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-18', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-19', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-12-21', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-22', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-23', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-24', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-25', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-26', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2026-12-28', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-29', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-30', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2026-12-31', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-01', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-02', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2027-01-04', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-05', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-06', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-07', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-08', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-09', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2027-01-11', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-12', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-13', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-14', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-15', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-16', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2027-01-18', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-19', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-20', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-21', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-22', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-23', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2027-01-25', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-26', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-27', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-28', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-29', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-01-30', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2027-02-01', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-02', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-03', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-04', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-05', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-06', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2027-02-08', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-09', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-10', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-11', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-12', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-13', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2027-02-15', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-16', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-17', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-18', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-19', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-20', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2027-02-22', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-23', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-24', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-25', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-26', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-02-27', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2027-03-01', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-02', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-03', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-04', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-05', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-06', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2027-03-08', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-09', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-10', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-11', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-12', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-13', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2027-03-15', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-16', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-17', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-18', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-19', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-20', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2027-03-22', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-23', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-24', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-25', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-26', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-27', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 26, '2027-03-29', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-30', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 26, '2027-03-31', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 27, '2026-04-07', @TargetValueType, 0.5900),
    (@TargetFinancialYearId, 27, '2026-05-27', @TargetValueType, 0.5700),
    (@TargetFinancialYearId, 27, '2026-06-04', @TargetValueType, 1.4400),
    (@TargetFinancialYearId, 27, '2026-06-11', @TargetValueType, 7.0200),
    (@TargetFinancialYearId, 27, '2026-06-26', @TargetValueType, 0.4500),
    (@TargetFinancialYearId, 27, '2026-07-03', @TargetValueType, 0.3900),
    (@TargetFinancialYearId, 27, '2026-07-07', @TargetValueType, 4.1700),
    (@TargetFinancialYearId, 27, '2026-07-10', @TargetValueType, 18.9300),
    (@TargetFinancialYearId, 27, '2026-07-17', @TargetValueType, 0.4300),
    (@TargetFinancialYearId, 27, '2026-07-23', @TargetValueType, 0.0100),
    (@TargetFinancialYearId, 27, '2026-07-29', @TargetValueType, 3.3900),
    (@TargetFinancialYearId, 27, '2026-08-27', @TargetValueType, 0.5700),
    (@TargetFinancialYearId, 27, '2026-08-31', @TargetValueType, 9.1800),
    (@TargetFinancialYearId, 28, '2026-04-02', @TargetValueType, 2593.4000),
    (@TargetFinancialYearId, 28, '2026-04-10', @TargetValueType, 50.2100),
    (@TargetFinancialYearId, 28, '2026-04-17', @TargetValueType, 3155.0100),
    (@TargetFinancialYearId, 28, '2026-04-27', @TargetValueType, 80.7700),
    (@TargetFinancialYearId, 28, '2026-05-04', @TargetValueType, 3678.3200),
    (@TargetFinancialYearId, 28, '2026-05-11', @TargetValueType, 26.7900),
    (@TargetFinancialYearId, 28, '2026-05-18', @TargetValueType, 5333.3300),
    (@TargetFinancialYearId, 28, '2026-05-26', @TargetValueType, 107.1900),
    (@TargetFinancialYearId, 28, '2026-06-03', @TargetValueType, 3733.4900),
    (@TargetFinancialYearId, 28, '2026-06-10', @TargetValueType, 64.5600),
    (@TargetFinancialYearId, 28, '2026-06-18', @TargetValueType, 4929.1300),
    (@TargetFinancialYearId, 28, '2026-06-25', @TargetValueType, 97.8200),
    (@TargetFinancialYearId, 28, '2026-06-29', @TargetValueType, 19.1400),
    (@TargetFinancialYearId, 28, '2026-06-30', @TargetValueType, 3892.0000),
    (@TargetFinancialYearId, 28, '2026-07-10', @TargetValueType, 34.0400),
    (@TargetFinancialYearId, 28, '2026-07-17', @TargetValueType, 4159.6400),
    (@TargetFinancialYearId, 28, '2026-07-27', @TargetValueType, 44.3100),
    (@TargetFinancialYearId, 28, '2026-08-03', @TargetValueType, 3310.7100),
    (@TargetFinancialYearId, 28, '2026-08-10', @TargetValueType, 27.8100),
    (@TargetFinancialYearId, 28, '2026-08-18', @TargetValueType, 3431.8400),
    (@TargetFinancialYearId, 28, '2026-08-27', @TargetValueType, 32.6000),
    (@TargetFinancialYearId, 28, '2026-09-03', @TargetValueType, 3591.4100),
    (@TargetFinancialYearId, 28, '2026-09-10', @TargetValueType, 35.0000),
    (@TargetFinancialYearId, 28, '2026-09-18', @TargetValueType, 3500.0000),
    (@TargetFinancialYearId, 28, '2026-09-30', @TargetValueType, 2432.0000),
    (@TargetFinancialYearId, 29, '2026-05-06', @TargetValueType, 662.1500),
    (@TargetFinancialYearId, 29, '2026-06-06', @TargetValueType, 683.8000),
    (@TargetFinancialYearId, 29, '2026-07-06', @TargetValueType, 662.7400),
    (@TargetFinancialYearId, 29, '2026-08-06', @TargetValueType, 624.9700),
    (@TargetFinancialYearId, 29, '2026-09-05', @TargetValueType, 577.9400),
    (@TargetFinancialYearId, 30, '2026-04-13', @TargetValueType, 0.4900),
    (@TargetFinancialYearId, 30, '2026-04-20', @TargetValueType, 101.3900),
    (@TargetFinancialYearId, 30, '2026-05-14', @TargetValueType, 0.3000),
    (@TargetFinancialYearId, 30, '2026-05-20', @TargetValueType, 103.3600),
    (@TargetFinancialYearId, 30, '2026-06-12', @TargetValueType, 0.4300),
    (@TargetFinancialYearId, 30, '2026-06-20', @TargetValueType, 105.4400),
    (@TargetFinancialYearId, 30, '2026-07-14', @TargetValueType, 1.2000),
    (@TargetFinancialYearId, 30, '2026-07-20', @TargetValueType, 163.4600),
    (@TargetFinancialYearId, 30, '2026-08-14', @TargetValueType, 0.3900),
    (@TargetFinancialYearId, 30, '2026-08-20', @TargetValueType, 202.8900),
    (@TargetFinancialYearId, 30, '2026-09-19', @TargetValueType, 200.0000),
    (@TargetFinancialYearId, 31, '2026-04-02', @TargetValueType, 1952.0000),
    (@TargetFinancialYearId, 31, '2026-04-10', @TargetValueType, 965.0000),
    (@TargetFinancialYearId, 31, '2026-04-13', @TargetValueType, 27.0000),
    (@TargetFinancialYearId, 31, '2026-04-15', @TargetValueType, 795.0000),
    (@TargetFinancialYearId, 31, '2026-04-16', @TargetValueType, 713.0000),
    (@TargetFinancialYearId, 31, '2026-04-20', @TargetValueType, 597.0000),
    (@TargetFinancialYearId, 31, '2026-04-24', @TargetValueType, 130.0000),
    (@TargetFinancialYearId, 31, '2026-04-27', @TargetValueType, 500.0000),
    (@TargetFinancialYearId, 31, '2026-05-04', @TargetValueType, 1665.0000),
    (@TargetFinancialYearId, 31, '2026-05-06', @TargetValueType, 35.0000),
    (@TargetFinancialYearId, 31, '2026-05-08', @TargetValueType, 135.0000),
    (@TargetFinancialYearId, 31, '2026-05-11', @TargetValueType, 570.0000),
    (@TargetFinancialYearId, 31, '2026-05-13', @TargetValueType, 65.0000),
    (@TargetFinancialYearId, 31, '2026-05-14', @TargetValueType, 505.0000),
    (@TargetFinancialYearId, 31, '2026-05-20', @TargetValueType, 107.0000),
    (@TargetFinancialYearId, 31, '2026-05-22', @TargetValueType, 128.0000),
    (@TargetFinancialYearId, 31, '2026-05-25', @TargetValueType, 577.0000),
    (@TargetFinancialYearId, 31, '2026-05-27', @TargetValueType, 141.0000),
    (@TargetFinancialYearId, 31, '2026-05-29', @TargetValueType, 727.0000),
    (@TargetFinancialYearId, 31, '2026-05-30', @TargetValueType, 100.0000),
    (@TargetFinancialYearId, 31, '2026-06-02', @TargetValueType, 423.0000),
    (@TargetFinancialYearId, 31, '2026-06-03', @TargetValueType, 846.0000),
    (@TargetFinancialYearId, 31, '2026-06-05', @TargetValueType, 67.0000),
    (@TargetFinancialYearId, 31, '2026-06-06', @TargetValueType, 25.0000),
    (@TargetFinancialYearId, 31, '2026-06-08', @TargetValueType, 624.0000),
    (@TargetFinancialYearId, 31, '2026-06-10', @TargetValueType, 74.0000),
    (@TargetFinancialYearId, 31, '2026-06-11', @TargetValueType, 25.0000),
    (@TargetFinancialYearId, 31, '2026-06-12', @TargetValueType, 666.0000),
    (@TargetFinancialYearId, 31, '2026-06-29', @TargetValueType, 82.0000),
    (@TargetFinancialYearId, 32, '2026-08-15', @TargetValueType, 0.1600),
    (@TargetFinancialYearId, 33, '2026-04-02', @TargetValueType, 615.9500),
    (@TargetFinancialYearId, 33, '2026-04-06', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-04-07', @TargetValueType, 112.4900),
    (@TargetFinancialYearId, 33, '2026-04-08', @TargetValueType, 698.4900),
    (@TargetFinancialYearId, 33, '2026-04-09', @TargetValueType, 542.4900),
    (@TargetFinancialYearId, 33, '2026-04-10', @TargetValueType, 112.4600),
    (@TargetFinancialYearId, 33, '2026-04-13', @TargetValueType, 112.4700),
    (@TargetFinancialYearId, 33, '2026-04-15', @TargetValueType, 112.4900),
    (@TargetFinancialYearId, 33, '2026-04-16', @TargetValueType, 227.4200),
    (@TargetFinancialYearId, 33, '2026-04-17', @TargetValueType, 500.0000),
    (@TargetFinancialYearId, 33, '2026-04-20', @TargetValueType, 28.0000),
    (@TargetFinancialYearId, 33, '2026-04-21', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-04-22', @TargetValueType, 112.4700),
    (@TargetFinancialYearId, 33, '2026-04-24', @TargetValueType, 112.4500),
    (@TargetFinancialYearId, 33, '2026-04-27', @TargetValueType, 1124.4800),
    (@TargetFinancialYearId, 33, '2026-04-28', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-04-29', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-04-30', @TargetValueType, 562.4400),
    (@TargetFinancialYearId, 33, '2026-05-04', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-05-05', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-05-06', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-05-07', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-05-08', @TargetValueType, 112.4500),
    (@TargetFinancialYearId, 33, '2026-05-11', @TargetValueType, 123.4800),
    (@TargetFinancialYearId, 33, '2026-05-12', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-05-13', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-05-14', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-05-15', @TargetValueType, 112.4500),
    (@TargetFinancialYearId, 33, '2026-05-16', @TargetValueType, 450.0000),
    (@TargetFinancialYearId, 33, '2026-05-18', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-05-19', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-05-20', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-05-21', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-05-22', @TargetValueType, 112.4400),
    (@TargetFinancialYearId, 33, '2026-05-26', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-05-27', @TargetValueType, 135.4700),
    (@TargetFinancialYearId, 33, '2026-05-29', @TargetValueType, 112.4500),
    (@TargetFinancialYearId, 33, '2026-06-01', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-06-02', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-06-03', @TargetValueType, 1032.4800),
    (@TargetFinancialYearId, 33, '2026-06-04', @TargetValueType, 160.4800),
    (@TargetFinancialYearId, 33, '2026-06-05', @TargetValueType, 148.4500),
    (@TargetFinancialYearId, 33, '2026-06-08', @TargetValueType, 116.1800),
    (@TargetFinancialYearId, 33, '2026-06-09', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-06-10', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-06-11', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-06-12', @TargetValueType, 140.6500),
    (@TargetFinancialYearId, 33, '2026-06-15', @TargetValueType, 612.4800),
    (@TargetFinancialYearId, 33, '2026-06-16', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-06-17', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-06-18', @TargetValueType, 355.4800),
    (@TargetFinancialYearId, 33, '2026-06-19', @TargetValueType, 112.4500),
    (@TargetFinancialYearId, 33, '2026-06-20', @TargetValueType, 50.0000),
    (@TargetFinancialYearId, 33, '2026-06-22', @TargetValueType, 216.4800),
    (@TargetFinancialYearId, 33, '2026-06-23', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-06-24', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-06-25', @TargetValueType, 756.3300),
    (@TargetFinancialYearId, 33, '2026-06-29', @TargetValueType, 286.9800),
    (@TargetFinancialYearId, 33, '2026-06-30', @TargetValueType, 454.0800),
    (@TargetFinancialYearId, 33, '2026-07-01', @TargetValueType, 120.4700),
    (@TargetFinancialYearId, 33, '2026-07-03', @TargetValueType, 112.4500),
    (@TargetFinancialYearId, 33, '2026-07-06', @TargetValueType, 307.4800),
    (@TargetFinancialYearId, 33, '2026-07-07', @TargetValueType, 425.4800),
    (@TargetFinancialYearId, 33, '2026-07-08', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-07-09', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-07-10', @TargetValueType, 140.4500),
    (@TargetFinancialYearId, 33, '2026-07-13', @TargetValueType, 120.4800),
    (@TargetFinancialYearId, 33, '2026-07-14', @TargetValueType, 152.4700),
    (@TargetFinancialYearId, 33, '2026-07-16', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-07-20', @TargetValueType, 49.9900),
    (@TargetFinancialYearId, 33, '2026-07-21', @TargetValueType, 49.9900),
    (@TargetFinancialYearId, 33, '2026-07-22', @TargetValueType, 49.9900),
    (@TargetFinancialYearId, 33, '2026-07-23', @TargetValueType, 49.9900),
    (@TargetFinancialYearId, 33, '2026-07-24', @TargetValueType, 74.3700),
    (@TargetFinancialYearId, 33, '2026-07-27', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 33, '2026-07-30', @TargetValueType, 1552.4800),
    (@TargetFinancialYearId, 33, '2026-07-31', @TargetValueType, 137.4500),
    (@TargetFinancialYearId, 33, '2026-08-01', @TargetValueType, 7.5000),
    (@TargetFinancialYearId, 33, '2026-08-03', @TargetValueType, 1490.4800),
    (@TargetFinancialYearId, 33, '2026-08-04', @TargetValueType, 117.4800),
    (@TargetFinancialYearId, 33, '2026-08-05', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-08-06', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-08-07', @TargetValueType, 133.8400),
    (@TargetFinancialYearId, 33, '2026-08-10', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-08-11', @TargetValueType, 574.4800);

INSERT INTO #ExcelMigrationStaging (FinancialYearId, CategoryId, EntryDate, ValueType, Amount) VALUES
    (@TargetFinancialYearId, 33, '2026-08-12', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-08-13', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-08-14', @TargetValueType, 177.4500),
    (@TargetFinancialYearId, 33, '2026-08-17', @TargetValueType, 397.4800),
    (@TargetFinancialYearId, 33, '2026-08-18', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-08-19', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-08-20', @TargetValueType, 170.4800),
    (@TargetFinancialYearId, 33, '2026-08-21', @TargetValueType, 112.4500),
    (@TargetFinancialYearId, 33, '2026-08-24', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 33, '2026-08-25', @TargetValueType, 139.4700),
    (@TargetFinancialYearId, 33, '2026-08-27', @TargetValueType, 812.4800),
    (@TargetFinancialYearId, 33, '2026-08-28', @TargetValueType, 112.4500),
    (@TargetFinancialYearId, 33, '2026-08-31', @TargetValueType, 792.4800),
    (@TargetFinancialYearId, 33, '2026-09-01', @TargetValueType, 119.4800),
    (@TargetFinancialYearId, 33, '2026-09-02', @TargetValueType, 132.4800),
    (@TargetFinancialYearId, 33, '2026-09-03', @TargetValueType, 268.4400),
    (@TargetFinancialYearId, 33, '2026-09-09', @TargetValueType, 336.0000),
    (@TargetFinancialYearId, 33, '2026-09-11', @TargetValueType, 214.0000),
    (@TargetFinancialYearId, 33, '2026-09-15', @TargetValueType, 297.0000),
    (@TargetFinancialYearId, 33, '2026-09-17', @TargetValueType, 156.0000),
    (@TargetFinancialYearId, 33, '2026-09-19', @TargetValueType, 64.0000),
    (@TargetFinancialYearId, 33, '2026-10-07', @TargetValueType, 110.0000),
    (@TargetFinancialYearId, 36, '2026-06-12', @TargetValueType, 498.8900),
    (@TargetFinancialYearId, 36, '2026-06-30', @TargetValueType, 497.4200),
    (@TargetFinancialYearId, 36, '2026-07-02', @TargetValueType, 643.0600),
    (@TargetFinancialYearId, 36, '2026-07-03', @TargetValueType, 995.5100),
    (@TargetFinancialYearId, 40, '2026-05-18', @TargetValueType, 2.6800),
    (@TargetFinancialYearId, 40, '2026-05-21', @TargetValueType, 2.7900),
    (@TargetFinancialYearId, 40, '2026-05-25', @TargetValueType, 1.4300),
    (@TargetFinancialYearId, 40, '2026-05-26', @TargetValueType, 2.0800),
    (@TargetFinancialYearId, 40, '2026-05-27', @TargetValueType, 1.4600),
    (@TargetFinancialYearId, 40, '2026-05-29', @TargetValueType, 1.5000),
    (@TargetFinancialYearId, 40, '2026-06-01', @TargetValueType, 1.5500),
    (@TargetFinancialYearId, 41, '2026-04-22', @TargetValueType, 21.7900),
    (@TargetFinancialYearId, 41, '2026-05-07', @TargetValueType, 19.1600),
    (@TargetFinancialYearId, 41, '2026-05-18', @TargetValueType, 200.0000),
    (@TargetFinancialYearId, 41, '2026-05-21', @TargetValueType, 200.0000),
    (@TargetFinancialYearId, 41, '2026-05-25', @TargetValueType, 90.0000),
    (@TargetFinancialYearId, 41, '2026-05-26', @TargetValueType, 140.0000),
    (@TargetFinancialYearId, 41, '2026-05-27', @TargetValueType, 90.0000),
    (@TargetFinancialYearId, 41, '2026-05-29', @TargetValueType, 90.0000),
    (@TargetFinancialYearId, 41, '2026-06-01', @TargetValueType, 90.0000),
    (@TargetFinancialYearId, 46, '2026-04-02', @TargetValueType, 4860.9200),
    (@TargetFinancialYearId, 46, '2026-04-17', @TargetValueType, 2335.2700),
    (@TargetFinancialYearId, 46, '2026-04-30', @TargetValueType, 2.5100),
    (@TargetFinancialYearId, 46, '2026-05-04', @TargetValueType, 4325.2200),
    (@TargetFinancialYearId, 46, '2026-05-18', @TargetValueType, 3144.1700),
    (@TargetFinancialYearId, 46, '2026-06-03', @TargetValueType, 5399.9800),
    (@TargetFinancialYearId, 46, '2026-06-18', @TargetValueType, 5138.4900),
    (@TargetFinancialYearId, 46, '2026-06-30', @TargetValueType, 2940.9400),
    (@TargetFinancialYearId, 46, '2026-07-17', @TargetValueType, 2717.4300),
    (@TargetFinancialYearId, 46, '2026-07-30', @TargetValueType, 2.8000),
    (@TargetFinancialYearId, 46, '2026-08-03', @TargetValueType, 4333.8800),
    (@TargetFinancialYearId, 46, '2026-08-18', @TargetValueType, 1438.6700),
    (@TargetFinancialYearId, 46, '2026-09-03', @TargetValueType, 2400.8100),
    (@TargetFinancialYearId, 46, '2026-09-18', @TargetValueType, 2750.0100),
    (@TargetFinancialYearId, 46, '2026-09-30', @TargetValueType, 2431.8497),
    (@TargetFinancialYearId, 47, '2026-04-08', @TargetValueType, 377.2100),
    (@TargetFinancialYearId, 47, '2026-04-10', @TargetValueType, 473.7400),
    (@TargetFinancialYearId, 47, '2026-05-14', @TargetValueType, 429.8000),
    (@TargetFinancialYearId, 47, '2026-05-27', @TargetValueType, 192.1600),
    (@TargetFinancialYearId, 47, '2026-05-29', @TargetValueType, 361.3400),
    (@TargetFinancialYearId, 47, '2026-06-02', @TargetValueType, 399.9000),
    (@TargetFinancialYearId, 47, '2026-07-07', @TargetValueType, 316.7700),
    (@TargetFinancialYearId, 47, '2026-08-03', @TargetValueType, 311.5700),
    (@TargetFinancialYearId, 47, '2026-09-09', @TargetValueType, 340.1200),
    (@TargetFinancialYearId, 48, '2026-04-02', @TargetValueType, 24.2500),
    (@TargetFinancialYearId, 48, '2026-04-10', @TargetValueType, 43.2700),
    (@TargetFinancialYearId, 48, '2026-04-17', @TargetValueType, 45.0400),
    (@TargetFinancialYearId, 48, '2026-04-24', @TargetValueType, 24.5700),
    (@TargetFinancialYearId, 48, '2026-04-30', @TargetValueType, 38.3600),
    (@TargetFinancialYearId, 48, '2026-05-06', @TargetValueType, 45.4100),
    (@TargetFinancialYearId, 48, '2026-05-11', @TargetValueType, 40.1500),
    (@TargetFinancialYearId, 48, '2026-05-18', @TargetValueType, 42.0800),
    (@TargetFinancialYearId, 48, '2026-05-25', @TargetValueType, 34.0800),
    (@TargetFinancialYearId, 48, '2026-06-02', @TargetValueType, 39.7600),
    (@TargetFinancialYearId, 48, '2026-06-11', @TargetValueType, 33.4300),
    (@TargetFinancialYearId, 48, '2026-06-18', @TargetValueType, 36.4800),
    (@TargetFinancialYearId, 48, '2026-06-25', @TargetValueType, 31.9500),
    (@TargetFinancialYearId, 48, '2026-07-02', @TargetValueType, 44.0000),
    (@TargetFinancialYearId, 48, '2026-07-10', @TargetValueType, 16.6000),
    (@TargetFinancialYearId, 48, '2026-07-17', @TargetValueType, 21.2700),
    (@TargetFinancialYearId, 48, '2026-07-24', @TargetValueType, 25.4300),
    (@TargetFinancialYearId, 48, '2026-08-03', @TargetValueType, 32.7300),
    (@TargetFinancialYearId, 48, '2026-08-11', @TargetValueType, 24.9700),
    (@TargetFinancialYearId, 48, '2026-08-18', @TargetValueType, 30.0700),
    (@TargetFinancialYearId, 48, '2026-08-25', @TargetValueType, 24.2700),
    (@TargetFinancialYearId, 48, '2026-09-02', @TargetValueType, 22.8800),
    (@TargetFinancialYearId, 48, '2026-09-11', @TargetValueType, 25.0000),
    (@TargetFinancialYearId, 48, '2026-09-18', @TargetValueType, 25.0000),
    (@TargetFinancialYearId, 49, '2026-04-02', @TargetValueType, 1.3300),
    (@TargetFinancialYearId, 49, '2026-04-03', @TargetValueType, 0.7000),
    (@TargetFinancialYearId, 49, '2026-04-04', @TargetValueType, 0.2700),
    (@TargetFinancialYearId, 49, '2026-04-05', @TargetValueType, 0.2700),
    (@TargetFinancialYearId, 49, '2026-04-06', @TargetValueType, 1.4100),
    (@TargetFinancialYearId, 49, '2026-04-08', @TargetValueType, 0.6900),
    (@TargetFinancialYearId, 49, '2026-04-09', @TargetValueType, 1.0100),
    (@TargetFinancialYearId, 49, '2026-04-11', @TargetValueType, 0.7100),
    (@TargetFinancialYearId, 49, '2026-04-12', @TargetValueType, 0.4100),
    (@TargetFinancialYearId, 49, '2026-04-13', @TargetValueType, 0.5200),
    (@TargetFinancialYearId, 49, '2026-04-14', @TargetValueType, 1.2700),
    (@TargetFinancialYearId, 49, '2026-04-15', @TargetValueType, 0.4300),
    (@TargetFinancialYearId, 49, '2026-04-16', @TargetValueType, 0.5300),
    (@TargetFinancialYearId, 49, '2026-04-17', @TargetValueType, 1.0600),
    (@TargetFinancialYearId, 49, '2026-04-18', @TargetValueType, 0.5700),
    (@TargetFinancialYearId, 49, '2026-04-19', @TargetValueType, 0.6800),
    (@TargetFinancialYearId, 49, '2026-04-20', @TargetValueType, 0.2100),
    (@TargetFinancialYearId, 49, '2026-04-21', @TargetValueType, 1.2600),
    (@TargetFinancialYearId, 49, '2026-04-22', @TargetValueType, 0.5600),
    (@TargetFinancialYearId, 49, '2026-04-23', @TargetValueType, 0.4200),
    (@TargetFinancialYearId, 49, '2026-04-24', @TargetValueType, 1.2900),
    (@TargetFinancialYearId, 49, '2026-04-25', @TargetValueType, 0.4200),
    (@TargetFinancialYearId, 49, '2026-04-27', @TargetValueType, 1.0200),
    (@TargetFinancialYearId, 49, '2026-04-28', @TargetValueType, 0.8000),
    (@TargetFinancialYearId, 49, '2026-04-29', @TargetValueType, 0.2600),
    (@TargetFinancialYearId, 49, '2026-04-30', @TargetValueType, 11.5000),
    (@TargetFinancialYearId, 49, '2026-05-02', @TargetValueType, 0.4200),
    (@TargetFinancialYearId, 49, '2026-05-03', @TargetValueType, 0.4100),
    (@TargetFinancialYearId, 49, '2026-05-04', @TargetValueType, 0.3700),
    (@TargetFinancialYearId, 49, '2026-05-05', @TargetValueType, 1.2900),
    (@TargetFinancialYearId, 49, '2026-05-06', @TargetValueType, 4.6900),
    (@TargetFinancialYearId, 49, '2026-05-07', @TargetValueType, 0.4200),
    (@TargetFinancialYearId, 49, '2026-05-08', @TargetValueType, 0.5400),
    (@TargetFinancialYearId, 49, '2026-05-09', @TargetValueType, 0.5700),
    (@TargetFinancialYearId, 49, '2026-05-10', @TargetValueType, 0.6800),
    (@TargetFinancialYearId, 49, '2026-05-11', @TargetValueType, 0.2700),
    (@TargetFinancialYearId, 49, '2026-05-12', @TargetValueType, 0.7500),
    (@TargetFinancialYearId, 49, '2026-05-13', @TargetValueType, 69.1300),
    (@TargetFinancialYearId, 49, '2026-05-14', @TargetValueType, 1.3700),
    (@TargetFinancialYearId, 49, '2026-05-15', @TargetValueType, 0.2900),
    (@TargetFinancialYearId, 49, '2026-05-17', @TargetValueType, 0.4200),
    (@TargetFinancialYearId, 49, '2026-05-18', @TargetValueType, 4.8300),
    (@TargetFinancialYearId, 49, '2026-05-19', @TargetValueType, 0.8500),
    (@TargetFinancialYearId, 49, '2026-05-20', @TargetValueType, 0.4200),
    (@TargetFinancialYearId, 49, '2026-05-21', @TargetValueType, 0.7800),
    (@TargetFinancialYearId, 49, '2026-05-22', @TargetValueType, 1.5700),
    (@TargetFinancialYearId, 49, '2026-05-23', @TargetValueType, 0.2900),
    (@TargetFinancialYearId, 49, '2026-05-25', @TargetValueType, 10.4000),
    (@TargetFinancialYearId, 49, '2026-05-26', @TargetValueType, 0.6900),
    (@TargetFinancialYearId, 49, '2026-05-27', @TargetValueType, 0.0100),
    (@TargetFinancialYearId, 49, '2026-05-28', @TargetValueType, 0.2700),
    (@TargetFinancialYearId, 49, '2026-05-29', @TargetValueType, 2.5300),
    (@TargetFinancialYearId, 49, '2026-05-30', @TargetValueType, 0.4500),
    (@TargetFinancialYearId, 49, '2026-06-02', @TargetValueType, 1.3500),
    (@TargetFinancialYearId, 49, '2026-06-04', @TargetValueType, 0.4200),
    (@TargetFinancialYearId, 49, '2026-06-05', @TargetValueType, 0.5300),
    (@TargetFinancialYearId, 49, '2026-06-06', @TargetValueType, 1.3800),
    (@TargetFinancialYearId, 49, '2026-06-07', @TargetValueType, 0.2800),
    (@TargetFinancialYearId, 49, '2026-06-09', @TargetValueType, 0.0500),
    (@TargetFinancialYearId, 49, '2026-06-10', @TargetValueType, 0.6000),
    (@TargetFinancialYearId, 49, '2026-06-11', @TargetValueType, 1.4500),
    (@TargetFinancialYearId, 49, '2026-06-12', @TargetValueType, 0.6300),
    (@TargetFinancialYearId, 49, '2026-06-13', @TargetValueType, 0.8400),
    (@TargetFinancialYearId, 49, '2026-06-15', @TargetValueType, 0.9500),
    (@TargetFinancialYearId, 49, '2026-06-16', @TargetValueType, 1.4800),
    (@TargetFinancialYearId, 49, '2026-06-17', @TargetValueType, 0.2400),
    (@TargetFinancialYearId, 49, '2026-06-18', @TargetValueType, 0.3800),
    (@TargetFinancialYearId, 49, '2026-06-19', @TargetValueType, 0.8200),
    (@TargetFinancialYearId, 49, '2026-06-20', @TargetValueType, 0.5800),
    (@TargetFinancialYearId, 49, '2026-06-21', @TargetValueType, 0.3000),
    (@TargetFinancialYearId, 49, '2026-06-24', @TargetValueType, 0.2900),
    (@TargetFinancialYearId, 49, '2026-06-25', @TargetValueType, 9.8800),
    (@TargetFinancialYearId, 49, '2026-06-26', @TargetValueType, 1.0200),
    (@TargetFinancialYearId, 49, '2026-06-29', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-06-30', @TargetValueType, 2.4000),
    (@TargetFinancialYearId, 49, '2026-07-01', @TargetValueType, 1.0100),
    (@TargetFinancialYearId, 49, '2026-07-02', @TargetValueType, 0.8700),
    (@TargetFinancialYearId, 49, '2026-07-03', @TargetValueType, 0.7800),
    (@TargetFinancialYearId, 49, '2026-07-04', @TargetValueType, 0.5900),
    (@TargetFinancialYearId, 49, '2026-07-05', @TargetValueType, 0.5300),
    (@TargetFinancialYearId, 49, '2026-07-06', @TargetValueType, 0.7500),
    (@TargetFinancialYearId, 49, '2026-07-07', @TargetValueType, 0.4100),
    (@TargetFinancialYearId, 49, '2026-07-08', @TargetValueType, 0.6500),
    (@TargetFinancialYearId, 49, '2026-07-09', @TargetValueType, 1.3400),
    (@TargetFinancialYearId, 49, '2026-07-10', @TargetValueType, 0.2600),
    (@TargetFinancialYearId, 49, '2026-07-14', @TargetValueType, 1.0700),
    (@TargetFinancialYearId, 49, '2026-07-15', @TargetValueType, 0.3700),
    (@TargetFinancialYearId, 49, '2026-07-16', @TargetValueType, 0.9800),
    (@TargetFinancialYearId, 49, '2026-07-18', @TargetValueType, 0.5300),
    (@TargetFinancialYearId, 49, '2026-07-19', @TargetValueType, 0.1000),
    (@TargetFinancialYearId, 49, '2026-07-20', @TargetValueType, 0.4300),
    (@TargetFinancialYearId, 49, '2026-07-21', @TargetValueType, 1.5600),
    (@TargetFinancialYearId, 49, '2026-07-22', @TargetValueType, 9.5800),
    (@TargetFinancialYearId, 49, '2026-07-23', @TargetValueType, 0.4200),
    (@TargetFinancialYearId, 49, '2026-07-24', @TargetValueType, 0.4500),
    (@TargetFinancialYearId, 49, '2026-07-25', @TargetValueType, 1.7200),
    (@TargetFinancialYearId, 49, '2026-07-27', @TargetValueType, 0.4200),
    (@TargetFinancialYearId, 49, '2026-07-28', @TargetValueType, 0.3600),
    (@TargetFinancialYearId, 49, '2026-07-30', @TargetValueType, 1.7400),
    (@TargetFinancialYearId, 49, '2026-07-31', @TargetValueType, 1.9500),
    (@TargetFinancialYearId, 49, '2026-08-01', @TargetValueType, 0.2600),
    (@TargetFinancialYearId, 49, '2026-08-03', @TargetValueType, 0.5900),
    (@TargetFinancialYearId, 49, '2026-08-04', @TargetValueType, 0.8000),
    (@TargetFinancialYearId, 49, '2026-08-05', @TargetValueType, 0.2600),
    (@TargetFinancialYearId, 49, '2026-08-06', @TargetValueType, 0.5400),
    (@TargetFinancialYearId, 49, '2026-08-07', @TargetValueType, 0.3900),
    (@TargetFinancialYearId, 49, '2026-08-08', @TargetValueType, 0.8100),
    (@TargetFinancialYearId, 49, '2026-08-10', @TargetValueType, 0.0400),
    (@TargetFinancialYearId, 49, '2026-08-11', @TargetValueType, 0.5700),
    (@TargetFinancialYearId, 49, '2026-08-13', @TargetValueType, 0.5400),
    (@TargetFinancialYearId, 49, '2026-08-14', @TargetValueType, 0.2200),
    (@TargetFinancialYearId, 49, '2026-08-15', @TargetValueType, 0.9500),
    (@TargetFinancialYearId, 49, '2026-08-18', @TargetValueType, 0.6600),
    (@TargetFinancialYearId, 49, '2026-08-19', @TargetValueType, 0.7700),
    (@TargetFinancialYearId, 49, '2026-08-21', @TargetValueType, 0.4300),
    (@TargetFinancialYearId, 49, '2026-08-24', @TargetValueType, 1.3100),
    (@TargetFinancialYearId, 49, '2026-08-25', @TargetValueType, 0.4000),
    (@TargetFinancialYearId, 49, '2026-08-27', @TargetValueType, 0.4300),
    (@TargetFinancialYearId, 49, '2026-08-28', @TargetValueType, 0.6800),
    (@TargetFinancialYearId, 49, '2026-08-29', @TargetValueType, 9.9500),
    (@TargetFinancialYearId, 49, '2026-08-30', @TargetValueType, 0.4300),
    (@TargetFinancialYearId, 49, '2026-09-01', @TargetValueType, 0.5400),
    (@TargetFinancialYearId, 49, '2026-09-02', @TargetValueType, 0.5400),
    (@TargetFinancialYearId, 49, '2026-09-03', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-09-04', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-09-07', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-09-08', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-09-09', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-09-10', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-09-11', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-09-14', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-09-16', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-09-17', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-09-18', @TargetValueType, 9.0000),
    (@TargetFinancialYearId, 49, '2026-09-23', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-09-30', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-10-07', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-10-14', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-10-21', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-10-28', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-11-04', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-11-11', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-11-18', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-11-25', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-12-02', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-12-09', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-12-16', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-12-23', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2026-12-30', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2027-01-06', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2027-01-13', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2027-01-20', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2027-01-27', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2027-02-03', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2027-02-10', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2027-02-17', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2027-02-24', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2027-03-03', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2027-03-10', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2027-03-17', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2027-03-24', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 49, '2027-03-31', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 50, '2026-05-06', @TargetValueType, 665.9300),
    (@TargetFinancialYearId, 50, '2026-06-06', @TargetValueType, 679.2100),
    (@TargetFinancialYearId, 50, '2026-07-06', @TargetValueType, 662.3700),
    (@TargetFinancialYearId, 50, '2026-08-06', @TargetValueType, 624.7900),
    (@TargetFinancialYearId, 50, '2026-09-05', @TargetValueType, 574.4500),
    (@TargetFinancialYearId, 51, '2026-04-10', @TargetValueType, 1.8100),
    (@TargetFinancialYearId, 51, '2026-04-13', @TargetValueType, 38.0800),
    (@TargetFinancialYearId, 51, '2026-04-20', @TargetValueType, 127.1100),
    (@TargetFinancialYearId, 51, '2026-05-08', @TargetValueType, 1.0900),
    (@TargetFinancialYearId, 51, '2026-05-14', @TargetValueType, 76.2400),
    (@TargetFinancialYearId, 51, '2026-05-20', @TargetValueType, 186.7500),
    (@TargetFinancialYearId, 51, '2026-06-10', @TargetValueType, 3.2600),
    (@TargetFinancialYearId, 51, '2026-06-12', @TargetValueType, 56.3300),
    (@TargetFinancialYearId, 51, '2026-06-20', @TargetValueType, 170.6700),
    (@TargetFinancialYearId, 51, '2026-07-10', @TargetValueType, 1.7800),
    (@TargetFinancialYearId, 51, '2026-07-14', @TargetValueType, 56.9000),
    (@TargetFinancialYearId, 51, '2026-07-20', @TargetValueType, 221.7500),
    (@TargetFinancialYearId, 51, '2026-08-10', @TargetValueType, 1.2700),
    (@TargetFinancialYearId, 51, '2026-08-14', @TargetValueType, 34.7600),
    (@TargetFinancialYearId, 51, '2026-08-20', @TargetValueType, 278.4500),
    (@TargetFinancialYearId, 51, '2026-09-10', @TargetValueType, 2.0000),
    (@TargetFinancialYearId, 51, '2026-09-11', @TargetValueType, 40.0000),
    (@TargetFinancialYearId, 51, '2026-09-19', @TargetValueType, 270.0000),
    (@TargetFinancialYearId, 52, '2026-05-26', @TargetValueType, 3.9900),
    (@TargetFinancialYearId, 52, '2026-05-27', @TargetValueType, 1.2100),
    (@TargetFinancialYearId, 52, '2026-06-04', @TargetValueType, 1.2300),
    (@TargetFinancialYearId, 52, '2026-06-11', @TargetValueType, 6.0100),
    (@TargetFinancialYearId, 52, '2026-06-19', @TargetValueType, 0.7000),
    (@TargetFinancialYearId, 52, '2026-06-24', @TargetValueType, 0.0400),
    (@TargetFinancialYearId, 52, '2026-06-25', @TargetValueType, 5.5400),
    (@TargetFinancialYearId, 52, '2026-06-26', @TargetValueType, 0.5300),
    (@TargetFinancialYearId, 52, '2026-07-02', @TargetValueType, 4.5200),
    (@TargetFinancialYearId, 52, '2026-07-03', @TargetValueType, 0.1700),
    (@TargetFinancialYearId, 52, '2026-07-08', @TargetValueType, 1.2200),
    (@TargetFinancialYearId, 52, '2026-07-11', @TargetValueType, 0.0100),
    (@TargetFinancialYearId, 52, '2026-07-16', @TargetValueType, 0.7200),
    (@TargetFinancialYearId, 52, '2026-07-20', @TargetValueType, 1.3400),
    (@TargetFinancialYearId, 52, '2026-07-22', @TargetValueType, 0.0900),
    (@TargetFinancialYearId, 52, '2026-07-27', @TargetValueType, 0.1500),
    (@TargetFinancialYearId, 52, '2026-07-28', @TargetValueType, 1.5600),
    (@TargetFinancialYearId, 52, '2026-07-29', @TargetValueType, 3.5000),
    (@TargetFinancialYearId, 52, '2026-08-01', @TargetValueType, 4.3600),
    (@TargetFinancialYearId, 52, '2026-08-05', @TargetValueType, 0.4800),
    (@TargetFinancialYearId, 52, '2026-08-07', @TargetValueType, 1.4400),
    (@TargetFinancialYearId, 52, '2026-08-10', @TargetValueType, 0.1800),
    (@TargetFinancialYearId, 52, '2026-08-11', @TargetValueType, 0.1300),
    (@TargetFinancialYearId, 52, '2026-08-13', @TargetValueType, 5.0400),
    (@TargetFinancialYearId, 52, '2026-08-14', @TargetValueType, 0.1100),
    (@TargetFinancialYearId, 52, '2026-08-20', @TargetValueType, 2.3000),
    (@TargetFinancialYearId, 52, '2026-08-21', @TargetValueType, 0.0100),
    (@TargetFinancialYearId, 52, '2026-08-25', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 52, '2026-08-27', @TargetValueType, 0.2500),
    (@TargetFinancialYearId, 52, '2026-09-10', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-09-11', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-09-14', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-09-15', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-09-16', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-09-17', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-09-18', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-09-21', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-09-22', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-09-23', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-09-24', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-09-25', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-09-28', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-09-29', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-09-30', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-01', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-02', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-05', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-06', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-07', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-08', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-09', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-12', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-13', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-14', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-15', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-16', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-19', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-20', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-21', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-22', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-23', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-26', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-27', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-28', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-29', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-10-30', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-02', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-03', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-04', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-05', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-06', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-09', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-10', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-11', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-12', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-13', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-16', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-17', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-18', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-19', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-20', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-23', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-24', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-25', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-26', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-27', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-11-30', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-01', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-02', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-03', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-04', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-07', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-08', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-09', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-10', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-11', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-14', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-15', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-16', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-17', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-18', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-21', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-22', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-23', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-24', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-25', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-28', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-29', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-30', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2026-12-31', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-01', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-04', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-05', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-06', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-07', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-08', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-11', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-12', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-13', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-14', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-15', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-18', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-19', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-20', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-21', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-22', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-25', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-26', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-27', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-28', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-01-29', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-01', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-02', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-03', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-04', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-05', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-08', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-09', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-10', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-11', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-12', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-15', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-16', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-17', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-18', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-19', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-22', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-23', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-24', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-25', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-02-26', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-01', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-02', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-03', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-04', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-05', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-08', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-09', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-10', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-11', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-12', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-15', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-16', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-17', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-18', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-19', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-22', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-23', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-24', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-25', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-26', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-29', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-30', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 52, '2027-03-31', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 55, '2026-06-30', @TargetValueType, 0.1900),
    (@TargetFinancialYearId, 56, '2026-04-09', @TargetValueType, 403.0000),
    (@TargetFinancialYearId, 56, '2026-04-13', @TargetValueType, 6.5000),
    (@TargetFinancialYearId, 56, '2026-04-15', @TargetValueType, 550.0000),
    (@TargetFinancialYearId, 56, '2026-04-16', @TargetValueType, 498.0000),
    (@TargetFinancialYearId, 56, '2026-04-17', @TargetValueType, 817.5000),
    (@TargetFinancialYearId, 56, '2026-04-18', @TargetValueType, 6.5000),
    (@TargetFinancialYearId, 56, '2026-04-20', @TargetValueType, 492.5000),
    (@TargetFinancialYearId, 56, '2026-04-22', @TargetValueType, 27.0000),
    (@TargetFinancialYearId, 56, '2026-04-27', @TargetValueType, 1021.0000),
    (@TargetFinancialYearId, 56, '2026-04-28', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 56, '2026-04-30', @TargetValueType, 380.0000),
    (@TargetFinancialYearId, 56, '2026-05-02', @TargetValueType, 9.0000),
    (@TargetFinancialYearId, 56, '2026-05-04', @TargetValueType, 597.0000),
    (@TargetFinancialYearId, 56, '2026-05-05', @TargetValueType, 235.0000),
    (@TargetFinancialYearId, 56, '2026-05-08', @TargetValueType, 130.0000),
    (@TargetFinancialYearId, 56, '2026-05-11', @TargetValueType, 500.0000),
    (@TargetFinancialYearId, 56, '2026-05-18', @TargetValueType, 1665.0000),
    (@TargetFinancialYearId, 56, '2026-05-20', @TargetValueType, 35.0000),
    (@TargetFinancialYearId, 56, '2026-05-22', @TargetValueType, 135.0000),
    (@TargetFinancialYearId, 56, '2026-05-25', @TargetValueType, 570.0000),
    (@TargetFinancialYearId, 56, '2026-05-27', @TargetValueType, 65.0000),
    (@TargetFinancialYearId, 56, '2026-05-29', @TargetValueType, 505.0000),
    (@TargetFinancialYearId, 56, '2026-06-03', @TargetValueType, 107.0000),
    (@TargetFinancialYearId, 56, '2026-06-05', @TargetValueType, 128.0000),
    (@TargetFinancialYearId, 56, '2026-06-08', @TargetValueType, 577.0000),
    (@TargetFinancialYearId, 56, '2026-06-10', @TargetValueType, 141.0000),
    (@TargetFinancialYearId, 56, '2026-06-12', @TargetValueType, 727.0000),
    (@TargetFinancialYearId, 56, '2026-06-15', @TargetValueType, 100.0000),
    (@TargetFinancialYearId, 56, '2026-06-30', @TargetValueType, 1024.5000),
    (@TargetFinancialYearId, 56, '2026-07-01', @TargetValueType, 25.0000),
    (@TargetFinancialYearId, 56, '2026-07-02', @TargetValueType, 590.0000),
    (@TargetFinancialYearId, 56, '2026-07-03', @TargetValueType, 1004.5000),
    (@TargetFinancialYearId, 56, '2026-07-04', @TargetValueType, 12.5000),
    (@TargetFinancialYearId, 56, '2026-07-06', @TargetValueType, 82.0000),
    (@TargetFinancialYearId, 56, '2026-07-08', @TargetValueType, 18.5000),
    (@TargetFinancialYearId, 56, '2026-07-09', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 56, '2026-07-10', @TargetValueType, 70.0000),
    (@TargetFinancialYearId, 56, '2026-08-24', @TargetValueType, 0.1600),
    (@TargetFinancialYearId, 57, '2026-04-01', @TargetValueType, 2.0000),
    (@TargetFinancialYearId, 57, '2026-04-02', @TargetValueType, 268.9700),
    (@TargetFinancialYearId, 57, '2026-04-03', @TargetValueType, 5.5000),
    (@TargetFinancialYearId, 57, '2026-04-04', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 57, '2026-04-06', @TargetValueType, 116.9500),
    (@TargetFinancialYearId, 57, '2026-04-07', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-04-08', @TargetValueType, 317.4900),
    (@TargetFinancialYearId, 57, '2026-04-09', @TargetValueType, 112.4900),
    (@TargetFinancialYearId, 57, '2026-04-10', @TargetValueType, 606.9900),
    (@TargetFinancialYearId, 57, '2026-04-11', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 57, '2026-04-13', @TargetValueType, 112.4600),
    (@TargetFinancialYearId, 57, '2026-04-14', @TargetValueType, 2.0000);

INSERT INTO #ExcelMigrationStaging (FinancialYearId, CategoryId, EntryDate, ValueType, Amount) VALUES
    (@TargetFinancialYearId, 57, '2026-04-15', @TargetValueType, 359.4700),
    (@TargetFinancialYearId, 57, '2026-04-16', @TargetValueType, 454.4900),
    (@TargetFinancialYearId, 57, '2026-04-17', @TargetValueType, 457.0000),
    (@TargetFinancialYearId, 57, '2026-04-20', @TargetValueType, 94.0000),
    (@TargetFinancialYearId, 57, '2026-04-21', @TargetValueType, 112.4200),
    (@TargetFinancialYearId, 57, '2026-04-22', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-04-24', @TargetValueType, 227.4700),
    (@TargetFinancialYearId, 57, '2026-04-27', @TargetValueType, 692.4500),
    (@TargetFinancialYearId, 57, '2026-04-28', @TargetValueType, 116.4800),
    (@TargetFinancialYearId, 57, '2026-04-29', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-04-30', @TargetValueType, 117.4800),
    (@TargetFinancialYearId, 57, '2026-05-02', @TargetValueType, 2.0000),
    (@TargetFinancialYearId, 57, '2026-05-04', @TargetValueType, 532.4400),
    (@TargetFinancialYearId, 57, '2026-05-05', @TargetValueType, 156.4800),
    (@TargetFinancialYearId, 57, '2026-05-06', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-05-07', @TargetValueType, 118.4800),
    (@TargetFinancialYearId, 57, '2026-05-08', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-05-11', @TargetValueType, 174.4500),
    (@TargetFinancialYearId, 57, '2026-05-12', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-05-13', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-05-14', @TargetValueType, 117.9800),
    (@TargetFinancialYearId, 57, '2026-05-15', @TargetValueType, 140.4800),
    (@TargetFinancialYearId, 57, '2026-05-16', @TargetValueType, 486.0000),
    (@TargetFinancialYearId, 57, '2026-05-18', @TargetValueType, 806.4500),
    (@TargetFinancialYearId, 57, '2026-05-19', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-05-20', @TargetValueType, 116.9800),
    (@TargetFinancialYearId, 57, '2026-05-21', @TargetValueType, 317.4800),
    (@TargetFinancialYearId, 57, '2026-05-22', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-05-23', @TargetValueType, 6.0000),
    (@TargetFinancialYearId, 57, '2026-05-25', @TargetValueType, 70.0000),
    (@TargetFinancialYearId, 57, '2026-05-26', @TargetValueType, 373.4400),
    (@TargetFinancialYearId, 57, '2026-05-27', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-05-29', @TargetValueType, 112.4700),
    (@TargetFinancialYearId, 57, '2026-05-30', @TargetValueType, 100.0000),
    (@TargetFinancialYearId, 57, '2026-06-01', @TargetValueType, 202.4500),
    (@TargetFinancialYearId, 57, '2026-06-02', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-06-03', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-06-04', @TargetValueType, 166.4800),
    (@TargetFinancialYearId, 57, '2026-06-05', @TargetValueType, 117.4800),
    (@TargetFinancialYearId, 57, '2026-06-06', @TargetValueType, 12.5000),
    (@TargetFinancialYearId, 57, '2026-06-08', @TargetValueType, 172.4500),
    (@TargetFinancialYearId, 57, '2026-06-09', @TargetValueType, 118.9800),
    (@TargetFinancialYearId, 57, '2026-06-10', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-06-11', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-06-12', @TargetValueType, 519.9800),
    (@TargetFinancialYearId, 57, '2026-06-13', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 57, '2026-06-15', @TargetValueType, 358.9500),
    (@TargetFinancialYearId, 57, '2026-06-16', @TargetValueType, 206.9800),
    (@TargetFinancialYearId, 57, '2026-06-17', @TargetValueType, 117.4800),
    (@TargetFinancialYearId, 57, '2026-06-18', @TargetValueType, 120.8800),
    (@TargetFinancialYearId, 57, '2026-06-19', @TargetValueType, 132.4800),
    (@TargetFinancialYearId, 57, '2026-06-20', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 57, '2026-06-22', @TargetValueType, 230.9500),
    (@TargetFinancialYearId, 57, '2026-06-23', @TargetValueType, 128.9800),
    (@TargetFinancialYearId, 57, '2026-06-24', @TargetValueType, 117.4800),
    (@TargetFinancialYearId, 57, '2026-06-25', @TargetValueType, 317.4800),
    (@TargetFinancialYearId, 57, '2026-06-26', @TargetValueType, 10.0000),
    (@TargetFinancialYearId, 57, '2026-06-27', @TargetValueType, 4.5000),
    (@TargetFinancialYearId, 57, '2026-06-29', @TargetValueType, 395.6300),
    (@TargetFinancialYearId, 57, '2026-06-30', @TargetValueType, 876.0800),
    (@TargetFinancialYearId, 57, '2026-07-01', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-07-03', @TargetValueType, 123.9700),
    (@TargetFinancialYearId, 57, '2026-07-06', @TargetValueType, 244.4500),
    (@TargetFinancialYearId, 57, '2026-07-07', @TargetValueType, 113.9800),
    (@TargetFinancialYearId, 57, '2026-07-08', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-07-09', @TargetValueType, 116.4800),
    (@TargetFinancialYearId, 57, '2026-07-10', @TargetValueType, 126.1800),
    (@TargetFinancialYearId, 57, '2026-07-11', @TargetValueType, 6.5000),
    (@TargetFinancialYearId, 57, '2026-07-12', @TargetValueType, 1.5000),
    (@TargetFinancialYearId, 57, '2026-07-13', @TargetValueType, 118.9500),
    (@TargetFinancialYearId, 57, '2026-07-14', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-07-15', @TargetValueType, 28.0000),
    (@TargetFinancialYearId, 57, '2026-07-16', @TargetValueType, 167.4700),
    (@TargetFinancialYearId, 57, '2026-07-17', @TargetValueType, 1429.8800),
    (@TargetFinancialYearId, 57, '2026-07-18', @TargetValueType, 17.0000),
    (@TargetFinancialYearId, 57, '2026-07-20', @TargetValueType, 11.0000),
    (@TargetFinancialYearId, 57, '2026-07-21', @TargetValueType, 59.4900),
    (@TargetFinancialYearId, 57, '2026-07-22', @TargetValueType, 62.9900),
    (@TargetFinancialYearId, 57, '2026-07-23', @TargetValueType, 56.9900),
    (@TargetFinancialYearId, 57, '2026-07-24', @TargetValueType, 60.4900),
    (@TargetFinancialYearId, 57, '2026-07-25', @TargetValueType, 10.0000),
    (@TargetFinancialYearId, 57, '2026-07-26', @TargetValueType, 3.5000),
    (@TargetFinancialYearId, 57, '2026-07-27', @TargetValueType, 59.9700),
    (@TargetFinancialYearId, 57, '2026-07-28', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 57, '2026-07-29', @TargetValueType, 6.7000),
    (@TargetFinancialYearId, 57, '2026-07-30', @TargetValueType, 53.9000),
    (@TargetFinancialYearId, 57, '2026-07-31', @TargetValueType, 146.4800),
    (@TargetFinancialYearId, 57, '2026-08-01', @TargetValueType, 7.5000),
    (@TargetFinancialYearId, 57, '2026-08-03', @TargetValueType, 122.9500),
    (@TargetFinancialYearId, 57, '2026-08-04', @TargetValueType, 122.9800),
    (@TargetFinancialYearId, 57, '2026-08-05', @TargetValueType, 141.4800),
    (@TargetFinancialYearId, 57, '2026-08-06', @TargetValueType, 115.4800),
    (@TargetFinancialYearId, 57, '2026-08-07', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-08-08', @TargetValueType, 2.5000),
    (@TargetFinancialYearId, 57, '2026-08-10', @TargetValueType, 147.4500),
    (@TargetFinancialYearId, 57, '2026-08-11', @TargetValueType, 560.4800),
    (@TargetFinancialYearId, 57, '2026-08-12', @TargetValueType, 113.4800),
    (@TargetFinancialYearId, 57, '2026-08-13', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-08-14', @TargetValueType, 139.9800),
    (@TargetFinancialYearId, 57, '2026-08-17', @TargetValueType, 467.3500),
    (@TargetFinancialYearId, 57, '2026-08-18', @TargetValueType, 2076.4800),
    (@TargetFinancialYearId, 57, '2026-08-19', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-08-20', @TargetValueType, 113.4800),
    (@TargetFinancialYearId, 57, '2026-08-21', @TargetValueType, 116.9800),
    (@TargetFinancialYearId, 57, '2026-08-22', @TargetValueType, 4.5000),
    (@TargetFinancialYearId, 57, '2026-08-23', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 57, '2026-08-24', @TargetValueType, 121.4500),
    (@TargetFinancialYearId, 57, '2026-08-25', @TargetValueType, 120.9800),
    (@TargetFinancialYearId, 57, '2026-08-26', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 57, '2026-08-27', @TargetValueType, 852.9700),
    (@TargetFinancialYearId, 57, '2026-08-28', @TargetValueType, 118.4800),
    (@TargetFinancialYearId, 57, '2026-08-29', @TargetValueType, 2.0000),
    (@TargetFinancialYearId, 57, '2026-08-31', @TargetValueType, 119.7500),
    (@TargetFinancialYearId, 57, '2026-09-01', @TargetValueType, 112.4800),
    (@TargetFinancialYearId, 57, '2026-09-02', @TargetValueType, 114.3800),
    (@TargetFinancialYearId, 57, '2026-09-03', @TargetValueType, 812.4800),
    (@TargetFinancialYearId, 57, '2026-09-05', @TargetValueType, 12.0000),
    (@TargetFinancialYearId, 57, '2026-09-10', @TargetValueType, 35.0000),
    (@TargetFinancialYearId, 57, '2026-09-11', @TargetValueType, 150.0000),
    (@TargetFinancialYearId, 57, '2026-09-16', @TargetValueType, 38.0000),
    (@TargetFinancialYearId, 57, '2026-09-17', @TargetValueType, 157.0000),
    (@TargetFinancialYearId, 57, '2026-09-18', @TargetValueType, 717.0000),
    (@TargetFinancialYearId, 57, '2026-09-19', @TargetValueType, 2.2000),
    (@TargetFinancialYearId, 59, '2026-06-25', @TargetValueType, 498.8900),
    (@TargetFinancialYearId, 59, '2026-07-30', @TargetValueType, 1492.9300),
    (@TargetFinancialYearId, 59, '2026-09-03', @TargetValueType, 643.0600),
    (@TargetFinancialYearId, 63, '2026-04-07', @TargetValueType, 0.0400),
    (@TargetFinancialYearId, 63, '2026-04-30', @TargetValueType, 14.3400),
    (@TargetFinancialYearId, 63, '2026-05-06', @TargetValueType, -14.9700),
    (@TargetFinancialYearId, 63, '2026-05-07', @TargetValueType, 21.1000),
    (@TargetFinancialYearId, 63, '2026-06-06', @TargetValueType, 24.6900),
    (@TargetFinancialYearId, 63, '2026-06-15', @TargetValueType, 150.0000),
    (@TargetFinancialYearId, 63, '2026-07-07', @TargetValueType, 7.5500),
    (@TargetFinancialYearId, 63, '2026-08-07', @TargetValueType, 21.3900),
    (@TargetFinancialYearId, 63, '2026-09-07', @TargetValueType, 7.0000),
    (@TargetFinancialYearId, 63, '2026-09-15', @TargetValueType, 300.0000),
    (@TargetFinancialYearId, 64, '2026-04-02', @TargetValueType, 12.3500),
    (@TargetFinancialYearId, 64, '2026-04-03', @TargetValueType, 0.1400),
    (@TargetFinancialYearId, 64, '2026-04-06', @TargetValueType, 0.0700),
    (@TargetFinancialYearId, 64, '2026-04-07', @TargetValueType, 2.2100),
    (@TargetFinancialYearId, 64, '2026-04-08', @TargetValueType, 1.8300),
    (@TargetFinancialYearId, 64, '2026-04-09', @TargetValueType, 0.1000),
    (@TargetFinancialYearId, 64, '2026-04-10', @TargetValueType, 1.5800),
    (@TargetFinancialYearId, 64, '2026-04-13', @TargetValueType, -0.5800),
    (@TargetFinancialYearId, 64, '2026-04-15', @TargetValueType, 0.7900),
    (@TargetFinancialYearId, 64, '2026-04-17', @TargetValueType, 1.1200),
    (@TargetFinancialYearId, 64, '2026-04-21', @TargetValueType, 1.4100),
    (@TargetFinancialYearId, 64, '2026-04-22', @TargetValueType, -0.0100),
    (@TargetFinancialYearId, 64, '2026-04-28', @TargetValueType, -0.1000),
    (@TargetFinancialYearId, 64, '2026-04-29', @TargetValueType, 0.3300),
    (@TargetFinancialYearId, 64, '2026-04-30', @TargetValueType, 18.8100),
    (@TargetFinancialYearId, 64, '2026-05-04', @TargetValueType, 7.0200),
    (@TargetFinancialYearId, 64, '2026-05-05', @TargetValueType, 3.3900),
    (@TargetFinancialYearId, 64, '2026-05-07', @TargetValueType, 0.1800),
    (@TargetFinancialYearId, 64, '2026-05-08', @TargetValueType, 0.8900),
    (@TargetFinancialYearId, 64, '2026-05-11', @TargetValueType, 0.1900),
    (@TargetFinancialYearId, 64, '2026-05-12', @TargetValueType, 0.6600),
    (@TargetFinancialYearId, 64, '2026-05-15', @TargetValueType, 0.6800),
    (@TargetFinancialYearId, 64, '2026-05-18', @TargetValueType, -0.2400),
    (@TargetFinancialYearId, 64, '2026-05-19', @TargetValueType, 1.2600),
    (@TargetFinancialYearId, 64, '2026-05-21', @TargetValueType, -0.0600),
    (@TargetFinancialYearId, 64, '2026-05-22', @TargetValueType, 0.5900),
    (@TargetFinancialYearId, 64, '2026-05-27', @TargetValueType, -0.0500),
    (@TargetFinancialYearId, 64, '2026-05-28', @TargetValueType, 0.1300),
    (@TargetFinancialYearId, 64, '2026-05-29', @TargetValueType, 0.0400),
    (@TargetFinancialYearId, 64, '2026-05-30', @TargetValueType, 26.3600),
    (@TargetFinancialYearId, 64, '2026-06-01', @TargetValueType, 11.1500),
    (@TargetFinancialYearId, 64, '2026-06-02', @TargetValueType, 3.4500),
    (@TargetFinancialYearId, 64, '2026-06-03', @TargetValueType, 0.3400),
    (@TargetFinancialYearId, 64, '2026-06-05', @TargetValueType, 1.1900),
    (@TargetFinancialYearId, 64, '2026-06-08', @TargetValueType, 0.4300),
    (@TargetFinancialYearId, 64, '2026-06-09', @TargetValueType, 0.5400),
    (@TargetFinancialYearId, 64, '2026-06-10', @TargetValueType, 0.1300),
    (@TargetFinancialYearId, 64, '2026-06-12', @TargetValueType, 1.6600),
    (@TargetFinancialYearId, 64, '2026-06-16', @TargetValueType, 0.8900),
    (@TargetFinancialYearId, 64, '2026-06-17', @TargetValueType, 0.7800),
    (@TargetFinancialYearId, 64, '2026-06-18', @TargetValueType, -0.1200),
    (@TargetFinancialYearId, 64, '2026-06-19', @TargetValueType, 1.1000),
    (@TargetFinancialYearId, 64, '2026-06-22', @TargetValueType, 0.1100),
    (@TargetFinancialYearId, 64, '2026-06-30', @TargetValueType, 29.1100),
    (@TargetFinancialYearId, 64, '2026-07-01', @TargetValueType, 5.7200),
    (@TargetFinancialYearId, 64, '2026-07-02', @TargetValueType, 1.8300),
    (@TargetFinancialYearId, 64, '2026-07-03', @TargetValueType, 6.3100),
    (@TargetFinancialYearId, 64, '2026-07-07', @TargetValueType, 2.1900),
    (@TargetFinancialYearId, 64, '2026-07-10', @TargetValueType, 1.0200),
    (@TargetFinancialYearId, 64, '2026-07-12', @TargetValueType, 0.1600),
    (@TargetFinancialYearId, 64, '2026-07-13', @TargetValueType, 25.6000),
    (@TargetFinancialYearId, 64, '2026-07-14', @TargetValueType, 0.7200),
    (@TargetFinancialYearId, 64, '2026-07-15', @TargetValueType, 0.0800),
    (@TargetFinancialYearId, 64, '2026-07-17', @TargetValueType, 0.8900),
    (@TargetFinancialYearId, 64, '2026-07-18', @TargetValueType, 0.0100),
    (@TargetFinancialYearId, 64, '2026-07-20', @TargetValueType, 0.0100),
    (@TargetFinancialYearId, 64, '2026-07-21', @TargetValueType, 0.7700),
    (@TargetFinancialYearId, 64, '2026-07-22', @TargetValueType, -0.0900),
    (@TargetFinancialYearId, 64, '2026-07-24', @TargetValueType, -0.0700),
    (@TargetFinancialYearId, 64, '2026-07-26', @TargetValueType, -0.0400),
    (@TargetFinancialYearId, 64, '2026-07-27', @TargetValueType, 0.0800),
    (@TargetFinancialYearId, 64, '2026-07-29', @TargetValueType, -0.0600),
    (@TargetFinancialYearId, 64, '2026-07-30', @TargetValueType, 0.0400),
    (@TargetFinancialYearId, 64, '2026-07-31', @TargetValueType, 35.0000),
    (@TargetFinancialYearId, 64, '2026-08-01', @TargetValueType, 0.0600),
    (@TargetFinancialYearId, 64, '2026-08-03', @TargetValueType, 10.9000),
    (@TargetFinancialYearId, 64, '2026-08-04', @TargetValueType, 3.9200),
    (@TargetFinancialYearId, 64, '2026-08-05', @TargetValueType, -0.5300),
    (@TargetFinancialYearId, 64, '2026-08-06', @TargetValueType, -0.0300),
    (@TargetFinancialYearId, 64, '2026-08-07', @TargetValueType, 3.7200),
    (@TargetFinancialYearId, 64, '2026-08-08', @TargetValueType, 0.4100),
    (@TargetFinancialYearId, 64, '2026-08-10', @TargetValueType, -0.0800),
    (@TargetFinancialYearId, 64, '2026-08-11', @TargetValueType, 1.7600),
    (@TargetFinancialYearId, 64, '2026-08-12', @TargetValueType, -0.0900),
    (@TargetFinancialYearId, 64, '2026-08-13', @TargetValueType, 0.1600),
    (@TargetFinancialYearId, 64, '2026-08-14', @TargetValueType, 2.1600),
    (@TargetFinancialYearId, 64, '2026-08-17', @TargetValueType, 0.2400),
    (@TargetFinancialYearId, 64, '2026-08-18', @TargetValueType, 0.4900),
    (@TargetFinancialYearId, 64, '2026-08-21', @TargetValueType, 0.3700),
    (@TargetFinancialYearId, 64, '2026-08-28', @TargetValueType, 0.0300),
    (@TargetFinancialYearId, 64, '2026-08-31', @TargetValueType, 20.1500),
    (@TargetFinancialYearId, 64, '2026-09-01', @TargetValueType, 9.2000),
    (@TargetFinancialYearId, 64, '2026-09-02', @TargetValueType, 0.0900),
    (@TargetFinancialYearId, 64, '2026-09-08', @TargetValueType, 2.0000),
    (@TargetFinancialYearId, 64, '2026-09-11', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 64, '2026-09-18', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 65, '2026-04-02', @TargetValueType, 2.7300),
    (@TargetFinancialYearId, 65, '2026-04-03', @TargetValueType, 0.9000),
    (@TargetFinancialYearId, 65, '2026-04-04', @TargetValueType, 0.0700),
    (@TargetFinancialYearId, 65, '2026-04-06', @TargetValueType, 3.2100),
    (@TargetFinancialYearId, 65, '2026-04-07', @TargetValueType, 3.3000),
    (@TargetFinancialYearId, 65, '2026-04-08', @TargetValueType, 4.5000),
    (@TargetFinancialYearId, 65, '2026-04-09', @TargetValueType, 12.6300),
    (@TargetFinancialYearId, 65, '2026-04-10', @TargetValueType, 5.1400),
    (@TargetFinancialYearId, 65, '2026-04-11', @TargetValueType, 0.5900),
    (@TargetFinancialYearId, 65, '2026-04-13', @TargetValueType, 2.1400),
    (@TargetFinancialYearId, 65, '2026-04-14', @TargetValueType, 0.8300),
    (@TargetFinancialYearId, 65, '2026-04-15', @TargetValueType, 2.0000),
    (@TargetFinancialYearId, 65, '2026-04-16', @TargetValueType, 2.5900),
    (@TargetFinancialYearId, 65, '2026-04-17', @TargetValueType, 3.7100),
    (@TargetFinancialYearId, 65, '2026-04-20', @TargetValueType, 17.4900),
    (@TargetFinancialYearId, 65, '2026-04-21', @TargetValueType, 2.7400),
    (@TargetFinancialYearId, 65, '2026-04-22', @TargetValueType, 5.0100),
    (@TargetFinancialYearId, 65, '2026-04-23', @TargetValueType, 7.9500),
    (@TargetFinancialYearId, 65, '2026-04-24', @TargetValueType, 1.5800),
    (@TargetFinancialYearId, 65, '2026-04-25', @TargetValueType, 0.6300),
    (@TargetFinancialYearId, 65, '2026-04-27', @TargetValueType, 1.2300),
    (@TargetFinancialYearId, 65, '2026-04-28', @TargetValueType, 7.0100),
    (@TargetFinancialYearId, 65, '2026-04-29', @TargetValueType, 8.4500),
    (@TargetFinancialYearId, 65, '2026-04-30', @TargetValueType, 7.4100),
    (@TargetFinancialYearId, 65, '2026-05-04', @TargetValueType, 1.8900),
    (@TargetFinancialYearId, 65, '2026-05-05', @TargetValueType, 3.9800),
    (@TargetFinancialYearId, 65, '2026-05-06', @TargetValueType, 4.1100),
    (@TargetFinancialYearId, 65, '2026-05-07', @TargetValueType, 3.5200),
    (@TargetFinancialYearId, 65, '2026-05-08', @TargetValueType, 5.5900),
    (@TargetFinancialYearId, 65, '2026-05-09', @TargetValueType, 1.8300),
    (@TargetFinancialYearId, 65, '2026-05-11', @TargetValueType, 18.1600),
    (@TargetFinancialYearId, 65, '2026-05-12', @TargetValueType, 7.2300),
    (@TargetFinancialYearId, 65, '2026-05-13', @TargetValueType, 1.7000),
    (@TargetFinancialYearId, 65, '2026-05-14', @TargetValueType, 13.2700),
    (@TargetFinancialYearId, 65, '2026-05-15', @TargetValueType, 0.3200),
    (@TargetFinancialYearId, 65, '2026-05-16', @TargetValueType, 5.4200),
    (@TargetFinancialYearId, 65, '2026-05-18', @TargetValueType, 5.9000),
    (@TargetFinancialYearId, 65, '2026-05-19', @TargetValueType, 14.0400),
    (@TargetFinancialYearId, 65, '2026-05-20', @TargetValueType, 0.1300),
    (@TargetFinancialYearId, 65, '2026-05-21', @TargetValueType, 12.2400),
    (@TargetFinancialYearId, 65, '2026-05-22', @TargetValueType, 9.1100),
    (@TargetFinancialYearId, 65, '2026-05-25', @TargetValueType, 2.4300),
    (@TargetFinancialYearId, 65, '2026-05-26', @TargetValueType, 1.4100),
    (@TargetFinancialYearId, 65, '2026-05-27', @TargetValueType, 8.0300),
    (@TargetFinancialYearId, 65, '2026-05-28', @TargetValueType, 17.6100),
    (@TargetFinancialYearId, 65, '2026-05-29', @TargetValueType, -11.3300),
    (@TargetFinancialYearId, 65, '2026-05-30', @TargetValueType, 1.5800),
    (@TargetFinancialYearId, 65, '2026-06-01', @TargetValueType, 1.9100),
    (@TargetFinancialYearId, 65, '2026-06-02', @TargetValueType, 2.6700),
    (@TargetFinancialYearId, 65, '2026-06-03', @TargetValueType, 4.5700),
    (@TargetFinancialYearId, 65, '2026-06-04', @TargetValueType, 9.8200),
    (@TargetFinancialYearId, 65, '2026-06-05', @TargetValueType, 4.0600),
    (@TargetFinancialYearId, 65, '2026-06-08', @TargetValueType, 3.4900),
    (@TargetFinancialYearId, 65, '2026-06-09', @TargetValueType, 6.9800),
    (@TargetFinancialYearId, 65, '2026-06-10', @TargetValueType, 1.5900),
    (@TargetFinancialYearId, 65, '2026-06-11', @TargetValueType, 9.2000),
    (@TargetFinancialYearId, 65, '2026-06-12', @TargetValueType, 15.3900),
    (@TargetFinancialYearId, 65, '2026-06-15', @TargetValueType, 13.2000),
    (@TargetFinancialYearId, 65, '2026-06-16', @TargetValueType, 5.5200),
    (@TargetFinancialYearId, 65, '2026-06-17', @TargetValueType, 7.0700),
    (@TargetFinancialYearId, 65, '2026-06-18', @TargetValueType, 1.7700),
    (@TargetFinancialYearId, 65, '2026-06-19', @TargetValueType, 5.4800),
    (@TargetFinancialYearId, 65, '2026-06-22', @TargetValueType, 0.8000),
    (@TargetFinancialYearId, 65, '2026-06-23', @TargetValueType, 1.2000),
    (@TargetFinancialYearId, 65, '2026-06-24', @TargetValueType, 4.4200),
    (@TargetFinancialYearId, 65, '2026-06-25', @TargetValueType, 2.6600),
    (@TargetFinancialYearId, 65, '2026-06-26', @TargetValueType, 1.8700),
    (@TargetFinancialYearId, 65, '2026-06-29', @TargetValueType, 1.1700),
    (@TargetFinancialYearId, 65, '2026-06-30', @TargetValueType, 7.0300),
    (@TargetFinancialYearId, 65, '2026-07-01', @TargetValueType, 0.3300),
    (@TargetFinancialYearId, 65, '2026-07-02', @TargetValueType, 26.7300),
    (@TargetFinancialYearId, 65, '2026-07-03', @TargetValueType, 5.1400),
    (@TargetFinancialYearId, 65, '2026-07-06', @TargetValueType, 3.2500),
    (@TargetFinancialYearId, 65, '2026-07-07', @TargetValueType, 14.4400),
    (@TargetFinancialYearId, 65, '2026-07-08', @TargetValueType, 3.6000),
    (@TargetFinancialYearId, 65, '2026-07-09', @TargetValueType, 12.2500),
    (@TargetFinancialYearId, 65, '2026-07-10', @TargetValueType, 5.8000),
    (@TargetFinancialYearId, 65, '2026-07-13', @TargetValueType, 5.1900),
    (@TargetFinancialYearId, 65, '2026-07-14', @TargetValueType, 1.1300),
    (@TargetFinancialYearId, 65, '2026-07-15', @TargetValueType, 0.4500),
    (@TargetFinancialYearId, 65, '2026-07-16', @TargetValueType, 5.8500),
    (@TargetFinancialYearId, 65, '2026-07-17', @TargetValueType, 3.8700),
    (@TargetFinancialYearId, 65, '2026-07-20', @TargetValueType, 5.3100),
    (@TargetFinancialYearId, 65, '2026-07-21', @TargetValueType, 6.0600),
    (@TargetFinancialYearId, 65, '2026-07-22', @TargetValueType, 1.6600),
    (@TargetFinancialYearId, 65, '2026-07-23', @TargetValueType, 5.0600),
    (@TargetFinancialYearId, 65, '2026-07-24', @TargetValueType, 3.0700),
    (@TargetFinancialYearId, 65, '2026-07-27', @TargetValueType, 5.1600),
    (@TargetFinancialYearId, 65, '2026-07-28', @TargetValueType, 3.9100),
    (@TargetFinancialYearId, 65, '2026-07-29', @TargetValueType, 2.4800),
    (@TargetFinancialYearId, 65, '2026-07-30', @TargetValueType, 2.5200),
    (@TargetFinancialYearId, 65, '2026-07-31', @TargetValueType, 1.9500),
    (@TargetFinancialYearId, 65, '2026-08-01', @TargetValueType, 2.5300),
    (@TargetFinancialYearId, 65, '2026-08-03', @TargetValueType, 1.4500),
    (@TargetFinancialYearId, 65, '2026-08-04', @TargetValueType, 7.4300),
    (@TargetFinancialYearId, 65, '2026-08-05', @TargetValueType, 4.8700),
    (@TargetFinancialYearId, 65, '2026-08-06', @TargetValueType, 4.7600),
    (@TargetFinancialYearId, 65, '2026-08-07', @TargetValueType, 8.7700),
    (@TargetFinancialYearId, 65, '2026-08-08', @TargetValueType, 1.7000),
    (@TargetFinancialYearId, 65, '2026-08-10', @TargetValueType, 2.5400),
    (@TargetFinancialYearId, 65, '2026-08-11', @TargetValueType, 2.3200),
    (@TargetFinancialYearId, 65, '2026-08-12', @TargetValueType, 4.6300),
    (@TargetFinancialYearId, 65, '2026-08-13', @TargetValueType, 3.5900),
    (@TargetFinancialYearId, 65, '2026-08-14', @TargetValueType, 8.2600),
    (@TargetFinancialYearId, 65, '2026-08-17', @TargetValueType, 2.3700),
    (@TargetFinancialYearId, 65, '2026-08-18', @TargetValueType, 2.5600),
    (@TargetFinancialYearId, 65, '2026-08-19', @TargetValueType, 3.9500),
    (@TargetFinancialYearId, 65, '2026-08-20', @TargetValueType, 3.6700),
    (@TargetFinancialYearId, 65, '2026-08-21', @TargetValueType, 5.9900),
    (@TargetFinancialYearId, 65, '2026-08-24', @TargetValueType, 2.8600),
    (@TargetFinancialYearId, 65, '2026-08-25', @TargetValueType, 7.7600),
    (@TargetFinancialYearId, 65, '2026-08-26', @TargetValueType, 6.1900),
    (@TargetFinancialYearId, 65, '2026-08-27', @TargetValueType, 4.4400),
    (@TargetFinancialYearId, 65, '2026-08-28', @TargetValueType, 2.3600),
    (@TargetFinancialYearId, 65, '2026-08-31', @TargetValueType, 0.1600),
    (@TargetFinancialYearId, 65, '2026-09-01', @TargetValueType, 1.4300),
    (@TargetFinancialYearId, 65, '2026-09-02', @TargetValueType, 3.9100),
    (@TargetFinancialYearId, 65, '2026-09-03', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-09-04', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-09-05', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-09-07', @TargetValueType, 1.0000),
    (@TargetFinancialYearId, 65, '2026-09-08', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-09-09', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-09-10', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-09-11', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-09-12', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-09-14', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-09-15', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-09-16', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-09-17', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-09-18', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-09-19', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-09-21', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-09-22', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-09-23', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-09-24', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-09-25', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-09-26', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-09-28', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-09-29', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-09-30', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-10-01', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-02', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-03', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-10-05', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-06', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-07', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-10-08', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-09', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-10', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-10-12', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-13', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-14', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-10-15', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-16', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-17', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-10-19', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-20', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-21', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-10-22', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-23', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-24', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-10-26', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-27', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-28', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-10-29', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-30', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-10-31', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-11-02', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-03', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-04', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-11-05', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-06', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-07', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-11-09', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-10', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-11', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-11-12', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-13', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-14', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-11-16', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-17', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-18', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-11-19', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-20', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-21', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-11-23', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-24', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-25', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-11-26', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-27', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-11-28', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-11-30', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-01', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-02', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-12-03', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-04', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-05', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-12-07', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-08', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-09', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-12-10', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-11', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-12', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-12-14', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-15', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-16', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-12-17', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-18', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-19', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-12-21', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-22', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-23', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-12-24', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-25', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-26', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2026-12-28', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-29', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2026-12-30', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2026-12-31', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-01', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-02', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2027-01-04', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-05', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-06', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2027-01-07', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-08', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-09', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2027-01-11', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-12', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-13', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2027-01-14', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-15', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-16', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2027-01-18', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-19', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-20', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2027-01-21', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-22', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-23', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2027-01-25', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-26', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-27', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2027-01-28', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-29', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-01-30', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2027-02-01', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-02', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-03', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2027-02-04', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-05', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-06', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2027-02-08', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-09', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-10', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2027-02-11', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-12', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-13', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2027-02-15', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-16', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-17', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2027-02-18', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-19', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-20', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2027-02-22', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-23', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-24', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2027-02-25', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-26', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-02-27', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2027-03-01', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-02', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-03', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2027-03-04', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-05', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-06', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2027-03-08', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-09', @TargetValueType, 5.0000);

INSERT INTO #ExcelMigrationStaging (FinancialYearId, CategoryId, EntryDate, ValueType, Amount) VALUES
    (@TargetFinancialYearId, 65, '2027-03-10', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2027-03-11', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-12', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-13', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2027-03-15', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-16', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-17', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2027-03-18', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-19', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-20', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2027-03-22', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-23', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-24', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 65, '2027-03-25', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-26', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-27', @TargetValueType, 3.0000),
    (@TargetFinancialYearId, 65, '2027-03-29', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-30', @TargetValueType, 5.0000),
    (@TargetFinancialYearId, 65, '2027-03-31', @TargetValueType, 4.0000),
    (@TargetFinancialYearId, 66, '2026-04-02', @TargetValueType, 33.3800),
    (@TargetFinancialYearId, 66, '2026-04-09', @TargetValueType, 19.1200),
    (@TargetFinancialYearId, 67, '2026-04-02', @TargetValueType, 0.1100),
    (@TargetFinancialYearId, 67, '2026-04-06', @TargetValueType, 0.0700),
    (@TargetFinancialYearId, 67, '2026-04-07', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-04-08', @TargetValueType, 0.3100),
    (@TargetFinancialYearId, 67, '2026-04-09', @TargetValueType, 0.0100),
    (@TargetFinancialYearId, 67, '2026-04-10', @TargetValueType, 0.9500),
    (@TargetFinancialYearId, 67, '2026-04-13', @TargetValueType, 0.0400),
    (@TargetFinancialYearId, 67, '2026-04-15', @TargetValueType, 0.7100),
    (@TargetFinancialYearId, 67, '2026-04-16', @TargetValueType, 0.9800),
    (@TargetFinancialYearId, 67, '2026-04-17', @TargetValueType, 1.2700),
    (@TargetFinancialYearId, 67, '2026-04-20', @TargetValueType, 0.2200),
    (@TargetFinancialYearId, 67, '2026-04-21', @TargetValueType, 0.0800),
    (@TargetFinancialYearId, 67, '2026-04-22', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-04-24', @TargetValueType, 0.2000),
    (@TargetFinancialYearId, 67, '2026-04-27', @TargetValueType, 1.9800),
    (@TargetFinancialYearId, 67, '2026-04-28', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-04-29', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-04-30', @TargetValueType, 14.3800),
    (@TargetFinancialYearId, 67, '2026-05-04', @TargetValueType, 0.3700),
    (@TargetFinancialYearId, 67, '2026-05-05', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-05-06', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-05-07', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-05-08', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-05-11', @TargetValueType, 0.1400),
    (@TargetFinancialYearId, 67, '2026-05-12', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-05-13', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-05-14', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-05-15', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-05-16', @TargetValueType, 1.3700),
    (@TargetFinancialYearId, 67, '2026-05-18', @TargetValueType, 0.2200),
    (@TargetFinancialYearId, 67, '2026-05-19', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-05-20', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-05-21', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-05-22', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-05-25', @TargetValueType, 0.2600),
    (@TargetFinancialYearId, 67, '2026-05-26', @TargetValueType, 3.8700),
    (@TargetFinancialYearId, 67, '2026-05-27', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-05-29', @TargetValueType, 0.0300),
    (@TargetFinancialYearId, 67, '2026-05-30', @TargetValueType, 1.5100),
    (@TargetFinancialYearId, 67, '2026-05-31', @TargetValueType, 10.4200),
    (@TargetFinancialYearId, 67, '2026-06-01', @TargetValueType, 0.0500),
    (@TargetFinancialYearId, 67, '2026-06-02', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-06-03', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-06-04', @TargetValueType, 0.2800),
    (@TargetFinancialYearId, 67, '2026-06-05', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-06-08', @TargetValueType, 0.4000),
    (@TargetFinancialYearId, 67, '2026-06-09', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-06-10', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-06-11', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-06-12', @TargetValueType, 0.2300),
    (@TargetFinancialYearId, 67, '2026-06-15', @TargetValueType, 0.9000),
    (@TargetFinancialYearId, 67, '2026-06-16', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-06-17', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-06-18', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-06-19', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-06-22', @TargetValueType, 0.1300),
    (@TargetFinancialYearId, 67, '2026-06-23', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-06-24', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-06-25', @TargetValueType, 1.1300),
    (@TargetFinancialYearId, 67, '2026-06-29', @TargetValueType, 1.1700),
    (@TargetFinancialYearId, 67, '2026-06-30', @TargetValueType, 18.3100),
    (@TargetFinancialYearId, 67, '2026-07-01', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-07-03', @TargetValueType, 0.0300),
    (@TargetFinancialYearId, 67, '2026-07-06', @TargetValueType, 0.1700),
    (@TargetFinancialYearId, 67, '2026-07-07', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-07-08', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-07-09', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-07-10', @TargetValueType, 0.0300),
    (@TargetFinancialYearId, 67, '2026-07-13', @TargetValueType, 0.0500),
    (@TargetFinancialYearId, 67, '2026-07-14', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-07-15', @TargetValueType, 0.0600),
    (@TargetFinancialYearId, 67, '2026-07-16', @TargetValueType, 0.0300),
    (@TargetFinancialYearId, 67, '2026-07-17', @TargetValueType, 3.4500),
    (@TargetFinancialYearId, 67, '2026-07-20', @TargetValueType, 0.0100),
    (@TargetFinancialYearId, 67, '2026-07-21', @TargetValueType, 0.0100),
    (@TargetFinancialYearId, 67, '2026-07-22', @TargetValueType, 0.0100),
    (@TargetFinancialYearId, 67, '2026-07-23', @TargetValueType, 0.0100),
    (@TargetFinancialYearId, 67, '2026-07-24', @TargetValueType, 0.0300),
    (@TargetFinancialYearId, 67, '2026-07-27', @TargetValueType, 0.0300),
    (@TargetFinancialYearId, 67, '2026-07-30', @TargetValueType, 8.2800),
    (@TargetFinancialYearId, 67, '2026-07-31', @TargetValueType, 0.8200),
    (@TargetFinancialYearId, 67, '2026-08-01', @TargetValueType, 0.1600),
    (@TargetFinancialYearId, 67, '2026-08-03', @TargetValueType, 0.0600),
    (@TargetFinancialYearId, 67, '2026-08-04', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-08-05', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-08-06', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-08-07', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-08-10', @TargetValueType, 0.0500),
    (@TargetFinancialYearId, 67, '2026-08-11', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-08-12', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-08-13', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-08-14', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-08-17', @TargetValueType, 0.0900),
    (@TargetFinancialYearId, 67, '2026-08-18', @TargetValueType, 5.2800),
    (@TargetFinancialYearId, 67, '2026-08-19', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-08-20', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-08-21', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-08-24', @TargetValueType, 0.0500),
    (@TargetFinancialYearId, 67, '2026-08-25', @TargetValueType, 1.2000),
    (@TargetFinancialYearId, 67, '2026-08-27', @TargetValueType, 3.0600),
    (@TargetFinancialYearId, 67, '2026-08-28', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-08-31', @TargetValueType, 0.5800),
    (@TargetFinancialYearId, 67, '2026-09-01', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-09-02', @TargetValueType, 0.0200),
    (@TargetFinancialYearId, 67, '2026-09-03', @TargetValueType, 7.3400),
    (@TargetFinancialYearId, 68, '2026-08-31', @TargetValueType, 695.9500),
    (@TargetFinancialYearId, 68, '2026-10-07', @TargetValueType, 108.1700),
    (@TargetFinancialYearId, 69, '2026-08-31', @TargetValueType, 14.3500),
    (@TargetFinancialYearId, 69, '2026-10-07', @TargetValueType, 1.5900);

DECLARE @StagedRowCount INT;
SELECT @StagedRowCount = COUNT(*) FROM #ExcelMigrationStaging;
PRINT '>> Staging population complete. Total staged rows: ' + CAST(@StagedRowCount AS VARCHAR(10)) + ';';
IF @StagedRowCount <> 1630
    THROW 51001, 'CRITICAL STAGING ERROR: Staged row count is not exactly 1,630!', 1;

DECLARE @StagedDistinctDates INT;
SELECT @StagedDistinctDates = COUNT(DISTINCT EntryDate) FROM #ExcelMigrationStaging;
PRINT '>> Staged operational dates : ' + CAST(@StagedDistinctDates AS VARCHAR(10)) + ' distinct active dates (spanning 365-day fiscal period);';
IF @StagedDistinctDates <> 334
    THROW 51004, 'CRITICAL STAGING ERROR: Staged operational distinct date count is not 334!', 1;

DECLARE @StagedInflowSum DECIMAL(18,4), @StagedOutflowSum DECIMAL(18,4);
SELECT
    @StagedInflowSum  = SUM(CASE WHEN c.SectionName = 'Inflow' THEN s.Amount ELSE 0 END),
    @StagedOutflowSum = SUM(CASE WHEN c.SectionName = 'Outflow' THEN s.Amount ELSE 0 END)
FROM #ExcelMigrationStaging s
INNER JOIN dbo.CashFlowCategories c ON c.CategoryId = s.CategoryId;
PRINT '>> Staged Inflow Control Sum  : ' + CAST(@StagedInflowSum AS VARCHAR(20)) + ' Cr (Expected: 97592.9200);';
PRINT '>> Staged Outflow Control Sum : ' + CAST(@StagedOutflowSum AS VARCHAR(20)) + ' Cr (Expected: 97626.1797);';
IF ABS(@StagedInflowSum - 97592.9200) > 0.05 OR ABS(@StagedOutflowSum - 97626.1797) > 0.05
    THROW 51005, 'CRITICAL STAGING ERROR: Staged control sum variance exceeds tolerance!', 1;

-- 4. PRE-MIGRATION RECONCILIATION SUMMARY
DECLARE @ExactMatchesCount INT;
DECLARE @TestSmokeCount INT;
DECLARE @CalculatedSeedCount INT;
DECLARE @NewInsertsCount INT;

-- Exact seed matches (April 1 & 2 verified detail rows)
SELECT @ExactMatchesCount = COUNT(*)
FROM dbo.CashFlowDailyValues d
WHERE d.FinancialYearId = @TargetFinancialYearId
  AND d.EntryDate <= '2026-04-02'
  AND NOT EXISTS (SELECT 1 FROM #PurgeTargetKeys p WHERE p.CashFlowDailyValueId = d.CashFlowDailyValueId);

-- Redundant calculated borrowing seeds
SELECT @CalculatedSeedCount = COUNT(*)
FROM dbo.CashFlowDailyValues d
INNER JOIN #PurgeTargetKeys p ON p.CashFlowDailyValueId = d.CashFlowDailyValueId AND p.RecordType = 'CALCULATED_SEED';

-- Smoke-test records to be purged
SELECT @TestSmokeCount = COUNT(*)
FROM dbo.CashFlowDailyValues d
INNER JOIN #PurgeTargetKeys p ON p.CashFlowDailyValueId = d.CashFlowDailyValueId AND p.RecordType = 'SMOKE_TEST';

-- Proposed new inserts from staging (1,630 staged - 14 retained Actual seed = 1,616)
SELECT @NewInsertsCount = COUNT(*)
FROM #ExcelMigrationStaging s
WHERE NOT EXISTS (
    SELECT 1 FROM dbo.CashFlowDailyValues d
    WHERE d.FinancialYearId = s.FinancialYearId
      AND d.CategoryId      = s.CategoryId
      AND d.EntryDate       = s.EntryDate
      AND d.ValueType       = s.ValueType
      AND NOT EXISTS (SELECT 1 FROM #PurgeTargetKeys p WHERE p.CashFlowDailyValueId = d.CashFlowDailyValueId)
);

PRINT '--------------------------------------------------------------------------------';
PRINT 'PRE-MIGRATION RECONCILIATION SUMMARY:';
PRINT '   Target Financial Year Calendar Period      : 365 Days (2026-04-01 to 2027-03-31);';
PRINT '   Operational Activity Dates Staged          : 334 Distinct Dates;';
PRINT '   Existing Exact Matches (To PRESERVE)       : ' + CAST(@ExactMatchesCount AS VARCHAR(10)) + ' (14 Actual + 14 Projected);';
PRINT '   Calculated Borrowing Seeds (To PURGE)      : ' + CAST(@CalculatedSeedCount AS VARCHAR(10)) + ' (3 Actual + 3 Projected);';
PRINT '   UI Smoke-Test Records (To PURGE)           : ' + CAST(@TestSmokeCount AS VARCHAR(10)) + ' (33 Actual + 6 Projected);';
PRINT '   Total Proposed Deletions (Exact Keys)      : ' + CAST((@CalculatedSeedCount + @TestSmokeCount) AS VARCHAR(10)) + ' (45 records);';
PRINT '   Total Retained Baseline Records            : ' + CAST(@ExactMatchesCount AS VARCHAR(10)) + ' (28 records);';
PRINT '   New Unique Inserts (from Excel Staging)    : ' + CAST(@NewInsertsCount AS VARCHAR(10)) + ' (1,616 Actual records);';
PRINT '   Final Post-Migration Table Count           : 1,644 (1,630 Actual + 14 Projected);';
PRINT '--------------------------------------------------------------------------------';

IF @ExecutionMode = 'REPORT_ONLY'
BEGIN
    -- Read-only check for already-migrated database
    IF OBJECT_ID('dbo.CashFlowMigrationHistory', 'U') IS NOT NULL
    BEGIN
        IF EXISTS (SELECT 1 FROM dbo.CashFlowMigrationHistory WHERE MigrationId = @MigrationId AND Status = 'COMPLETED')
        BEGIN
            PRINT '>> NOTICE: Migration history record found (MigrationId = ' + @MigrationId + ').';
            PRINT '>> Database has already undergone full migration.';
        END;
    END;
    PRINT '>> ExecutionMode is REPORT_ONLY. Zero modifications made to database.';
    PRINT '>> Migration pre-flight validation completed successfully.';
    RETURN;
END;

-- 5. TRANSACTION-PROTECTED MIGRATION EXECUTION (CLEANSE_AND_MIGRATE MODE)
BEGIN TRANSACTION;
BEGIN TRY
    -- Step 5.1: Concurrency Protection (Acquire Exclusive Application Lock FIRST)
    DECLARE @LockResult INT;
    EXEC @LockResult = sp_getapplock
        @Resource    = 'CPCL_Treasury_CashFlow_Migration_Lock',
        @LockMode    = 'Exclusive',
        @LockOwner   = 'Transaction',
        @LockTimeout = 5000;

    IF @LockResult < 0
    BEGIN
        THROW 51030, 'CRITICAL CONCURRENCY ERROR: Could not acquire exclusive application lock. Another migration session is active.', 1;
    END;
    PRINT '>> Exclusive transaction application lock acquired successfully.';

    -- Step 5.1B: Table-Level Exclusive Lock (Blocks ordinary concurrent application writes and reads)
    SELECT TOP (1) 1 FROM dbo.CashFlowDailyValues WITH (TABLOCKX, HOLDLOCK);
    PRINT '>> Exclusive table lock on CashFlowDailyValues acquired successfully.';

    -- Step 5.2: UNDER LOCK - Check if migration already completed successfully
    IF OBJECT_ID('dbo.CashFlowMigrationHistory', 'U') IS NOT NULL
    BEGIN
        IF EXISTS (
            SELECT 1 FROM dbo.CashFlowMigrationHistory
            WHERE MigrationId = @MigrationId AND Status = 'COMPLETED'
        )
        BEGIN
            PRINT '================================================================================';
            PRINT 'NOTICE: MIGRATION HAS ALREADY COMPLETED (MigrationId = ' + @MigrationId + ')';
            PRINT 'Performing non-destructive validation of final state under lock...';
            PRINT '================================================================================';

            -- Calendar Period Validation: Financial year defines 365 calendar days independently of operational records
            DECLARE @CompletedFyStartDate DATE, @CompletedFyEndDate DATE, @CompletedFyDays INT;
            SELECT @CompletedFyStartDate = StartDate, @CompletedFyEndDate = EndDate, @CompletedFyDays = DATEDIFF(day, StartDate, EndDate) + 1
            FROM dbo.CashFlowFinancialYears
            WHERE FinancialYearId = @TargetFinancialYearId;

            IF @CompletedFyStartDate <> '2026-04-01' OR @CompletedFyEndDate <> '2027-03-31' OR @CompletedFyDays <> 365
                THROW 51028, 'CRITICAL VALIDATION FAILED: Target financial year calendar period is not exactly 365 days from 2026-04-01 to 2027-03-31!', 1;

            DECLARE @ExistingActualCount INT, @ExistingInflow DECIMAL(18,4), @ExistingOutflow DECIMAL(18,4);
            DECLARE @MinDate DATE, @MaxDate DATE, @ExistingDistinctDates INT;
            SELECT
                @ExistingActualCount  = COUNT(*),
                @ExistingInflow       = SUM(CASE WHEN c.SectionName = 'Inflow' THEN d.Amount ELSE 0 END),
                @ExistingOutflow      = SUM(CASE WHEN c.SectionName = 'Outflow' THEN d.Amount ELSE 0 END),
                @MinDate              = MIN(d.EntryDate),
                @MaxDate              = MAX(d.EntryDate),
                @ExistingDistinctDates = COUNT(DISTINCT d.EntryDate)
            FROM dbo.CashFlowDailyValues d
            INNER JOIN dbo.CashFlowCategories c ON c.CategoryId = d.CategoryId
            WHERE d.FinancialYearId = @TargetFinancialYearId AND d.ValueType = @TargetValueType;

            -- Assertion 1: Exact Actual count
            IF @ExistingActualCount <> 1630
                THROW 51020, 'CRITICAL VALIDATION FAILED: Actual row count is not 1,630!', 1;

            -- Assertion 2: Inflow control sum
            IF ABS(@ExistingInflow - 97592.9200) > 0.05
                THROW 51021, 'CRITICAL VALIDATION FAILED: Inflow sum variance exceeds tolerance!', 1;

            -- Assertion 3: Outflow control sum
            IF ABS(@ExistingOutflow - 97626.1797) > 0.05
                THROW 51022, 'CRITICAL VALIDATION FAILED: Outflow sum variance exceeds tolerance!', 1;

            -- Assertion 4: Date boundaries and operational date coverage (334 active operational dates within 365-day FY)
            IF @MinDate <> '2026-04-01' OR @MaxDate <> '2027-03-31' OR @ExistingDistinctDates <> 334
                THROW 51023, 'CRITICAL VALIDATION FAILED: Operational date range boundary mismatch (must cover from 2026-04-01 to 2027-03-31 across 334 distinct active dates)!', 1;

            -- Assertion 5A: Every staged record exists in DB with exact amount
            IF EXISTS (
                SELECT 1 FROM #ExcelMigrationStaging s
                LEFT JOIN dbo.CashFlowDailyValues d
                    ON  d.FinancialYearId = s.FinancialYearId
                    AND d.CategoryId      = s.CategoryId
                    AND d.EntryDate       = s.EntryDate
                    AND d.ValueType       = s.ValueType
                    AND d.Amount          = s.Amount
                WHERE d.CashFlowDailyValueId IS NULL
            )
                THROW 51032, 'CRITICAL VALIDATION FAILED: One or more staged category/date combinations or amounts missing from database!', 1;

            -- Assertion 5B: No unexpected Actual records exist in DB outside staging
            IF EXISTS (
                SELECT 1 FROM dbo.CashFlowDailyValues d
                LEFT JOIN #ExcelMigrationStaging s
                    ON  s.FinancialYearId = d.FinancialYearId
                    AND s.CategoryId      = d.CategoryId
                    AND s.EntryDate       = d.EntryDate
                    AND s.ValueType       = d.ValueType
                    AND s.Amount          = d.Amount
                WHERE d.FinancialYearId = @TargetFinancialYearId
                  AND d.ValueType       = @TargetValueType
                  AND s.CategoryId IS NULL
            )
                THROW 51033, 'CRITICAL VALIDATION FAILED: Unexpected Actual records found in database outside staging!', 1;

            -- Assertion 6: Permitted editable categories (40 categories, active Detail rows, zero inactive)
            IF EXISTS (
                SELECT 1 FROM dbo.CashFlowDailyValues d
                LEFT JOIN dbo.CashFlowCategories c ON c.CategoryId = d.CategoryId
                WHERE d.FinancialYearId = @TargetFinancialYearId
                  AND d.ValueType       = @TargetValueType
                  AND (c.CategoryId IS NULL OR c.IsActive = 0 OR c.RowType <> 'Detail' OR (c.CategoryId NOT BETWEEN 26 AND 41 AND c.CategoryId NOT BETWEEN 46 AND 69))
            )
                THROW 51026, 'CRITICAL VALIDATION FAILED: Unexpected, inactive, or non-permitted categories found in operational detail values!', 1;

            -- Assertion 7: Zero calculated rows stored as operational detail values
            IF EXISTS (
                SELECT 1 FROM dbo.CashFlowDailyValues
                WHERE FinancialYearId = @TargetFinancialYearId
                  AND ValueType       = @TargetValueType
                  AND CategoryId IN (20, 42, 70, 71, 72, 73, 74, 75, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 90, 91)
            )
                THROW 51024, 'CRITICAL VALIDATION FAILED: Calculated rows found in operational detail values!', 1;

            -- Assertion 8: Exact 14 retained Projected records match expected keys and amounts
            IF EXISTS (
                SELECT req.CashFlowDailyValueId
                FROM (VALUES
                    (32, 26, CAST('2026-04-01' AS DATE), CAST(3.4100 AS DECIMAL(18,4))),
                    (33, 57, CAST('2026-04-01' AS DATE), CAST(2.0000 AS DECIMAL(18,4))),
                    (34, 26, CAST('2026-04-02' AS DATE), CAST(8.3400 AS DECIMAL(18,4))),
                    (35, 28, CAST('2026-04-02' AS DATE), CAST(2593.4000 AS DECIMAL(18,4))),
                    (36, 31, CAST('2026-04-02' AS DATE), CAST(1952.0000 AS DECIMAL(18,4))),
                    (37, 33, CAST('2026-04-02' AS DATE), CAST(615.9500 AS DECIMAL(18,4))),
                    (38, 46, CAST('2026-04-02' AS DATE), CAST(4860.9200 AS DECIMAL(18,4))),
                    (39, 48, CAST('2026-04-02' AS DATE), CAST(24.2500 AS DECIMAL(18,4))),
                    (40, 49, CAST('2026-04-02' AS DATE), CAST(1.3300 AS DECIMAL(18,4))),
                    (41, 57, CAST('2026-04-02' AS DATE), CAST(268.9700 AS DECIMAL(18,4))),
                    (42, 64, CAST('2026-04-02' AS DATE), CAST(12.3500 AS DECIMAL(18,4))),
                    (43, 65, CAST('2026-04-02' AS DATE), CAST(2.7300 AS DECIMAL(18,4))),
                    (44, 66, CAST('2026-04-02' AS DATE), CAST(33.3800 AS DECIMAL(18,4))),
                    (45, 67, CAST('2026-04-02' AS DATE), CAST(0.1100 AS DECIMAL(18,4)))
                ) AS req(CashFlowDailyValueId, CategoryId, EntryDate, Amount)
                LEFT JOIN dbo.CashFlowDailyValues d
                    ON  d.CashFlowDailyValueId = req.CashFlowDailyValueId
                    AND d.FinancialYearId      = @TargetFinancialYearId
                    AND d.CategoryId           = req.CategoryId
                    AND d.EntryDate            = req.EntryDate
                    AND d.ValueType            = 'Projected'
                    AND d.Amount               = req.Amount
                WHERE d.CashFlowDailyValueId IS NULL
            )
                THROW 51036, 'CRITICAL VALIDATION FAILED: One or more of the 14 retained Projected records do not match exact expected keys/amounts!', 1;

            -- Assertion 9: Exactly 14 Projected records total
            DECLARE @ExistingProjectedCount INT;
            SELECT @ExistingProjectedCount = COUNT(*) FROM dbo.CashFlowDailyValues WHERE FinancialYearId = @TargetFinancialYearId AND ValueType = 'Projected';
            IF @ExistingProjectedCount <> 14
                THROW 51027, 'CRITICAL VALIDATION FAILED: Projected record count is not exactly 14!', 1;

            PRINT '>> Final state verified under lock: 1,630 Actual rows present covering 2026-04-01 to 2027-03-31 (334 distinct active dates in 365-day fiscal year).';
            PRINT '>> Inflow Control Sum  : ' + CAST(@ExistingInflow AS VARCHAR(20)) + ' Cr (Matched).';
            PRINT '>> Outflow Control Sum : ' + CAST(@ExistingOutflow AS VARCHAR(20)) + ' Cr (Matched).';
            PRINT '>> All 40 editable categories verified active, zero calculated/inactive rows.';
            PRINT '>> Retained 14 Projected records verified intact.';
            PRINT '>> VALIDATION PASS: Database is fully synchronized with Treasury 26-27.xlsx. No further migration needed.';
            COMMIT TRANSACTION; -- Releases lock cleanly
            RETURN;
        END;
    END;

    -- Step 5.3: UNDER LOCK - Validate initial baseline count (Must be exactly 73 records for Target FY)
    DECLARE @BaselineTargetFyCount INT, @BaselineFullTableCount INT;
    SELECT @BaselineTargetFyCount = COUNT(*) FROM dbo.CashFlowDailyValues WHERE FinancialYearId = @TargetFinancialYearId;
    SELECT @BaselineFullTableCount = COUNT(*) FROM dbo.CashFlowDailyValues;
    PRINT '>> Baseline record count under lock (Target FY ' + CAST(@TargetFinancialYearId AS VARCHAR(10)) + '): ' + CAST(@BaselineTargetFyCount AS VARCHAR(10)) + ' records (Full table: ' + CAST(@BaselineFullTableCount AS VARCHAR(10)) + ' records);';
    IF @BaselineTargetFyCount <> 73
    BEGIN
        PRINT 'ERROR: Unexpected initial target FY baseline record count: ' + CAST(@BaselineTargetFyCount AS VARCHAR(10)) + ' (Expected clean baseline: 73).';
        THROW 51025, 'ABORT: Initial database state is unexpected. Aborting to prevent data corruption.', 1;
    END;

    -- Step 5.4: UNDER LOCK - Verify Purge Targets in live database before deletion
    DECLARE @LiveSmokeCount INT, @LiveCalcCount INT;
    SELECT @LiveSmokeCount = COUNT(*)
    FROM dbo.CashFlowDailyValues d
    INNER JOIN #PurgeTargetKeys p
        ON  d.CashFlowDailyValueId = p.CashFlowDailyValueId
        AND d.FinancialYearId      = p.FinancialYearId
        AND d.CategoryId           = p.CategoryId
        AND d.EntryDate            = p.EntryDate
        AND d.ValueType            = p.ValueType
        AND d.Amount               = p.Amount
    WHERE p.RecordType = 'SMOKE_TEST';

    SELECT @LiveCalcCount = COUNT(*)
    FROM dbo.CashFlowDailyValues d
    INNER JOIN #PurgeTargetKeys p
        ON  d.CashFlowDailyValueId = p.CashFlowDailyValueId
        AND d.FinancialYearId      = p.FinancialYearId
        AND d.CategoryId           = p.CategoryId
        AND d.EntryDate            = p.EntryDate
        AND d.ValueType            = p.ValueType
        AND d.Amount               = p.Amount
    WHERE p.RecordType = 'CALCULATED_SEED';

    IF @LiveSmokeCount <> 39
        THROW 51014, 'ABORT: Expected 39 smoke-test records matching exact keys and amounts, but found different count!', 1;

    IF @LiveCalcCount <> 6
        THROW 51015, 'ABORT: Expected 6 calculated seed records matching exact keys and amounts, but found different count!', 1;

    -- Step 5.5: UNDER LOCK - Create Collision-Proof Pre-Migration Table Snapshot (Target Financial Year Scope)
    DECLARE @BackupSuffix VARCHAR(30) = FORMAT(GETDATE(), 'yyyyMMdd_HHmmss') + '_' + SUBSTRING(REPLACE(CAST(NEWID() AS VARCHAR(36)), '-', ''), 1, 8);
    DECLARE @BackupTableName NVARCHAR(128) = N'dbo.CashFlowDailyValues_Backup_' + @BackupSuffix;
    DECLARE @QuotedBackupName NVARCHAR(258) = QUOTENAME(N'dbo') + N'.' + QUOTENAME(N'CashFlowDailyValues_Backup_' + @BackupSuffix);

    IF OBJECT_ID(@BackupTableName, 'U') IS NOT NULL
        THROW 51010, 'CRITICAL ERROR: Backup table name collision detected!', 1;

    -- Snapshot exclusively the target financial year data (Consistent Scope)
    DECLARE @BackupSql NVARCHAR(MAX) = N'SELECT * INTO ' + @QuotedBackupName + N' FROM dbo.CashFlowDailyValues WHERE FinancialYearId = ' + CAST(@TargetFinancialYearId AS NVARCHAR(10)) + N';';
    EXEC sp_executesql @BackupSql;
    PRINT '>> Pre-migration target financial year snapshot created successfully: ' + @BackupTableName;

    -- Verify archive row count before any deletion (Consistent Target FY Scope)
    DECLARE @VerifyArchiveSql NVARCHAR(MAX) = N'SELECT @CountOut = COUNT(*) FROM ' + @QuotedBackupName + N';';
    DECLARE @ArchiveRowCount INT;
    EXEC sp_executesql @VerifyArchiveSql, N'@CountOut INT OUTPUT', @CountOut = @ArchiveRowCount OUTPUT;

    PRINT '>> Table snapshot row count verified: ' + CAST(@ArchiveRowCount AS VARCHAR(10)) + ' records (Expected: ' + CAST(@BaselineTargetFyCount AS VARCHAR(10)) + ').';
    IF @ArchiveRowCount <> @BaselineTargetFyCount
        THROW 51013, 'CRITICAL ERROR: Archive table row count mismatch! Aborting transaction before any deletion.', 1;

    -- Step 5.6: UNDER LOCK - Execute Exact-Key Deletion (45 Records)
    DELETE d
    FROM dbo.CashFlowDailyValues d
    INNER JOIN #PurgeTargetKeys p
        ON  d.CashFlowDailyValueId = p.CashFlowDailyValueId
        AND d.FinancialYearId      = p.FinancialYearId
        AND d.CategoryId           = p.CategoryId
        AND d.EntryDate            = p.EntryDate
        AND d.ValueType            = p.ValueType
        AND d.Amount               = p.Amount;

    DECLARE @DeletedCount INT = @@ROWCOUNT;
    PRINT '>> Purged ' + CAST(@DeletedCount AS VARCHAR(10)) + ' test & redundant calculated records (Expected: 45).';
    IF @DeletedCount <> 45
        THROW 51011, 'ABORT: Purge deletion count mismatch! Expected exactly 45 records.', 1;

    -- Step 5.7: UNDER LOCK - Insert 1,616 New Operational Records from Staging
    INSERT INTO dbo.CashFlowDailyValues (FinancialYearId, CategoryId, EntryDate, ValueType, Amount, CreatedAt)
    SELECT s.FinancialYearId, s.CategoryId, s.EntryDate, s.ValueType, s.Amount, GETDATE()
    FROM #ExcelMigrationStaging s
    WHERE NOT EXISTS (
        SELECT 1 FROM dbo.CashFlowDailyValues d
        WHERE d.FinancialYearId = s.FinancialYearId
          AND d.CategoryId      = s.CategoryId
          AND d.EntryDate       = s.EntryDate
          AND d.ValueType       = s.ValueType
    );
    DECLARE @InsertedCount INT = @@ROWCOUNT;
    PRINT '>> Inserted ' + CAST(@InsertedCount AS VARCHAR(10)) + ' new operational records (Expected: 1,616).';
    IF @InsertedCount <> 1616
        THROW 51012, 'ABORT: Insert count did not match expected 1,616 records!', 1;

    -- Step 5.8: UNDER LOCK - POST-MIGRATION RECONCILIATION ASSERTIONS (10 Rigorous Checks)
    -- Calendar Period Validation: Financial year defines 365 calendar days independently of operational records
    DECLARE @PostFyStartDate DATE, @PostFyEndDate DATE, @PostFyDays INT;
    SELECT @PostFyStartDate = StartDate, @PostFyEndDate = EndDate, @PostFyDays = DATEDIFF(day, StartDate, EndDate) + 1
    FROM dbo.CashFlowFinancialYears
    WHERE FinancialYearId = @TargetFinancialYearId;

    IF @PostFyStartDate <> '2026-04-01' OR @PostFyEndDate <> '2027-03-31' OR @PostFyDays <> 365
        THROW 51029, 'POST-MIGRATION FAILED: Target financial year calendar period is not exactly 365 days from 2026-04-01 to 2027-03-31!', 1;

    DECLARE @ActualTotalCount INT, @ProjectedTotalCount INT;
    DECLARE @ActualInflowSum DECIMAL(18,4), @ActualOutflowSum DECIMAL(18,4), @ActualGrandTotal DECIMAL(18,4);
    DECLARE @PostMinDate DATE, @PostMaxDate DATE, @PostDistinctDates INT;

    SELECT 
        @ActualTotalCount  = COUNT(*),
        @ActualInflowSum   = SUM(CASE WHEN c.SectionName = 'Inflow' THEN d.Amount ELSE 0 END),
        @ActualOutflowSum  = SUM(CASE WHEN c.SectionName = 'Outflow' THEN d.Amount ELSE 0 END),
        @ActualGrandTotal  = SUM(d.Amount),
        @PostMinDate       = MIN(d.EntryDate),
        @PostMaxDate       = MAX(d.EntryDate),
        @PostDistinctDates = COUNT(DISTINCT d.EntryDate)
    FROM dbo.CashFlowDailyValues d
    INNER JOIN dbo.CashFlowCategories c ON c.CategoryId = d.CategoryId
    WHERE d.FinancialYearId = @TargetFinancialYearId AND d.ValueType = @TargetValueType;

    SELECT @ProjectedTotalCount = COUNT(*)
    FROM dbo.CashFlowDailyValues d
    WHERE d.FinancialYearId = @TargetFinancialYearId AND d.ValueType = 'Projected';

    PRINT '--------------------------------------------------------------------------------';
    PRINT 'POST-MIGRATION ASSERTION VERIFICATION:';
    PRINT '   Target FY Calendar Period   : ' + CAST(@PostFyStartDate AS VARCHAR(10)) + ' to ' + CAST(@PostFyEndDate AS VARCHAR(10)) + ' (' + CAST(@PostFyDays AS VARCHAR(10)) + ' days);';
    PRINT '   Staged Expected Inflow Sum : ' + CAST(97592.9200 AS VARCHAR(20));
    PRINT '   Database Actual Inflow Sum : ' + CAST(@ActualInflowSum AS VARCHAR(20));
    PRINT '   Staged Expected Outflow Sum: ' + CAST(97626.1797 AS VARCHAR(20));
    PRINT '   Database Actual Outflow Sum: ' + CAST(@ActualOutflowSum AS VARCHAR(20));
    PRINT '   Database Actual Row Count  : ' + CAST(@ActualTotalCount AS VARCHAR(20)) + ' (Expected: 1,630);';
    PRINT '   Database Projected Count   : ' + CAST(@ProjectedTotalCount AS VARCHAR(20)) + ' (Expected: 14);';
    PRINT '   Total Records in Database  : ' + CAST((@ActualTotalCount + @ProjectedTotalCount) AS VARCHAR(20)) + ' (Expected: 1,644);';
    PRINT '   Operational Distinct Dates : ' + CAST(@PostDistinctDates AS VARCHAR(10)) + ' (Expected: 334);';
    PRINT '   Operational Date Range     : ' + CAST(@PostMinDate AS VARCHAR(10)) + ' to ' + CAST(@PostMaxDate AS VARCHAR(10)) + ';';
    PRINT '--------------------------------------------------------------------------------';

    -- Assertion 1: Exact Actual count (1,630 operational records)
    IF @ActualTotalCount <> 1630
        THROW 51005, 'POST-MIGRATION FAILED: Actual record count is not exactly 1,630!', 1;

    -- Assertion 2: Inflow control sum
    IF ABS(@ActualInflowSum - 97592.9200) > 0.05
        THROW 51007, 'POST-MIGRATION FAILED: Inflow sum variance exceeds tolerance!', 1;

    -- Assertion 3: Outflow control sum
    IF ABS(@ActualOutflowSum - 97626.1797) > 0.05
        THROW 51008, 'POST-MIGRATION FAILED: Outflow sum variance exceeds tolerance!', 1;

    -- Assertion 4: Date boundaries and operational date coverage (334 active operational dates within 365-day FY)
    IF @PostMinDate <> '2026-04-01' OR @PostMaxDate <> '2027-03-31' OR @PostDistinctDates <> 334
        THROW 51009, 'POST-MIGRATION FAILED: Operational date range boundary mismatch (must cover from 2026-04-01 to 2027-03-31 across 334 distinct active dates)!', 1;

    -- Assertion 5A: Staged records exist in database with exact amount
    IF EXISTS (
        SELECT 1 FROM #ExcelMigrationStaging s
        LEFT JOIN dbo.CashFlowDailyValues d
            ON  d.FinancialYearId = s.FinancialYearId
            AND d.CategoryId      = s.CategoryId
            AND d.EntryDate       = s.EntryDate
            AND d.ValueType       = s.ValueType
            AND d.Amount          = s.Amount
        WHERE d.CashFlowDailyValueId IS NULL
    )
        THROW 51032, 'POST-MIGRATION FAILED: One or more staged category/date combinations or amounts missing from database!', 1;

    -- Assertion 5B: No unexpected Actual records exist in DB outside staging (Bidirectional)
    IF EXISTS (
        SELECT 1 FROM dbo.CashFlowDailyValues d
        LEFT JOIN #ExcelMigrationStaging s
            ON  s.FinancialYearId = d.FinancialYearId
            AND s.CategoryId      = d.CategoryId
            AND s.EntryDate       = d.EntryDate
            AND s.ValueType       = d.ValueType
            AND s.Amount          = d.Amount
        WHERE d.FinancialYearId = @TargetFinancialYearId
          AND d.ValueType       = @TargetValueType
          AND s.CategoryId IS NULL
    )
        THROW 51033, 'POST-MIGRATION FAILED: Unexpected Actual records found in database that do not exist in staging!', 1;

    -- Assertion 6: Permitted editable categories (40 categories, active Detail rows, zero inactive)
    IF EXISTS (
        SELECT 1 FROM dbo.CashFlowDailyValues d
        LEFT JOIN dbo.CashFlowCategories c ON c.CategoryId = d.CategoryId
        WHERE d.FinancialYearId = @TargetFinancialYearId
          AND d.ValueType       = @TargetValueType
          AND (c.CategoryId IS NULL OR c.IsActive = 0 OR c.RowType <> 'Detail' OR (c.CategoryId NOT BETWEEN 26 AND 41 AND c.CategoryId NOT BETWEEN 46 AND 69))
    )
        THROW 51026, 'POST-MIGRATION FAILED: Unexpected, inactive, or non-permitted categories found in operational detail values!', 1;

    -- Assertion 7: Zero calculated rows stored as operational detail values
    IF EXISTS (
        SELECT 1 FROM dbo.CashFlowDailyValues
        WHERE FinancialYearId = @TargetFinancialYearId
          AND ValueType       = @TargetValueType
          AND CategoryId IN (20, 42, 70, 71, 72, 73, 74, 75, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 90, 91)
    )
        THROW 51024, 'POST-MIGRATION FAILED: Calculated rows found in operational detail values!', 1;

    -- Assertion 8: Exact 14 retained Projected records match expected keys and amounts
    IF EXISTS (
        SELECT req.CashFlowDailyValueId
        FROM (VALUES
            (32, 26, CAST('2026-04-01' AS DATE), CAST(3.4100 AS DECIMAL(18,4))),
            (33, 57, CAST('2026-04-01' AS DATE), CAST(2.0000 AS DECIMAL(18,4))),
            (34, 26, CAST('2026-04-02' AS DATE), CAST(8.3400 AS DECIMAL(18,4))),
            (35, 28, CAST('2026-04-02' AS DATE), CAST(2593.4000 AS DECIMAL(18,4))),
            (36, 31, CAST('2026-04-02' AS DATE), CAST(1952.0000 AS DECIMAL(18,4))),
            (37, 33, CAST('2026-04-02' AS DATE), CAST(615.9500 AS DECIMAL(18,4))),
            (38, 46, CAST('2026-04-02' AS DATE), CAST(4860.9200 AS DECIMAL(18,4))),
            (39, 48, CAST('2026-04-02' AS DATE), CAST(24.2500 AS DECIMAL(18,4))),
            (40, 49, CAST('2026-04-02' AS DATE), CAST(1.3300 AS DECIMAL(18,4))),
            (41, 57, CAST('2026-04-02' AS DATE), CAST(268.9700 AS DECIMAL(18,4))),
            (42, 64, CAST('2026-04-02' AS DATE), CAST(12.3500 AS DECIMAL(18,4))),
            (43, 65, CAST('2026-04-02' AS DATE), CAST(2.7300 AS DECIMAL(18,4))),
            (44, 66, CAST('2026-04-02' AS DATE), CAST(33.3800 AS DECIMAL(18,4))),
            (45, 67, CAST('2026-04-02' AS DATE), CAST(0.1100 AS DECIMAL(18,4)))
        ) AS req(CashFlowDailyValueId, CategoryId, EntryDate, Amount)
        LEFT JOIN dbo.CashFlowDailyValues d
            ON  d.CashFlowDailyValueId = req.CashFlowDailyValueId
            AND d.FinancialYearId      = @TargetFinancialYearId
            AND d.CategoryId           = req.CategoryId
            AND d.EntryDate            = req.EntryDate
            AND d.ValueType            = 'Projected'
            AND d.Amount               = req.Amount
        WHERE d.CashFlowDailyValueId IS NULL
    )
        THROW 51036, 'POST-MIGRATION FAILED: One or more of the 14 retained Projected records do not match exact expected keys/amounts!', 1;

    -- Assertion 9: Exactly 14 Projected records total
    IF @ProjectedTotalCount <> 14
        THROW 51006, 'POST-MIGRATION FAILED: Projected record count is not exactly 14!', 1;

    -- Step 5.9: UNDER LOCK - Record Successful Migration into History Table
    IF OBJECT_ID('dbo.CashFlowMigrationHistory', 'U') IS NULL
    BEGIN
        CREATE TABLE dbo.CashFlowMigrationHistory (
            MigrationId            NVARCHAR(100) NOT NULL PRIMARY KEY,
            SourceWorkbook         NVARCHAR(260) NOT NULL,
            FinancialYearId        INT NOT NULL,
            ExecutionTimestamp     DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
            ExecutionMode          VARCHAR(30) NOT NULL,
            ExpectedActualCount    INT NOT NULL,
            ActualRecordCount      INT NOT NULL,
            ExpectedInflowSum      DECIMAL(18, 4) NOT NULL,
            ActualInflowSum        DECIMAL(18, 4) NOT NULL,
            ExpectedOutflowSum     DECIMAL(18, 4) NOT NULL,
            ActualOutflowSum       DECIMAL(18, 4) NOT NULL,
            BackupTableName        NVARCHAR(128) NOT NULL,
            Status                 NVARCHAR(50) NOT NULL,
            Notes                  NVARCHAR(MAX) NULL
        );
        PRINT '>> Initialized dbo.CashFlowMigrationHistory tracking table.';
    END;

    INSERT INTO dbo.CashFlowMigrationHistory (
        MigrationId, SourceWorkbook, FinancialYearId, ExecutionTimestamp, ExecutionMode,
        ExpectedActualCount, ActualRecordCount,
        ExpectedInflowSum, ActualInflowSum,
        ExpectedOutflowSum, ActualOutflowSum,
        BackupTableName, Status, Notes
    ) VALUES (
        @MigrationId, @SourceWorkbookName, @TargetFinancialYearId, SYSUTCDATETIME(), @ExecutionMode,
        1630, @ActualTotalCount,
        97592.9200, @ActualInflowSum,
        97626.1797, @ActualOutflowSum,
        @BackupTableName, 'COMPLETED',
        'Full-year 365-day migration successfully reconciled from Treasury 26-27.xlsx.'
    );
    PRINT '>> Recorded successful migration in dbo.CashFlowMigrationHistory.';

    COMMIT TRANSACTION;
    PRINT '================================================================================';
    PRINT 'MIGRATION COMMITTED SUCCESSFULLY WITH 100% MATHEMATICAL RECONCILIATION!';
    PRINT '================================================================================';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT 'ERROR OCCURRED DURING MIGRATION! TRANSACTION ROLLED BACK.';
    PRINT 'Error Number : ' + CAST(ERROR_NUMBER() AS VARCHAR(10));
    PRINT 'Error Message: ' + ERROR_MESSAGE();
    THROW;
END CATCH;
GO
