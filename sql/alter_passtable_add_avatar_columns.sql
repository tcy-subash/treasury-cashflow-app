-- ============================================================================
-- CPCL TREASURY MANAGEMENT — PASSTABLE AVATAR & THEME COLUMNS MIGRATION
-- Adds [AvatarPath] NVARCHAR(300) NULL and [ProfileTheme] NVARCHAR(20) NULL
-- Target Database: CPCL_CashFlow_Local
-- ============================================================================

USE [CPCL_CashFlow_Local];

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRANSACTION;

BEGIN TRY
    DECLARE @lockProbe INT;
    SELECT TOP 1 @lockProbe = 1 FROM dbo.Passtable WITH (TABLOCKX, HOLDLOCK);

    IF NOT EXISTS (
        SELECT 1 FROM sys.columns
        WHERE object_id = OBJECT_ID('dbo.Passtable') AND name = 'AvatarPath'
    )
    BEGIN
        ALTER TABLE dbo.Passtable ADD [AvatarPath] NVARCHAR(300) NULL;
        PRINT 'Added column [AvatarPath] NVARCHAR(300) NULL to dbo.Passtable.';
    END
    ELSE
    BEGIN
        PRINT 'Column [AvatarPath] already exists on dbo.Passtable.';
    END;

    IF NOT EXISTS (
        SELECT 1 FROM sys.columns
        WHERE object_id = OBJECT_ID('dbo.Passtable') AND name = 'ProfileTheme'
    )
    BEGIN
        ALTER TABLE dbo.Passtable ADD [ProfileTheme] NVARCHAR(20) NULL;
        PRINT 'Added column [ProfileTheme] NVARCHAR(20) NULL to dbo.Passtable.';
    END
    ELSE
    BEGIN
        PRINT 'Column [ProfileTheme] already exists on dbo.Passtable.';
    END;

    COMMIT TRANSACTION;
    PRINT 'Passtable avatar and theme schema migration completed successfully.';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
    BEGIN
        ROLLBACK TRANSACTION;
    END;
    PRINT 'ERROR ' + CAST(ERROR_NUMBER() AS VARCHAR(10)) + ': ' + ERROR_MESSAGE();
    THROW;
END CATCH;

