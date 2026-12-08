-- ============================================================================
-- CPCL TREASURY MANAGEMENT — PASSTABLE PASSWORD COLUMN TYPE UPDATE
-- Modifies dbo.Passtable.password from NVARCHAR(255) to NVARCHAR(MAX)
-- Target Database: CPCL_CashFlow_Local
-- NOTE: DO NOT EXECUTE AUTOMATICALLY - PENDING DBA APPROVAL
-- ============================================================================

USE [CPCL_CashFlow_Local];

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRANSACTION;

BEGIN TRY
    -- 1. Acquire exclusive table lock on dbo.Passtable
    DECLARE @lockProbe INT;
    SELECT TOP 1 @lockProbe = 1 FROM dbo.Passtable WITH (TABLOCKX, HOLDLOCK);
    PRINT 'Exclusive table lock acquired on dbo.Passtable.';

    -- 2. Check existing column definition
    DECLARE @dataType NVARCHAR(50), @maxLen INT;
    SELECT 
        @dataType = DATA_TYPE,
        @maxLen   = CHARACTER_MAXIMUM_LENGTH
    FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_SCHEMA = 'dbo' AND TABLE_NAME = 'Passtable' AND COLUMN_NAME = 'password';

    IF @dataType IS NULL
    BEGIN
        THROW 52001, 'Column [password] not found in dbo.Passtable.', 1;
    END;

    PRINT 'Current [password] column: ' + @dataType + '(' + CASE WHEN @maxLen = -1 THEN 'MAX' ELSE CAST(@maxLen AS VARCHAR(10)) END + ').';

    -- 3. Alter column to NVARCHAR(MAX) NOT NULL if not already MAX
    IF @dataType <> 'nvarchar' OR @maxLen <> -1
    BEGIN
        ALTER TABLE dbo.Passtable ALTER COLUMN [password] NVARCHAR(MAX) NOT NULL;
        PRINT 'Successfully altered dbo.Passtable.password to NVARCHAR(MAX) NOT NULL.';
    END
    ELSE
    BEGIN
        PRINT 'Column dbo.Passtable.password is already NVARCHAR(MAX).';
    END;

    COMMIT TRANSACTION;
    PRINT 'Passtable password column update completed successfully.';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
    BEGIN
        ROLLBACK TRANSACTION;
        PRINT 'Transaction rolled back due to error.';
    END;
    PRINT 'ERROR ' + CAST(ERROR_NUMBER() AS VARCHAR(10)) + ': ' + ERROR_MESSAGE();
    THROW;
END CATCH;

