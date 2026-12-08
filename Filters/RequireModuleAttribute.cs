using DotNetMvcTest.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using System.Security.Claims;

namespace DotNetMvcTest.Filters;

/// <summary>
/// Enforces module-level authorization on controllers or action methods.
/// Verifies whether the authenticated employee has permission for the specified module.
/// SuperAdministrator has unrestricted bypass.
/// </summary>
[AttributeUsage(AttributeTargets.Class | AttributeTargets.Method, AllowMultiple = true, Inherited = true)]
public class RequireModuleAttribute : Attribute, IAsyncActionFilter
{
    private readonly string _moduleName;

    public RequireModuleAttribute(string moduleName)
    {
        _moduleName = moduleName;
    }

    public async Task OnActionExecutionAsync(ActionExecutingContext context, ActionExecutionDelegate next)
    {
        var user = context.HttpContext.User;

        // 1. Must be authenticated
        if (user.Identity?.IsAuthenticated != true)
        {
            if (IsApiRequest(context.HttpContext.Request))
            {
                context.Result = new UnauthorizedObjectResult(new
                {
                    success = false,
                    error = "Authentication required."
                });
            }
            else
            {
                context.Result = new ChallengeResult();
            }
            return;
        }

        var prno = user.FindFirstValue(ClaimTypes.NameIdentifier) ?? user.Identity?.Name ?? string.Empty;
        var role = user.FindFirstValue(ClaimTypes.Role) ?? string.Empty;

        // 2. SuperAdministrator has unrestricted access to all modules
        if (string.Equals(role, "SuperAdministrator", StringComparison.OrdinalIgnoreCase))
        {
            await next();
            return;
        }

        var authService = context.HttpContext.RequestServices.GetRequiredService<IEmployeeAuthService>();

        if (authService.IsSuperAdministrator(prno))
        {
            await next();
            return;
        }

        // 4. Verify module permission
        var hasAccess = await authService.HasModulePermissionAsync(prno, role, _moduleName);
        if (!hasAccess)
        {
            if (IsApiRequest(context.HttpContext.Request))
            {
                context.Result = new ObjectResult(new
                {
                    success = false,
                    error = $"Access denied. You do not have permission for the '{_moduleName}' module."
                })
                {
                    StatusCode = StatusCodes.Status403Forbidden
                };
            }
            else
            {
                context.Result = new RedirectToActionResult("AccessDenied", "Account", null);
            }
            return;
        }

        await next();
    }

    private static bool IsApiRequest(HttpRequest request)
    {
        if (request.Path.StartsWithSegments("/api")) return true;
        var accept = request.Headers.Accept.ToString();
        return accept.Contains("application/json");
    }
}

