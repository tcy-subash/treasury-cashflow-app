namespace DotNetMvcTest.Models;

/// <summary>
/// Represents an employee record mapped to the SQL Server Passtable.
/// Used for PR Number + Password authentication and user management.
/// </summary>
public class Employee
{
    public int Sysid { get; set; }

    /// <summary>
    /// Unique employee PR Number (e.g., PR1001, 4352, F122).
    /// </summary>
    public string prno { get; set; } = string.Empty;

    /// <summary>
    /// Plain-text password maintained in SQL Server Passtable by the database team.
    /// </summary>
    public string password { get; set; } = string.Empty;

    /// <summary>
    /// Employee record date. Nullable to accommodate employees without join/record date (e.g., Row 37, PR 4907).
    /// </summary>
    public DateTime? date { get; set; }

    /// <summary>
    /// Employee SAP Number (e.g., SAP90001, 804352).
    /// </summary>
    public string? SAPNO { get; set; }

    /// <summary>
    /// Organisation code (e.g., TREASURY, FINANCE, CPCL-HQ).
    /// </summary>
    public string? c03_ORGANISATION_CODE { get; set; }

    /// <summary>
    /// Assigned role: SuperAdministrator, Administrator, TreasuryManager, TreasuryExecutive, Auditor.
    /// </summary>
    public string Role { get; set; } = "TreasuryExecutive";

    /// <summary>
    /// Account active status. Deactivated accounts cannot sign in.
    /// </summary>
    public bool IsActive { get; set; } = true;

    /// <summary>
    /// When true, user must change password upon next login before accessing any modules.
    /// </summary>
    public bool MustChangePassword { get; set; } = false;

    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;

    /// <summary>
    /// Employee full name from Passtable (e.g., PRADEEP PAGARIYA, MOHAN K G).
    /// </summary>
    public string? Name { get; set; }

    /// <summary>
    /// Employee position / designation code (e.g., SM, SAA, AM, MGR, CGM, DGM, OFF, GM, DF, CM).
    /// </summary>
    public string? Positioncode { get; set; }
    /// <summary>
    /// Employee gender: 1 = Male, 2 = Female, NULL = Not assigned.
    /// </summary>
    public byte? Gender { get; set; }

    /// <summary>
    /// Selected local avatar illustration path (e.g., /avatars/01_male_casual_01.jpg).
    /// </summary>
    public string? AvatarPath { get; set; }

    /// <summary>
    /// Explicit employee profile colour theme preference ("Male" or "Female").
    /// </summary>
    public string? ProfileTheme { get; set; }

    /// <summary>
    /// Assigned module permissions (Dashboard, Cash Flow, Other Treasury modules, User Management, Audit History).
    /// </summary>
    public List<string> ModulePermissions { get; set; } = new();
}
