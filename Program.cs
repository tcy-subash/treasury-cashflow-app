
using DotNetMvcTest.Data;
using DotNetMvcTest.Models;
using DotNetMvcTest.Services;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.Identity;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

// =====================================================
// CREATE APPLICATION BUILDER
// =====================================================

var builder = WebApplication.CreateBuilder(args);

var connectionString =
    builder.Configuration.GetConnectionString("CashFlowDb")
    ?? throw new InvalidOperationException(
        "Connection string 'CashFlowDb' is not configured.");

// =====================================================
// SERVICES
// =====================================================

builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen();

builder.Services.AddControllersWithViews();

// ── Persistent Data Protection Key Repository ──────────────────────
var dpSection = builder.Configuration.GetSection("DataProtection");
var configuredKeyPath = dpSection["KeyDirectory"];

// Expand environment variables if present (e.g. %ProgramData%)
var keyDirectoryPath = !string.IsNullOrWhiteSpace(configuredKeyPath)
    ? Environment.ExpandEnvironmentVariables(configuredKeyPath)
    : Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
        "CPCL_Treasury",
        "DataProtection-Keys");

// If relative path, anchor to ContentRootPath
if (!Path.IsPathRooted(keyDirectoryPath))
{
    keyDirectoryPath = Path.GetFullPath(Path.Combine(builder.Environment.ContentRootPath, keyDirectoryPath));
}

var keyDirectory = new DirectoryInfo(keyDirectoryPath);
var currentIdentity = OperatingSystem.IsWindows()
    ? System.Security.Principal.WindowsIdentity.GetCurrent().Name
    : Environment.UserName;

try
{
    // 1. Verify directory existence or create it
    if (!keyDirectory.Exists)
    {
        keyDirectory.Create();
        keyDirectory.Refresh();
    }

    // 2. Safe probe: Verify write, read, and delete permissions without creating/rotating keys
    var probeFilePath = Path.Combine(keyDirectory.FullName, $".access_probe_{Guid.NewGuid():N}.tmp");
    try
    {
        File.WriteAllText(probeFilePath, "DataProtection-Access-Probe");
        var readContent = File.ReadAllText(probeFilePath);
        if (readContent != "DataProtection-Access-Probe")
        {
            throw new IOException("Probe verification read mismatch.");
        }
    }
    finally
    {
        if (File.Exists(probeFilePath))
        {
            File.Delete(probeFilePath);
        }
    }

    // 3. Verify read access to all existing XML key files
    var existingKeyFiles = keyDirectory.GetFiles("*.xml");
    foreach (var keyFile in existingKeyFiles)
    {
        using var stream = keyFile.Open(FileMode.Open, FileAccess.Read, FileShare.Read);
        // Validates file handle can be opened for read by the current process
    }
}
catch (Exception ex)
{
    throw new InvalidOperationException(
        $"CRITICAL: Data Protection key repository at '{keyDirectoryPath}' is not fully accessible. " +
        $"Current Process Identity: '{currentIdentity}'. " +
        $"Ensure this identity has Read, Write, and Modify NTFS permissions on '{keyDirectoryPath}'. " +
        $"Inner Error: {ex.Message}", ex);
}

var appName = dpSection["ApplicationName"] ?? "CPCL.TreasuryManagement";
var protectWithDpapi = dpSection.GetValue<bool>("ProtectKeysWithDpapi", true);
var protectToLocalMachine = dpSection.GetValue<bool>("ProtectToLocalMachine", true);

var dpBuilder = builder.Services.AddDataProtection()
    .PersistKeysToFileSystem(keyDirectory)
    .SetApplicationName(appName);

if (OperatingSystem.IsWindows() && protectWithDpapi)
{
    dpBuilder.ProtectKeysWithDpapi(protectToLocalMachine: protectToLocalMachine);
}

// ── Company-Style PR Number Authentication & Services ─────────────
builder.Services.AddScoped<IEmployeeAuthService, EmployeeAuthService>();
builder.Services.AddSingleton<ICashFlowCalculationEngine, CashFlowCalculationEngine>();

// ── EF Core InMemory Database (existing Products demo) ────────────
// Intentionally kept on InMemory; the Products feature uses AppDbContext.
builder.Services.AddDbContext<AppDbContext>(options =>
    options.UseInMemoryDatabase("ProductsDb"));

// ── ASP.NET Core Identity (SQL Server — CPCL_CashFlow_Local) ──────
// Identity tables (AspNetUsers, AspNetRoles, etc.) live in the same
// SQL Server database alongside the existing Cash Flow tables.
// Cash Flow data is still accessed exclusively via ADO.NET SPs.
builder.Services.AddDbContext<ApplicationDbContext>(options =>
    options.UseSqlServer(connectionString));

builder.Services.AddIdentity<IdentityUser, IdentityRole>(options =>
    {
        // Password policy — no minimum length, no complexity requirements (allows employee assigned passwords)
        options.Password.RequiredLength         = 1;
        options.Password.RequireDigit           = false;
        options.Password.RequireUppercase       = false;
        options.Password.RequireLowercase       = false;
        options.Password.RequireNonAlphanumeric = false;
        options.Password.RequiredUniqueChars    = 1;

        // Lockout policy
        options.Lockout.DefaultLockoutTimeSpan  = TimeSpan.FromMinutes(10);
        options.Lockout.MaxFailedAccessAttempts = 5;
        options.Lockout.AllowedForNewUsers      = true;

        // User settings
        options.User.RequireUniqueEmail = true;
        options.SignIn.RequireConfirmedEmail = false;  // No email server in dev
    })
    .AddEntityFrameworkStores<ApplicationDbContext>()
    .AddDefaultTokenProviders();

// Cookie configuration
builder.Services.ConfigureApplicationCookie(options =>
{
    options.LoginPath        = "/Account/Login";
    options.LogoutPath       = "/Account/Logout";
    options.AccessDeniedPath = "/Account/AccessDenied";
    options.Cookie.HttpOnly  = true;
    options.Cookie.SecurePolicy = Microsoft.AspNetCore.Http.CookieSecurePolicy.SameAsRequest;
    options.ExpireTimeSpan   = TimeSpan.FromHours(8);
    options.SlidingExpiration = true;
});

// =====================================================
// BUILD APPLICATION
// =====================================================

var app = builder.Build();

// =====================================================
// TEMPORARY SQL SERVER CONNECTION TEST
// =====================================================

app.MapGet("/api/cashflow/test-connection", async () =>
{
    try
    {
        await using var connection = new SqlConnection(connectionString);
        await connection.OpenAsync();
        return Results.Ok(new
        {
            status  = "Success",
            message = "Connected to CPCL_CashFlow_Local"
        });
    }
    catch (SqlException)
    {
        return Results.Problem(
            detail: "SQL Server connection failed. Check the server, database, credentials, and SQL Server availability.",
            statusCode: 500
        );
    }
});

// =====================================================
// MIDDLEWARE
// =====================================================

app.UseSwagger();
app.UseSwaggerUI();

if (!app.Environment.IsDevelopment())
{
    app.UseExceptionHandler("/Home/Error");
    app.UseHsts();
}

app.UseHttpsRedirection();
app.UseRouting();

// Authentication MUST come before Authorization
app.UseAuthentication();
app.UseAuthorization();

// .NET 10 static asset configuration
app.MapStaticAssets();

// =====================================================
// MVC ROUTING
// =====================================================

app.MapControllerRoute(
    name: "default",
    pattern: "{controller=Dashboard}/{action=Index}/{id?}")
    .WithStaticAssets();

// =====================================================
// API CONTROLLER ROUTING — EXISTING CRUD
// =====================================================

app.MapControllers();

// =====================================================
// EXISTING TEST API
// =====================================================

app.MapGet("/api/test", () =>
{
    return Results.Ok(new
    {
        message = "Hello from .NET 10!",
        status  = "Success"
    });
});

// =====================================================
// SEED SAMPLE PRODUCTS (InMemory)
// =====================================================

using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider
        .GetRequiredService<AppDbContext>();

    if (!db.Products.Any())
    {
        db.Products.AddRange(
            new Product { Name = "Keyboard", Price = 1499 },
            new Product { Name = "Mouse",    Price = 699  }
        );

        db.SaveChanges();
    }
}

// =====================================================
// APPLY IDENTITY MIGRATIONS & SEED ROLES / ADMIN
// =====================================================

using (var scope = app.Services.CreateScope())
{
    var logger = scope.ServiceProvider
        .GetRequiredService<ILogger<Program>>();

    try
    {
        // Apply any pending Identity migrations safely
        var identityDb = scope.ServiceProvider
            .GetRequiredService<ApplicationDbContext>();

        await identityDb.Database.MigrateAsync();

        // Seed roles and optional initial administrator
        await IdentitySeeder.SeedAsync(scope.ServiceProvider);

        // Seed 20 dummy employee records for PR Number authentication
        await EmployeeSeeder.SeedAsync(scope.ServiceProvider);

        // Ensure Cash Flow DB stored procedure and schema allow optional Remark
        await CashFlowDbPatcher.PatchAsync(scope.ServiceProvider);
    }
    catch (Exception ex)
    {
        logger.LogError(ex,
            "An error occurred during Identity database migration or seeding. " +
            "The application will still start; fix the database issue and restart.");
    }
}

// =====================================================
// RUN APPLICATION
// =====================================================

app.Run();
