using System.Data;
using Microsoft.Data.SqlClient;

namespace DotNetMvcTest.Services;

/// <summary>
/// Development-only idempotent seeder that provisions 20 dummy employee records
/// in Passtable with plain text passwords and default module permissions.
/// Does not use real employee information or credentials.
/// Initial test password for all seed employees: Cpcl@2026!
/// </summary>
public static class EmployeeSeeder
{
    public const string DefaultSeedPassword = "Cpcl@2026!";

    public static async Task SeedAsync(IServiceProvider services)
    {
        var config = services.GetRequiredService<IConfiguration>();
        var logger = services.GetRequiredService<ILoggerFactory>().CreateLogger("EmployeeSeeder");

        var connectionString = config.GetConnectionString("CashFlowDb");
        if (string.IsNullOrWhiteSpace(connectionString))
        {
            logger.LogWarning("Cannot seed employees: CashFlowDb connection string is not configured.");
            return;
        }

        var superAdminPr = config["SuperAdmin:PrNumber"]?.Trim() ?? "PR1001";

        // Define 20 fictional employees
        var seedEmployees = new[]
        {
            // SuperAdmin & Admins
            new { Pr = "PR1001", Sap = "SAP90001", Org = "CPCL-HQ",        Role = "SuperAdministrator", Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules", "User Management", "Audit History" } },
            new { Pr = "PR1002", Sap = "SAP90002", Org = "TREASURY",       Role = "Administrator",      Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules", "User Management", "Audit History" } },
            new { Pr = "PR1003", Sap = "SAP90003", Org = "IT-SYSTEMS",     Role = "Administrator",      Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules", "User Management", "Audit History" } },

            // Treasury Managers
            new { Pr = "PR1004", Sap = "SAP90004", Org = "TREASURY",       Role = "TreasuryManager",    Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules", "Audit History" } },
            new { Pr = "PR1005", Sap = "SAP90005", Org = "FINANCE",        Role = "TreasuryManager",    Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules", "Audit History" } },
            new { Pr = "PR1006", Sap = "SAP90006", Org = "OPERATIONS",     Role = "TreasuryManager",    Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules", "Audit History" } },

            // Treasury Executives
            new { Pr = "PR1007", Sap = "SAP90007", Org = "TREASURY",       Role = "TreasuryExecutive",  Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules" } },
            new { Pr = "PR1008", Sap = "SAP90008", Org = "TREASURY",       Role = "TreasuryExecutive",  Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules" } },
            new { Pr = "PR1009", Sap = "SAP90009", Org = "FINANCE",        Role = "TreasuryExecutive",  Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules" } },
            new { Pr = "PR1010", Sap = "SAP90010", Org = "FINANCE",        Role = "TreasuryExecutive",  Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules" } },
            new { Pr = "PR1011", Sap = "SAP90011", Org = "ACCOUNTING",     Role = "TreasuryExecutive",  Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules" } },
            new { Pr = "PR1012", Sap = "SAP90012", Org = "COMMERCIAL",     Role = "TreasuryExecutive",  Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules" } },
            new { Pr = "PR1013", Sap = "SAP90013", Org = "MARKETING",      Role = "TreasuryExecutive",  Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules" } },
            new { Pr = "PR1014", Sap = "SAP90014", Org = "REFINERY-MANALI",Role = "TreasuryExecutive",  Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules" } },

            // Auditors
            new { Pr = "PR1015", Sap = "SAP90015", Org = "INTERNAL-AUDIT", Role = "Auditor",            Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules", "Audit History" } },
            new { Pr = "PR1016", Sap = "SAP90016", Org = "INTERNAL-AUDIT", Role = "Auditor",            Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules", "Audit History" } },
            new { Pr = "PR1017", Sap = "SAP90017", Org = "STATUTORY-AUDIT",Role = "Auditor",            Active = true,  MustChange = false, Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules", "Audit History" } },

            // Test case accounts:
            // PR1018: Forced password change upon first login
            new { Pr = "PR1018", Sap = "SAP90018", Org = "TREASURY",       Role = "TreasuryExecutive",  Active = true,  MustChange = true,  Modules = new[] { "Dashboard", "Cash Flow", "Other Treasury modules" } },
            // PR1019: Deactivated account (rejected during login)
            new { Pr = "PR1019", Sap = "SAP90019", Org = "FINANCE",        Role = "TreasuryExecutive",  Active = false, MustChange = false, Modules = new[] { "Dashboard", "Cash Flow" } },
            // PR1020: Restricted permissions (Dashboard only)
            new { Pr = "PR1020", Sap = "SAP90020", Org = "OPERATIONS",     Role = "TreasuryExecutive",  Active = true,  MustChange = false, Modules = new[] { "Dashboard" } }
        };

        try
        {
            await using var connection = new SqlConnection(connectionString);
            await connection.OpenAsync();

            int createdCount = 0;

            foreach (var item in seedEmployees)
            {
                // Ensure SuperAdmin config match
                var role = string.Equals(item.Pr, superAdminPr, StringComparison.OrdinalIgnoreCase)
                    ? "SuperAdministrator"
                    : item.Role;

                // Check if employee already exists
                const string checkSql = "SELECT COUNT(1) FROM dbo.Passtable WHERE LOWER(prno) = LOWER(@prno);";
                await using var checkCmd = new SqlCommand(checkSql, connection);
                checkCmd.Parameters.Add("@prno", SqlDbType.NVarChar, 50).Value = item.Pr;
                var exists = ((int?)await checkCmd.ExecuteScalarAsync() ?? 0) > 0;

                if (!exists)
                {
                    var plainPassword = DefaultSeedPassword;
                    var sampleDate = new DateTime(2026, 1, 15);

                    const string insertSql = @"
                        INSERT INTO dbo.Passtable
                            (prno, password, date, SAPNO, c03_ORGANISATION_CODE, Role, IsActive, MustChangePassword, CreatedAt, UpdatedAt)
                        VALUES
                            (@prno, @password, @date, @SAPNO, @c03_ORGANISATION_CODE, @Role, @IsActive, @MustChangePassword, GETUTCDATE(), GETUTCDATE());";

                    await using var insertCmd = new SqlCommand(insertSql, connection);
                    insertCmd.Parameters.Add("@prno", SqlDbType.NVarChar, 50).Value = item.Pr;
                    insertCmd.Parameters.Add("@password", SqlDbType.NVarChar, 255).Value = plainPassword;
                    insertCmd.Parameters.Add("@date", SqlDbType.Date).Value = sampleDate;
                    insertCmd.Parameters.Add("@SAPNO", SqlDbType.NVarChar, 50).Value = item.Sap;
                    insertCmd.Parameters.Add("@c03_ORGANISATION_CODE", SqlDbType.NVarChar, 50).Value = item.Org;
                    insertCmd.Parameters.Add("@Role", SqlDbType.NVarChar, 50).Value = role;
                    insertCmd.Parameters.Add("@IsActive", SqlDbType.Bit).Value = item.Active;
                    insertCmd.Parameters.Add("@MustChangePassword", SqlDbType.Bit).Value = item.MustChange;

                    await insertCmd.ExecuteNonQueryAsync();

                    // Insert module permissions
                    const string insertPermSql = @"
                        INSERT INTO dbo.EmployeeModulePermissions (prno, ModuleName, HasAccess, CreatedAt)
                        VALUES (@prno, @ModuleName, 1, GETUTCDATE());";

                    foreach (var mod in item.Modules)
                    {
                        await using var permCmd = new SqlCommand(insertPermSql, connection);
                        permCmd.Parameters.Add("@prno", SqlDbType.NVarChar, 50).Value = item.Pr;
                        permCmd.Parameters.Add("@ModuleName", SqlDbType.NVarChar, 100).Value = mod;
                        await permCmd.ExecuteNonQueryAsync();
                    }

                    createdCount++;
                }
            }

            if (createdCount > 0)
            {
                logger.LogInformation("EmployeeSeeder seeded {Count} fictional employee records successfully.", createdCount);
            }
            else
            {
                logger.LogInformation("Employee records already seeded in Passtable.");
            }
        }
        catch (Exception ex)
        {
            logger.LogError(ex, "Error occurred while seeding Passtable employees.");
        }
    }
}

