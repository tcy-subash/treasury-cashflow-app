using System.ComponentModel.DataAnnotations;

namespace DotNetMvcTest.Models;

/// <summary>
/// Display view model for employee listing in User Management.
/// </summary>
public class EmployeeListItemViewModel
{
    public int Sysid { get; set; }
    public string PrNumber { get; set; } = string.Empty;
    public string? Name { get; set; }
    public string? PositionCode { get; set; }
    public string? SapNumber { get; set; }
    public string? OrganisationCode { get; set; }
    public string Role { get; set; } = string.Empty;
    public bool IsActive { get; set; }
    public DateTime? Date { get; set; }
    public List<string> ModulePermissions { get; set; } = new();
    public bool IsSuperAdmin { get; set; }
}

/// <summary>
/// View model for editing an employee's role, status, and module permissions.
/// </summary>
public class EditEmployeeViewModel
{
    [Required]
    public string PrNumber { get; set; } = string.Empty;

    public string? SapNumber { get; set; }
    public string? OrganisationCode { get; set; }

    [Required(ErrorMessage = "Role is required.")]
    public string Role { get; set; } = "TreasuryExecutive";

    public bool IsActive { get; set; } = true;

    /// <summary>
    /// Selected module names for which user has permission.
    /// </summary>
    public List<string> SelectedModules { get; set; } = new();

    /// <summary>
    /// All available modules in the system.
    /// </summary>
    public List<string> AvailableModules { get; set; } = new()
    {
        "Dashboard",
        "Cash Flow",
        "Other Treasury modules",
        "User Management",
        "Audit History"
    };

    /// <summary>
    /// All available roles in the system.
    /// </summary>
    public List<string> AvailableRoles { get; set; } = new()
    {
        "SuperAdministrator",
        "Administrator",
        "TreasuryManager",
        "TreasuryExecutive",
        "Auditor"
    };

    public bool IsSuperAdmin { get; set; }
}

