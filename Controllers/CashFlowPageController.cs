using DotNetMvcTest.Filters;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace DotNetMvcTest.Controllers
{
    [Authorize(Roles = "SuperAdministrator,Administrator,TreasuryManager,TreasuryExecutive,Auditor")]
    [RequireModule("Cash Flow")]
    public class CashFlowPageController : Controller
    {
        public IActionResult Index()
        {
            return View("/Views/CashFlowPage/Index.cshtml");
        }
    }
}
