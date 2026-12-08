using DotNetMvcTest.Models;

namespace DotNetMvcTest.Services;

public interface IEmployeeAuthService
{
    Task<(bool Success, string? ErrorMessage, Employee? Employee)> AuthenticateAsync(string prno, string password);
    Task<Employee?> GetByPrNumberAsync(string prno);
    Task<List<Employee>> GetAllEmployeesAsync();
    Task<bool> UpdateEmployeeAsync(string prno, string role, bool isActive, List<string> allowedModules);
    Task<bool> UpdateAvatarPreferenceAsync(string prno, string avatarPath, string profileTheme);
    Task<List<string>> GetEmployeePermissionsAsync(string prno);
    Task<bool> HasModulePermissionAsync(string prno, string role, string moduleName);
    bool IsSuperAdministrator(string prno);
    string GetSuperAdminPrNumber();
}

