namespace DotNetMvcTest.Models;

/// <summary>
/// Represents a module-level permission mapping for an employee PR Number.
/// Supported modules:
/// - Dashboard
/// - Cash Flow
/// - Other Treasury modules (Borrowings, Investments, Reconciliation)
/// - User Management
/// - Audit History
/// </summary>
public class EmployeeModulePermission
{
    public int Id { get; set; }
    public string prno { get; set; } = string.Empty;
    public string ModuleName { get; set; } = string.Empty;
    public bool HasAccess { get; set; } = true;
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}

