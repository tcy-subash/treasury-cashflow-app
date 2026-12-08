using System.Data;
using DotNetMvcTest.Models;
using Microsoft.Data.SqlClient;

namespace DotNetMvcTest.Services;

/// <summary>
/// Handles employee data operations, password verification, permissions,
/// and SuperAdministrator overrides against Passtable and EmployeeModulePermissions.
/// </summary>
public class EmployeeAuthService : IEmployeeAuthService
{
    private readonly IConfiguration _configuration;
    private readonly ILogger<EmployeeAuthService> _logger;

    public EmployeeAuthService(
        IConfiguration configuration,
        ILogger<EmployeeAuthService> logger)
    {
        _configuration   = configuration;
        _logger          = logger;
    }

    private SqlConnection CreateConnection()
    {
        var connectionString = _configuration.GetConnectionString("CashFlowDb")
            ?? throw new InvalidOperationException("Connection string 'CashFlowDb' is not configured.");
        return new SqlConnection(connectionString);
    }

    public string GetSuperAdminPrNumber()
    {
        return _configuration["SuperAdmin:PrNumber"]?.Trim() ?? "PR1001";
    }

    public bool IsSuperAdministrator(string prno)
    {
        if (string.IsNullOrWhiteSpace(prno)) return false;
        var superAdminPr = GetSuperAdminPrNumber();
        return string.Equals(prno.Trim(), superAdminPr, StringComparison.OrdinalIgnoreCase);
    }

    public async Task<(bool Success, string? ErrorMessage, Employee? Employee)> AuthenticateAsync(string prno, string password)
    {
        if (string.IsNullOrWhiteSpace(prno) || string.IsNullOrWhiteSpace(password))
            return (false, "PR Number and Password are required.", null);

        var employee = await GetByPrNumberAsync(prno.Trim());
        if (employee == null)
        {
            _logger.LogWarning("Authentication failed: PR Number {PrNo} not found.", prno);
            return (false, "Invalid PR Number or password.", null);
        }

        if (!employee.IsActive)
        {
            _logger.LogWarning("Authentication rejected: Account for PR Number {PrNo} is deactivated.", prno);
            return (false, "Your account has been deactivated. Please contact an administrator.", null);
        }

        bool isPasswordValid = string.Equals(employee.password, password, StringComparison.Ordinal);
        if (!isPasswordValid)
        {
            _logger.LogWarning("Authentication failed: Incorrect password for PR Number {PrNo}.", prno);
            return (false, "Invalid PR Number or password.", null);
        }

        // Check if designated as SuperAdministrator in configuration
        if (IsSuperAdministrator(employee.prno))
        {
            employee.Role = "SuperAdministrator";
            employee.ModulePermissions = new List<string>
            {
                "Dashboard",
                "Cash Flow",
                "Other Treasury modules",
                "User Management",
                "Audit History"
            };
        }

        _logger.LogInformation("Authentication succeeded for PR Number {PrNo} (Role: {Role}).", employee.prno, employee.Role);
        return (true, null, employee);
    }

    private static volatile bool _hasNameAndPositionColumns = false;
    private static volatile bool _hasAvatarColumns = false;

    /// <summary>
    /// Invalidates the schema detection cache so that newly added columns are re-probed immediately.
    /// </summary>
    public static void InvalidateSchemaCache()
    {
        _hasNameAndPositionColumns = false;
        _hasAvatarColumns = false;
    }

    private static async Task<bool> CheckAvatarColumnsExistAsync(SqlConnection connection)
    {
        if (_hasAvatarColumns) return true;

        const string checkSql = @"
            SELECT COUNT(1)
            FROM sys.columns
            WHERE object_id = OBJECT_ID('dbo.Passtable')
              AND name IN ('AvatarPath', 'ProfileTheme');";

        await using var cmd = new SqlCommand(checkSql, connection);
        var count = (int?)await cmd.ExecuteScalarAsync() ?? 0;

        if (count >= 2)
            _hasAvatarColumns = true;

        return _hasAvatarColumns;
    }

    // private static async Task<bool> CheckNameAndPositionColumnsExistAsync(SqlConnection connection)
    // {
    //     // Only return true if previously confirmed. If false, re-query sys.columns so
    //     // schema migrations executed after application startup are discovered dynamically.
    //     if (_hasNameAndPositionColumns) return true;

    //     const string checkSql = @"
    //         SELECT COUNT(1) 
    //         FROM sys.columns 
    //         WHERE object_id = OBJECT_ID('dbo.Passtable') 
    //           AND name IN ('Name', 'Positioncode');";
    //     await using var cmd = new SqlCommand(checkSql, connection);
    //     var count = (int?)await cmd.ExecuteScalarAsync() ?? 0;
    //     if (count >= 2)
    //     {
    //         _hasNameAndPositionColumns = true;
    //     }
    //     return _hasNameAndPositionColumns;
    // }

    private static async Task<bool> CheckNameAndPositionColumnsExistAsync(SqlConnection connection)
{
    if (_hasNameAndPositionColumns) return true;

    const string checkSql = @"
        SELECT COUNT(1)
        FROM sys.columns
        WHERE object_id = OBJECT_ID('dbo.Passtable')
          AND name IN ('Name', 'Positioncode', 'Gender');";

    await using var cmd = new SqlCommand(checkSql, connection);
    var count = (int?)await cmd.ExecuteScalarAsync() ?? 0;

    if (count >= 3)
        _hasNameAndPositionColumns = true;

    return _hasNameAndPositionColumns;
}

    public async Task<Employee?> GetByPrNumberAsync(string prno)
    {
        if (string.IsNullOrWhiteSpace(prno)) return null;

        await using var connection = CreateConnection();
        await connection.OpenAsync();

        bool hasColumns = await CheckNameAndPositionColumnsExistAsync(connection);
        bool hasAvatarCols = await CheckAvatarColumnsExistAsync(connection);

        string avatarSelect = hasAvatarCols
            ? "[AvatarPath], [ProfileTheme]"
            : "CAST(NULL AS NVARCHAR(300)) AS [AvatarPath], CAST(NULL AS NVARCHAR(20)) AS [ProfileTheme]";

        string sql = hasColumns
            ? $@"SELECT Sysid, prno, password, date, SAPNO, c03_ORGANISATION_CODE,
                       Role, IsActive, MustChangePassword, CreatedAt, UpdatedAt,
                       [Name], [Positioncode], [Gender], {avatarSelect}
                FROM dbo.Passtable
                WHERE LOWER(prno) = LOWER(@prno);"
            : $@"SELECT Sysid, prno, password, date, SAPNO, c03_ORGANISATION_CODE,
                       Role, IsActive, MustChangePassword, CreatedAt, UpdatedAt,
                       CAST(NULL AS NVARCHAR(200)) AS [Name],
                       CAST(NULL AS NVARCHAR(50)) AS [Positioncode],
                       CAST(NULL AS TINYINT) AS [Gender], {avatarSelect}
                FROM dbo.Passtable
                WHERE LOWER(prno) = LOWER(@prno);";

        await using var cmd = new SqlCommand(sql, connection);
        cmd.Parameters.Add("@prno", SqlDbType.NVarChar, 50).Value = prno.Trim();

        await using var reader = await cmd.ExecuteReaderAsync();
        if (!await reader.ReadAsync()) return null;

       var employee = new Employee
{
    Sysid                 = reader.GetInt32(reader.GetOrdinal("Sysid")),
    prno                  = reader.GetString(reader.GetOrdinal("prno")),
    password              = reader.GetString(reader.GetOrdinal("password")),
    date                  = reader.IsDBNull(reader.GetOrdinal("date")) ? null : reader.GetDateTime(reader.GetOrdinal("date")),
    SAPNO                 = reader.IsDBNull(reader.GetOrdinal("SAPNO")) ? null : reader.GetString(reader.GetOrdinal("SAPNO")),
    c03_ORGANISATION_CODE = reader.IsDBNull(reader.GetOrdinal("c03_ORGANISATION_CODE")) ? null : reader.GetString(reader.GetOrdinal("c03_ORGANISATION_CODE")),
    Role                  = reader.GetString(reader.GetOrdinal("Role")),
    IsActive              = reader.GetBoolean(reader.GetOrdinal("IsActive")),
    MustChangePassword    = reader.GetBoolean(reader.GetOrdinal("MustChangePassword")),
    CreatedAt             = reader.GetDateTime(reader.GetOrdinal("CreatedAt")),
    UpdatedAt             = reader.GetDateTime(reader.GetOrdinal("UpdatedAt")),
    Name                  = reader.IsDBNull(reader.GetOrdinal("Name")) ? null : reader.GetString(reader.GetOrdinal("Name")),
    Positioncode          = reader.IsDBNull(reader.GetOrdinal("Positioncode")) ? null : reader.GetString(reader.GetOrdinal("Positioncode")),
    Gender                = reader.IsDBNull(reader.GetOrdinal("Gender")) ? null : reader.GetByte(reader.GetOrdinal("Gender")),
    AvatarPath            = reader.IsDBNull(reader.GetOrdinal("AvatarPath")) ? null : reader.GetString(reader.GetOrdinal("AvatarPath")),
    ProfileTheme          = reader.IsDBNull(reader.GetOrdinal("ProfileTheme")) ? null : reader.GetString(reader.GetOrdinal("ProfileTheme"))
};
    

        if (IsSuperAdministrator(employee.prno))
        {
            employee.Role = "SuperAdministrator";
        }

        await reader.CloseAsync();

        // Load permissions
        employee.ModulePermissions = await GetEmployeePermissionsInternalAsync(connection, employee.prno, employee.Role);

        return employee;
    }

    public async Task<List<Employee>> GetAllEmployeesAsync()
    {
        var list = new List<Employee>();

        await using var connection = CreateConnection();
        await connection.OpenAsync();

        bool hasColumns = await CheckNameAndPositionColumnsExistAsync(connection);

        string sql = hasColumns
            ? @"SELECT Sysid, prno, password, date, SAPNO, c03_ORGANISATION_CODE,
                       Role, IsActive, MustChangePassword, CreatedAt, UpdatedAt,
                       [Name], [Positioncode]
                FROM dbo.Passtable
                ORDER BY Sysid ASC;"
            : @"SELECT Sysid, prno, password, date, SAPNO, c03_ORGANISATION_CODE,
                       Role, IsActive, MustChangePassword, CreatedAt, UpdatedAt,
                       CAST(NULL AS NVARCHAR(200)) AS [Name],
                       CAST(NULL AS NVARCHAR(50)) AS [Positioncode]
                FROM dbo.Passtable
                ORDER BY Sysid ASC;";

        await using (var cmd = new SqlCommand(sql, connection))
        await using (var reader = await cmd.ExecuteReaderAsync())
        {
            while (await reader.ReadAsync())
            {
                var emp = new Employee
                {
                    Sysid                 = reader.GetInt32(reader.GetOrdinal("Sysid")),
                    prno                  = reader.GetString(reader.GetOrdinal("prno")),
                    password              = reader.GetString(reader.GetOrdinal("password")),
                    date                  = reader.IsDBNull(reader.GetOrdinal("date")) ? null : reader.GetDateTime(reader.GetOrdinal("date")),
                    SAPNO                 = reader.IsDBNull(reader.GetOrdinal("SAPNO")) ? null : reader.GetString(reader.GetOrdinal("SAPNO")),
                    c03_ORGANISATION_CODE = reader.IsDBNull(reader.GetOrdinal("c03_ORGANISATION_CODE")) ? null : reader.GetString(reader.GetOrdinal("c03_ORGANISATION_CODE")),
                    Role                  = reader.GetString(reader.GetOrdinal("Role")),
                    IsActive              = reader.GetBoolean(reader.GetOrdinal("IsActive")),
                    MustChangePassword    = reader.GetBoolean(reader.GetOrdinal("MustChangePassword")),
                    CreatedAt             = reader.GetDateTime(reader.GetOrdinal("CreatedAt")),
                    UpdatedAt             = reader.GetDateTime(reader.GetOrdinal("UpdatedAt")),
                    Name                  = reader.IsDBNull(reader.GetOrdinal("Name")) ? null : reader.GetString(reader.GetOrdinal("Name")),
                    Positioncode          = reader.IsDBNull(reader.GetOrdinal("Positioncode")) ? null : reader.GetString(reader.GetOrdinal("Positioncode"))
                };

                if (IsSuperAdministrator(emp.prno))
                {
                    emp.Role = "SuperAdministrator";
                }

                list.Add(emp);
            }
        }

        // Load permissions for each employee
        foreach (var emp in list)
        {
            emp.ModulePermissions = await GetEmployeePermissionsInternalAsync(connection, emp.prno, emp.Role);
        }

        return list;
    }

    public async Task<List<string>> GetEmployeePermissionsAsync(string prno)
    {
        if (string.IsNullOrWhiteSpace(prno)) return new List<string>();

        if (IsSuperAdministrator(prno))
        {
            return new List<string>
            {
                "Dashboard",
                "Cash Flow",
                "Other Treasury modules",
                "User Management",
                "Audit History"
            };
        }

        await using var connection = CreateConnection();
        await connection.OpenAsync();

        const string roleSql = "SELECT Role FROM dbo.Passtable WHERE LOWER(prno) = LOWER(@prno);";
        string role = "TreasuryExecutive";
        await using (var cmdRole = new SqlCommand(roleSql, connection))
        {
            cmdRole.Parameters.Add("@prno", SqlDbType.NVarChar, 50).Value = prno.Trim();
            var r = await cmdRole.ExecuteScalarAsync();
            if (r != null && r != DBNull.Value) role = (string)r;
        }

        return await GetEmployeePermissionsInternalAsync(connection, prno, role);
    }

    private async Task<List<string>> GetEmployeePermissionsInternalAsync(SqlConnection connection, string prno, string role)
    {
        if (role == "SuperAdministrator" || IsSuperAdministrator(prno))
        {
            return new List<string>
            {
                "Dashboard",
                "Cash Flow",
                "Other Treasury modules",
                "User Management",
                "Audit History"
            };
        }

        const string permSql = @"
            SELECT ModuleName
            FROM dbo.EmployeeModulePermissions
            WHERE LOWER(prno) = LOWER(@prno) AND HasAccess = 1;";

        var perms = new List<string>();
        await using var cmd = new SqlCommand(permSql, connection);
        cmd.Parameters.Add("@prno", SqlDbType.NVarChar, 50).Value = prno.Trim();

        await using var reader = await cmd.ExecuteReaderAsync();
        while (await reader.ReadAsync())
        {
            perms.Add(reader.GetString(0));
        }

        return perms;
    }

    public async Task<bool> HasModulePermissionAsync(string prno, string role, string moduleName)
    {
        if (string.IsNullOrWhiteSpace(prno) || string.IsNullOrWhiteSpace(moduleName))
            return false;

        if (role == "SuperAdministrator" || IsSuperAdministrator(prno))
            return true;

        var perms = await GetEmployeePermissionsAsync(prno);
        return perms.Any(p => string.Equals(p, moduleName, StringComparison.OrdinalIgnoreCase));
    }

    public async Task<bool> UpdateEmployeeAsync(string prno, string role, bool isActive, List<string> allowedModules)
    {
        if (string.IsNullOrWhiteSpace(prno)) return false;

        await using var connection = CreateConnection();
        await connection.OpenAsync();
        await using var tx = connection.BeginTransaction();

        try
        {
            const string updateSql = @"
                UPDATE dbo.Passtable
                SET Role = @Role,
                    IsActive = @IsActive,
                    UpdatedAt = GETUTCDATE()
                WHERE LOWER(prno) = LOWER(@prno);";

            await using (var cmd = new SqlCommand(updateSql, connection, tx))
            {
                cmd.Parameters.Add("@Role", SqlDbType.NVarChar, 50).Value = role;
                cmd.Parameters.Add("@IsActive", SqlDbType.Bit).Value = isActive;
                cmd.Parameters.Add("@prno", SqlDbType.NVarChar, 50).Value = prno.Trim();
                await cmd.ExecuteNonQueryAsync();
            }

            // Replace permissions
            const string deletePermsSql = "DELETE FROM dbo.EmployeeModulePermissions WHERE LOWER(prno) = LOWER(@prno);";
            await using (var cmdDelete = new SqlCommand(deletePermsSql, connection, tx))
            {
                cmdDelete.Parameters.Add("@prno", SqlDbType.NVarChar, 50).Value = prno.Trim();
                await cmdDelete.ExecuteNonQueryAsync();
            }

            if (allowedModules != null && allowedModules.Count > 0)
            {
                const string insertPermSql = @"
                    INSERT INTO dbo.EmployeeModulePermissions (prno, ModuleName, HasAccess, CreatedAt)
                    VALUES (@prno, @ModuleName, 1, GETUTCDATE());";

                foreach (var mod in allowedModules.Distinct(StringComparer.OrdinalIgnoreCase))
                {
                    await using var cmdInsert = new SqlCommand(insertPermSql, connection, tx);
                    cmdInsert.Parameters.Add("@prno", SqlDbType.NVarChar, 50).Value = prno.Trim();
                    cmdInsert.Parameters.Add("@ModuleName", SqlDbType.NVarChar, 100).Value = mod.Trim();
                    await cmdInsert.ExecuteNonQueryAsync();
                }
            }

            await tx.CommitAsync();
            _logger.LogInformation("Updated employee {PrNo}: Role={Role}, IsActive={Active}, Modules={Count}",
                prno, role, isActive, allowedModules?.Count ?? 0);
            return true;
        }
        catch (Exception ex)
        {
            await tx.RollbackAsync();
            _logger.LogError(ex, "Failed to update employee {PrNo}.", prno);
            return false;
        }
    }

    public async Task<bool> UpdateAvatarPreferenceAsync(string prno, string avatarPath, string profileTheme)
    {
        if (string.IsNullOrWhiteSpace(prno))
            return false;

        try
        {
            await using var connection = CreateConnection();
            await connection.OpenAsync();

            if (!await CheckAvatarColumnsExistAsync(connection))
            {
                _logger.LogWarning("Cannot update avatar preference: AvatarPath/ProfileTheme columns do not exist in dbo.Passtable.");
                return false;
            }

            const string sql = @"
                UPDATE dbo.Passtable
                SET AvatarPath   = @AvatarPath,
                    ProfileTheme = @ProfileTheme,
                    UpdatedAt    = GETUTCDATE()
                WHERE LOWER(prno) = LOWER(@prno);";

            await using var cmd = new SqlCommand(sql, connection);
            cmd.Parameters.Add("@AvatarPath", SqlDbType.NVarChar, 300).Value = avatarPath.Trim();
            cmd.Parameters.Add("@ProfileTheme", SqlDbType.NVarChar, 20).Value = profileTheme.Trim();
            cmd.Parameters.Add("@prno", SqlDbType.NVarChar, 50).Value = prno.Trim();

            var affected = await cmd.ExecuteNonQueryAsync();
            _logger.LogInformation("Updated avatar preference for {PrNo}: AvatarPath={AvatarPath}, ProfileTheme={ProfileTheme}",
                prno, avatarPath, profileTheme);
            return affected > 0;
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to update avatar preference for {PrNo}.", prno);
            return false;
        }
    }
}

