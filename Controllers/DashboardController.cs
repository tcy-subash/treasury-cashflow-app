using DotNetMvcTest.Filters;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace DotNetMvcTest.Controllers;

/// <summary>
/// Treasury Dashboard Controller.
/// Authorized for users with Dashboard module permission.
/// </summary>
[Authorize]
[RequireModule("Dashboard")]
public class DashboardController : Controller
{
    public IActionResult Index()
    {
        return View();
    }
}
