using DotNetMvcTest.Filters;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace DotNetMvcTest.Controllers;

/// <summary>
/// Placeholder — Borrowings &amp; Facilities module.
/// </summary>
[Authorize(Roles = "SuperAdministrator,Administrator,TreasuryManager,TreasuryExecutive")]
[RequireModule("Other Treasury modules")]
public class BorrowingsController : Controller
{
    public IActionResult Index() => View();
}

/// <summary>
/// Placeholder — Investments &amp; Repayments module.
/// </summary>
[Authorize(Roles = "SuperAdministrator,Administrator,TreasuryManager,TreasuryExecutive")]
[RequireModule("Other Treasury modules")]
public class InvestmentsController : Controller
{
    public IActionResult Index() => View();
}

/// <summary>
/// Placeholder — Reconciliation module.
/// </summary>
[Authorize(Roles = "SuperAdministrator,Administrator,TreasuryManager,TreasuryExecutive,Auditor")]
[RequireModule("Other Treasury modules")]
public class ReconciliationController : Controller
{
    public IActionResult Index() => View();
}
