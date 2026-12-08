using DotNetMvcTest.Filters;
using DotNetMvcTest.Models;
using DotNetMvcTest.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace DotNetMvcTest.Controllers;

/// <summary>
/// User and permissions management for company employees in Passtable.
/// Authorized for SuperAdministrator and Administrator.
/// </summary>
[Authorize(Roles = "SuperAdministrator,Administrator")]
[RequireModule("User Management")]
public class UserManagementController : Controller
{
    private readonly IEmployeeAuthService _authService;
    private readonly ILogger<UserManagementController> _logger;

    public UserManagementController(
        IEmployeeAuthService authService,
        ILogger<UserManagementController> logger)
    {
        _authService = authService;
        _logger      = logger;
    }

    // ── EMPLOYEE LIST ────────────────────────────────────────────────
    [HttpGet]
    public async Task<IActionResult> Index(string? search = null)
    {
        var employees = await _authService.GetAllEmployeesAsync();

        if (!string.IsNullOrWhiteSpace(search))
        {
            var term = search.Trim();
            employees = employees.Where(e =>
                e.prno.Contains(term, StringComparison.OrdinalIgnoreCase) ||
                (e.SAPNO != null && e.SAPNO.Contains(term, StringComparison.OrdinalIgnoreCase)) ||
                (e.c03_ORGANISATION_CODE != null && e.c03_ORGANISATION_CODE.Contains(term, StringComparison.OrdinalIgnoreCase)) ||
                e.Role.Contains(term, StringComparison.OrdinalIgnoreCase)
            ).ToList();
        }

        var viewModels = employees.Select(e => new EmployeeListItemViewModel
        {
            Sysid              = e.Sysid,
            PrNumber           = e.prno,
            Name               = e.Name,
            PositionCode       = e.Positioncode,
            SapNumber          = e.SAPNO,
            OrganisationCode   = e.c03_ORGANISATION_CODE,
            Role               = e.Role,
            IsActive           = e.IsActive,
            Date               = e.date,
            ModulePermissions  = e.ModulePermissions,
            IsSuperAdmin       = _authService.IsSuperAdministrator(e.prno)
        }).ToList();

        ViewBag.SearchTerm = search;
        ViewBag.SuperAdminPr = _authService.GetSuperAdminPrNumber();
        return View(viewModels);
    }

    // ── GET EMPLOYEE DETAILS (AJAX) ───────────────────────────────────
    [HttpGet]
    public async Task<IActionResult> GetEmployee(string prno)
    {
        if (string.IsNullOrWhiteSpace(prno))
            return BadRequest(new { success = false, message = "PR Number is required." });

        var emp = await _authService.GetByPrNumberAsync(prno.Trim());
        if (emp == null)
            return NotFound(new { success = false, message = "Employee not found." });

        return Json(new
        {
            success = true,
            prNumber = emp.prno,
            sapNumber = emp.SAPNO,
            organisationCode = emp.c03_ORGANISATION_CODE,
            role = emp.Role,
            isActive = emp.IsActive,
            modules = emp.ModulePermissions,
            isSuperAdmin = _authService.IsSuperAdministrator(emp.prno)
        });
    }

    // ── EDIT EMPLOYEE & PERMISSIONS ───────────────────────────────────
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> UpdateEmployee([FromForm] EditEmployeeViewModel model)
    {
        if (string.IsNullOrWhiteSpace(model.PrNumber))
        {
            TempData["ErrorMessage"] = "PR Number is missing.";
            return RedirectToAction(nameof(Index));
        }

        var isTargetSuperAdmin = _authService.IsSuperAdministrator(model.PrNumber);
        var currentCallerPr = User.Identity?.Name ?? string.Empty;
        var isCallerSuperAdmin = _authService.IsSuperAdministrator(currentCallerPr) ||
                                 User.IsInRole("SuperAdministrator");

        // Protect SuperAdmin account from being demoted or deactivated by non-superadmins
        if (isTargetSuperAdmin && !isCallerSuperAdmin)
        {
            TempData["ErrorMessage"] = "Only a SuperAdministrator can modify the SuperAdministrator account.";
            return RedirectToAction(nameof(Index));
        }

        var finalRole = isTargetSuperAdmin ? "SuperAdministrator" : model.Role;
        var finalIsActive = isTargetSuperAdmin ? true : model.IsActive;

        var success = await _authService.UpdateEmployeeAsync(
            model.PrNumber,
            finalRole,
            finalIsActive,
            model.SelectedModules
        );

        if (success)
        {
            TempData["SuccessMessage"] = $"Employee {model.PrNumber} updated successfully.";
        }
        else
        {
            TempData["ErrorMessage"] = $"Failed to update employee {model.PrNumber}.";
        }

        return RedirectToAction(nameof(Index));
    }

    // ── TOGGLE ACTIVE STATUS ─────────────────────────────────────────
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> ToggleActive(string prno)
    {
        if (string.IsNullOrWhiteSpace(prno))
            return RedirectToAction(nameof(Index));

        if (_authService.IsSuperAdministrator(prno))
        {
            TempData["ErrorMessage"] = "The SuperAdministrator account cannot be deactivated.";
            return RedirectToAction(nameof(Index));
        }

        var emp = await _authService.GetByPrNumberAsync(prno.Trim());
        if (emp == null)
        {
            TempData["ErrorMessage"] = "Employee not found.";
            return RedirectToAction(nameof(Index));
        }

        var newStatus = !emp.IsActive;
        var success = await _authService.UpdateEmployeeAsync(
            emp.prno,
            emp.Role,
            newStatus,
            emp.ModulePermissions
        );

        if (success)
        {
            TempData["SuccessMessage"] = $"Employee {emp.prno} is now {(newStatus ? "Activated" : "Deactivated")}.";
        }
        else
        {
            TempData["ErrorMessage"] = $"Failed to change status for {emp.prno}.";
        }

        return RedirectToAction(nameof(Index));
    }
}
