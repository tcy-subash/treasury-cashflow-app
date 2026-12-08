-- ============================================================================
-- CPCL TREASURY MANAGEMENT — PASSTABLE SCHEMA MIGRATION
-- Adds [Name] NVARCHAR(200) NULL and [Positioncode] NVARCHAR(50) NULL
-- Alters [date] to NULLABLE preserving exact underlying date/datetime type
-- Fully atomic: Single TRY/CATCH transaction with zero intermediate GO statements
-- ============================================================================

USE [CPCL_CashFlow_Local];

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRANSACTION;

BEGIN TRY
    -- 1. Acquire exclusive table lock on dbo.Passtable to block concurrent access
    DECLARE @lockProbe INT;
    SELECT TOP 1 @lockProbe = 1 FROM dbo.Passtable WITH (TABLOCKX, HOLDLOCK);
    PRINT 'Exclusive table lock acquired on dbo.Passtable.';

    -- 2. Validate and add [Name] column
    IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID('dbo.Passtable') AND name = 'Name')
    BEGIN
        DECLARE @nameDataType NVARCHAR(50), @nameMaxLen INT;
        SELECT 
            @nameDataType = DATA_TYPE,
            @nameMaxLen   = CHARACTER_MAXIMUM_LENGTH
        FROM INFORMATION_SCHEMA.COLUMNS
        WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = 'Passtable' AND COLUMN_NAME = 'Name';

        IF @nameDataType NOT IN ('nvarchar', 'varchar', 'nchar', 'char') OR (@nameMaxLen <> -1 AND @nameMaxLen < 200)
        BEGIN
            THROW 52003, 'Existing [Name] column definition is incompatible. Expected character type with length >= 200.', 1;
        END;
        PRINT 'Validated existing [Name] column: ' + @nameDataType + '(' + CASE WHEN @nameMaxLen = -1 THEN 'MAX' ELSE CAST(@nameMaxLen AS VARCHAR(10)) END + ').';
    END
    ELSE
    BEGIN
        ALTER TABLE dbo.Passtable ADD [Name] NVARCHAR(200) NULL;
        PRINT 'Added column [Name] NVARCHAR(200) NULL to dbo.Passtable.';
    END;

    -- 3. Validate and add [Positioncode] column
    IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID('dbo.Passtable') AND name = 'Positioncode')
    BEGIN
        DECLARE @posDataType NVARCHAR(50), @posMaxLen INT;
        SELECT 
            @posDataType = DATA_TYPE,
            @posMaxLen   = CHARACTER_MAXIMUM_LENGTH
        FROM INFORMATION_SCHEMA.COLUMNS
        WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = 'Passtable' AND COLUMN_NAME = 'Positioncode';

        IF @posDataType NOT IN ('nvarchar', 'varchar', 'nchar', 'char') OR (@posMaxLen <> -1 AND @posMaxLen < 50)
        BEGIN
            THROW 52004, 'Existing [Positioncode] column definition is incompatible. Expected character type with length >= 50.', 1;
        END;
        PRINT 'Validated existing [Positioncode] column: ' + @posDataType + '(' + CASE WHEN @posMaxLen = -1 THEN 'MAX' ELSE CAST(@posMaxLen AS VARCHAR(10)) END + ').';
    END
    ELSE
    BEGIN
        ALTER TABLE dbo.Passtable ADD [Positioncode] NVARCHAR(50) NULL;
        PRINT 'Added column [Positioncode] NVARCHAR(50) NULL to dbo.Passtable.';
    END;

    -- 4. Validate and alter [date] column to NULLABLE while preserving exact SQL type
    DECLARE @dateDataType NVARCHAR(50), @isDateNullable BIT;
    SELECT 
        @dateDataType   = DATA_TYPE,
        @isDateNullable = CASE WHEN IS_NULLABLE = 'YES' THEN 1 ELSE 0 END
    FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = 'Passtable' AND COLUMN_NAME = 'date';

    IF @dateDataType IS NULL
    BEGIN
        THROW 52001, 'Column [date] not found in dbo.Passtable.', 1;
    END;

    IF @dateDataType NOT IN ('date', 'datetime', 'datetime2')
    BEGIN
        THROW 52002, 'Column [date] has unexpected type. Expected DATE, DATETIME, or DATETIME2.', 1;
    END;

    IF @isDateNullable = 0
    BEGIN
        IF @dateDataType = 'date'
        BEGIN
            ALTER TABLE dbo.Passtable ALTER COLUMN [date] DATE NULL;
            PRINT 'Altered column [date] to DATE NULL.';
        END
        ELSE IF @dateDataType = 'datetime'
        BEGIN
            ALTER TABLE dbo.Passtable ALTER COLUMN [date] DATETIME NULL;
            PRINT 'Altered column [date] to DATETIME NULL (preserved DATETIME precision).';
        END
        ELSE IF @dateDataType = 'datetime2'
        BEGIN
            ALTER TABLE dbo.Passtable ALTER COLUMN [date] DATETIME2 NULL;
            PRINT 'Altered column [date] to DATETIME2 NULL (preserved DATETIME2 precision).';
        END;
    END
    ELSE
    BEGIN
        PRINT 'Column [date] (' + @dateDataType + ') is already NULLABLE.';
    END;

    COMMIT TRANSACTION;
    PRINT 'Schema migration completed and committed atomically.';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
    BEGIN
        ROLLBACK TRANSACTION;
        PRINT 'Schema migration transaction rolled back due to error.';
    END;
    PRINT 'ERROR ' + CAST(ERROR_NUMBER() AS VARCHAR(10)) + ': ' + ERROR_MESSAGE();
    THROW;
END CATCH;
