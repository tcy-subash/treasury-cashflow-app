using System.Security.Claims;
using DotNetMvcTest.Models;
using DotNetMvcTest.Services;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;

namespace DotNetMvcTest.Controllers;

/// <summary>
/// Handles employee PR Number authentication, session management, and logout.
/// Preserves existing Identity infrastructure while using company-style PR Number login.
/// </summary>
public class AccountController : Controller
{
    private readonly IEmployeeAuthService _authService;
    private readonly SignInManager<IdentityUser> _signInManager;
    private readonly ILogger<AccountController> _logger;

    public AccountController(
        IEmployeeAuthService authService,
        SignInManager<IdentityUser> signInManager,
        ILogger<AccountController> logger)
    {
        _authService   = authService;
        _signInManager = signInManager;
        _logger        = logger;
    }

    // ── LOGIN GET ────────────────────────────────────────────────────
    [HttpGet]
    [AllowAnonymous]
    public IActionResult Login(string? returnUrl = null)
    {
        if (User.Identity?.IsAuthenticated == true)
        {
            return RedirectToLocal(returnUrl) ?? RedirectToAction("Index", "Dashboard");
        }

        return View(new LoginViewModel { ReturnUrl = returnUrl });
    }

    // ── LOGIN POST ───────────────────────────────────────────────────
    [HttpPost]
    [AllowAnonymous]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Login(LoginViewModel model)
    {
        if (!ModelState.IsValid)
            return View(model);

        var (success, errorMessage, employee) = await _authService.AuthenticateAsync(model.PrNumber, model.Password);

        if (!success || employee == null)
        {
            ModelState.AddModelError(string.Empty, errorMessage ?? "Invalid PR Number or password.");
            return View(model);
        }

        // Build authenticated claims
        var claims = new List<Claim>
        {
            new Claim(ClaimTypes.NameIdentifier, employee.prno),
            new Claim(ClaimTypes.Name, employee.prno),
            new Claim(ClaimTypes.Role, employee.Role),
            new Claim(ClaimTypes.Email, $"{employee.prno}@cpcl.local"), // For compatibility with SaveBatch
            new Claim("SAPNO", employee.SAPNO ?? ""),
            new Claim("OrgCode", employee.c03_ORGANISATION_CODE ?? ""),
            new Claim("EmployeeName", employee.Name ?? ""),
            new Claim("Positioncode", employee.Positioncode ?? ""),
            new Claim("Gender", employee.Gender?.ToString() ?? ""),
            new Claim("AvatarPath", employee.AvatarPath ?? ""),
            new Claim("ProfileTheme", employee.ProfileTheme ?? ""),
            new Claim(ClaimTypes.GivenName, !string.IsNullOrWhiteSpace(employee.Name) ? employee.Name : employee.prno)
        };

        // SuperAdministrator also receives Administrator and Manager claims for full backward-compatible role checks
        if (employee.Role == "SuperAdministrator" || _authService.IsSuperAdministrator(employee.prno))
        {
            claims.Add(new Claim(ClaimTypes.Role, "Administrator"));
            claims.Add(new Claim(ClaimTypes.Role, "TreasuryManager"));
            claims.Add(new Claim(ClaimTypes.Role, "TreasuryExecutive"));
        }

        var identity = new ClaimsIdentity(claims, IdentityConstants.ApplicationScheme);
        var principal = new ClaimsPrincipal(identity);

        var authProperties = new AuthenticationProperties
        {
            IsPersistent = model.RememberMe,
            IssuedUtc    = DateTimeOffset.UtcNow,
            ExpiresUtc   = model.RememberMe
                ? DateTimeOffset.UtcNow.AddDays(14)
                : DateTimeOffset.UtcNow.AddHours(8)
        };

        await HttpContext.SignInAsync(IdentityConstants.ApplicationScheme, principal, authProperties);
        _logger.LogInformation("Employee {PrNo} signed in successfully. Role: {Role}, RememberMe: {RememberMe}",
            employee.prno, employee.Role, model.RememberMe);

        return RedirectToLocal(model.ReturnUrl) ?? RedirectToAction("Index", "Dashboard");
    }

    // ── LOGOUT ───────────────────────────────────────────────────────
    [HttpPost]
    [Authorize]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Logout()
    {
        _logger.LogInformation("User {Name} logged out.", User.Identity?.Name);
        await HttpContext.SignOutAsync(IdentityConstants.ApplicationScheme);
        await _signInManager.SignOutAsync();
        return RedirectToAction("Login", "Account");
    }

    // ── UPDATE AVATAR & PROFILE THEME ────────────────────────────────
    [HttpPost]
    [Authorize]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> UpdateAvatar([FromBody] UpdateAvatarRequest? request)
    {
        var prno = User.Identity?.Name?.Trim();
        if (string.IsNullOrWhiteSpace(prno))
        {
            return Unauthorized(new { success = false, message = "Authentication required." });
        }

        if (request == null)
        {
            return BadRequest(new { success = false, message = "Invalid request payload." });
        }

        var normalizedPath = AvatarCatalog.NormalizeAvatarPath(request.AvatarPath);
        if (normalizedPath == null)
        {
            return BadRequest(new { success = false, message = "Invalid avatar selection. Please choose an approved avatar." });
        }

        var employee = await _authService.GetByPrNumberAsync(prno);
        var authoritativeTheme = employee?.Gender == 2
            ? AvatarCatalog.ThemeFemale
            : AvatarCatalog.ThemeMale;

        var updated = await _authService.UpdateAvatarPreferenceAsync(prno, normalizedPath, authoritativeTheme);
        if (!updated)
        {
            return StatusCode(StatusCodes.Status500InternalServerError, new
            {
                success = false,
                message = "Unable to save avatar preference to the database. Please try again."
            });
        }

        // Refresh authentication cookie claims so the new avatar & authoritative theme persist across page loads
        var existingClaims = User.Claims
            .Where(c => c.Type != "AvatarPath" && c.Type != "ProfileTheme")
            .ToList();
        existingClaims.Add(new Claim("AvatarPath", normalizedPath));
        existingClaims.Add(new Claim("ProfileTheme", authoritativeTheme));

        var identity = new ClaimsIdentity(existingClaims, IdentityConstants.ApplicationScheme);
        var principal = new ClaimsPrincipal(identity);
        await HttpContext.SignInAsync(IdentityConstants.ApplicationScheme, principal);

        return Json(new
        {
            success = true,
            avatarPath = normalizedPath,
            profileTheme = authoritativeTheme,
            message = "Avatar updated successfully."
        });
    }

    // ── ACCESS DENIED ────────────────────────────────────────────────
    [HttpGet]
    [AllowAnonymous]
    public IActionResult AccessDenied() => View();

    // ── HELPERS ──────────────────────────────────────────────────────
    private IActionResult? RedirectToLocal(string? returnUrl)
    {
        if (!string.IsNullOrWhiteSpace(returnUrl) && Url.IsLocalUrl(returnUrl))
            return Redirect(returnUrl);

        return null;
    }
}
