-- ============================================================================
-- CPCL TREASURY MANAGEMENT — PASSTABLE & MODULE PERMISSIONS MIGRATION
-- Adds company-style PR Number authentication and module permissions
-- ============================================================================

USE [CPCL_CashFlow_Local];
GO

-- 1. Create Passtable if it does not exist
IF NOT EXISTS (SELECT * FROM sys.tables WHERE name = 'Passtable')
BEGIN
    CREATE TABLE dbo.Passtable (
        Sysid INT IDENTITY(1,1) NOT NULL,
        prno NVARCHAR(50) NOT NULL,
        password NVARCHAR(255) NOT NULL,
        date DATE NOT NULL,
        SAPNO NVARCHAR(50) NULL,
        c03_ORGANISATION_CODE NVARCHAR(50) NULL,
        Role NVARCHAR(50) NOT NULL CONSTRAINT DF_Passtable_Role DEFAULT 'TreasuryExecutive',
        IsActive BIT NOT NULL CONSTRAINT DF_Passtable_IsActive DEFAULT 1,
        MustChangePassword BIT NOT NULL CONSTRAINT DF_Passtable_MustChangePassword DEFAULT 0,
        CreatedAt DATETIME2 NOT NULL CONSTRAINT DF_Passtable_CreatedAt DEFAULT GETUTCDATE(),
        UpdatedAt DATETIME2 NOT NULL CONSTRAINT DF_Passtable_UpdatedAt DEFAULT GETUTCDATE(),
        CONSTRAINT PK_Passtable PRIMARY KEY CLUSTERED (Sysid ASC),
        CONSTRAINT UQ_Passtable_prno UNIQUE NONCLUSTERED (prno ASC)
    );
    PRINT 'Table Passtable created successfully.';
END
ELSE
BEGIN
    PRINT 'Table Passtable already exists.';
END
GO

-- 2. Create EmployeeModulePermissions if it does not exist
IF NOT EXISTS (SELECT * FROM sys.tables WHERE name = 'EmployeeModulePermissions')
BEGIN
    CREATE TABLE dbo.EmployeeModulePermissions (
        Id INT IDENTITY(1,1) NOT NULL,
        prno NVARCHAR(50) NOT NULL,
        ModuleName NVARCHAR(100) NOT NULL,
        HasAccess BIT NOT NULL CONSTRAINT DF_EmployeeModulePermissions_HasAccess DEFAULT 1,
        CreatedAt DATETIME2 NOT NULL CONSTRAINT DF_EmployeeModulePermissions_CreatedAt DEFAULT GETUTCDATE(),
        CONSTRAINT PK_EmployeeModulePermissions PRIMARY KEY CLUSTERED (Id ASC),
        CONSTRAINT UQ_EmployeeModulePermissions_prno_Module UNIQUE NONCLUSTERED (prno ASC, ModuleName ASC),
        CONSTRAINT FK_EmployeeModulePermissions_Passtable FOREIGN KEY (prno) 
            REFERENCES dbo.Passtable (prno) ON DELETE CASCADE
    );
    PRINT 'Table EmployeeModulePermissions created successfully.';
END
ELSE
BEGIN
    PRINT 'Table EmployeeModulePermissions already exists.';
END
GO

