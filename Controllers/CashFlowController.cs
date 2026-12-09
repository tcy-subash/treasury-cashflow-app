using System.Data;
using System.Security.Claims;
using DotNetMvcTest.Filters;
using DotNetMvcTest.Models;
using DotNetMvcTest.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;

namespace DotNetMvcTest.Controllers
{
    [ApiController]
    [Route("api/cashflow")]
    [Authorize(Roles = "SuperAdministrator,Administrator,TreasuryManager,TreasuryExecutive,Auditor")]
    [RequireModule("Cash Flow")]
    public class CashFlowController : ControllerBase
    {
        private readonly IConfiguration _configuration;
        private readonly UserManager<IdentityUser> _userManager;
        private readonly ICashFlowCalculationEngine _calculationEngine;

        public CashFlowController(
            IConfiguration configuration,
            UserManager<IdentityUser> userManager,
            ICashFlowCalculationEngine calculationEngine)
        {
            _configuration = configuration;
            _userManager = userManager;
            _calculationEngine = calculationEngine;
        }

        private SqlConnection CreateConnection()
        {
            var connectionString =
                _configuration.GetConnectionString("CashFlowDb");

            if (string.IsNullOrWhiteSpace(connectionString))
            {
                throw new InvalidOperationException(
                    "Connection string 'CashFlowDb' is not configured.");
            }

            return new SqlConnection(connectionString);
        }

        private static async Task<List<Dictionary<string, object?>>> ReadRowsAsync(
            SqlDataReader reader)
        {
            var results = new List<Dictionary<string, object?>>();

            while (await reader.ReadAsync())
            {
                var row = new Dictionary<string, object?>();

                for (int i = 0; i < reader.FieldCount; i++)
                {
                    var colName = reader.GetName(i);
                    if (reader.IsDBNull(i))
                    {
                        row[colName] = null;
                    }
                    else
                    {
                        var val = reader.GetValue(i);
                        // Encode RowVersion as Base64 string for clean JSON transport
                        if (val is byte[] bytes && string.Equals(colName, "RowVersion", StringComparison.OrdinalIgnoreCase))
                        {
                            row[colName] = Convert.ToBase64String(bytes);
                        }
                        else
                        {
                            row[colName] = val;
                        }
                    }
                }

                results.Add(row);
            }

            return results;
        }

        [HttpGet("financial-years")]
        public async Task<IActionResult> GetFinancialYears()
        {
            await using var connection = CreateConnection();
            await connection.OpenAsync();

            const string sql = @"
                SELECT
                    fy.FinancialYearId,
                    fy.FinancialYearName,
                    fy.StartDate,
                    fy.EndDate,
                    COALESCE(
                        (SELECT MAX(p.EntryDate)
                         FROM dbo.FinTeamProjectedMaster p
                         WHERE p.FinancialYearId = fy.FinancialYearId
                           AND p.EntryDate >= fy.StartDate
                           AND p.EntryDate <= fy.EndDate),
                        fy.EndDate
                    ) AS DefaultProjectedDate,
                    COALESCE(
                        (SELECT MAX(d.EntryDate)
                         FROM dbo.CashFlowDailyValues d
                         WHERE d.FinancialYearId = fy.FinancialYearId
                           AND d.ValueType = 'Actual'
                           AND d.EntryDate >= fy.StartDate
                           AND d.EntryDate <= fy.EndDate),
                        fy.EndDate
                    ) AS DefaultActualDate
                FROM dbo.CashFlowFinancialYears fy
                ORDER BY fy.FinancialYearId;";

            await using var cmd = new SqlCommand(sql, connection);
            await using var reader = await cmd.ExecuteReaderAsync();

            var list = new List<object>();
            while (await reader.ReadAsync())
            {
                list.Add(new
                {
                    financialYearId = reader.GetInt32(reader.GetOrdinal("FinancialYearId")),
                    financialYearName = reader.GetString(reader.GetOrdinal("FinancialYearName")),
                    startDate = reader.GetDateTime(reader.GetOrdinal("StartDate")).ToString("yyyy-MM-dd"),
                    endDate = reader.GetDateTime(reader.GetOrdinal("EndDate")).ToString("yyyy-MM-dd"),
                    defaultProjectedDate = reader.GetDateTime(reader.GetOrdinal("DefaultProjectedDate")).ToString("yyyy-MM-dd"),
                    defaultActualDate = reader.GetDateTime(reader.GetOrdinal("DefaultActualDate")).ToString("yyyy-MM-dd")
                });
            }

            return Ok(list);
        }

        [HttpGet("default-dates")]
        public async Task<IActionResult> GetDefaultDates([FromQuery] int financialYearId = 1)
        {
            if (financialYearId <= 0)
                return BadRequest("Financial year ID must be greater than zero.");

            await using var connection = CreateConnection();
            await connection.OpenAsync();

            const string sql = @"
                SELECT
                    fy.FinancialYearId,
                    fy.StartDate,
                    fy.EndDate,
                    COALESCE(
                        (SELECT MAX(p.EntryDate)
                         FROM dbo.FinTeamProjectedMaster p
                         WHERE p.FinancialYearId = fy.FinancialYearId
                           AND p.EntryDate >= fy.StartDate
                           AND p.EntryDate <= fy.EndDate),
                        fy.EndDate
                    ) AS DefaultProjectedDate,
                    COALESCE(
                        (SELECT MAX(d.EntryDate)
                         FROM dbo.CashFlowDailyValues d
                         WHERE d.FinancialYearId = fy.FinancialYearId
                           AND d.ValueType = 'Actual'
                           AND d.EntryDate >= fy.StartDate
                           AND d.EntryDate <= fy.EndDate),
                        fy.EndDate
                    ) AS DefaultActualDate
                FROM dbo.CashFlowFinancialYears fy
                WHERE fy.FinancialYearId = @FinancialYearId;";

            await using var cmd = new SqlCommand(sql, connection);
            cmd.Parameters.Add("@FinancialYearId", SqlDbType.Int).Value = financialYearId;

            await using var reader = await cmd.ExecuteReaderAsync();
            if (!await reader.ReadAsync())
                return NotFound("Financial year not found.");

            return Ok(new
            {
                financialYearId = reader.GetInt32(reader.GetOrdinal("FinancialYearId")),
                startDate = reader.GetDateTime(reader.GetOrdinal("StartDate")).ToString("yyyy-MM-dd"),
                endDate = reader.GetDateTime(reader.GetOrdinal("EndDate")).ToString("yyyy-MM-dd"),
                defaultProjectedDate = reader.GetDateTime(reader.GetOrdinal("DefaultProjectedDate")).ToString("yyyy-MM-dd"),
                defaultActualDate = reader.GetDateTime(reader.GetOrdinal("DefaultActualDate")).ToString("yyyy-MM-dd")
            });
        }

        [HttpGet("categories")]
        public async Task<IActionResult> GetCategories()
        {
            await using var connection = CreateConnection();

            await using var command = new SqlCommand(
                "dbo.usp_CashFlow_GetCategories", connection)
            {
                CommandType = CommandType.StoredProcedure
            };

            await connection.OpenAsync();

            await using var reader = await command.ExecuteReaderAsync();

            var categories = new List<object>();

            while (await reader.ReadAsync())
            {
                int? serialNumber = null;
                for (int i = 0; i < reader.FieldCount; i++)
                {
                    if (string.Equals(reader.GetName(i), "SerialNumber", StringComparison.OrdinalIgnoreCase))
                    {
                        if (!reader.IsDBNull(i)) serialNumber = reader.GetInt32(i);
                        break;
                    }
                }

                var catId = reader.GetInt32(reader.GetOrdinal("CategoryId"));
                if (!serialNumber.HasValue)
                {
                    serialNumber = CashFlowCategoryConstants.GetCanonicalSerialNumber(catId);
                }

                categories.Add(new
                {
                    categoryId = catId,
                    categoryName = reader.GetString(reader.GetOrdinal("CategoryName")),
                    serialNumber = serialNumber,
                    sectionName = reader.GetString(reader.GetOrdinal("SectionName")),
                    displayOrder = reader.GetInt32(reader.GetOrdinal("DisplayOrder")),
                    rowType = reader.GetString(reader.GetOrdinal("RowType"))
                });
            }

            return Ok(categories);
        }

        [HttpGet("statement-grid")]
        public async Task<IActionResult> GetStatementGrid(
            [FromQuery] int financialYearId,
            [FromQuery] DateTime fromDate,
            [FromQuery] DateTime toDate,
            [FromQuery] string? valueType = null)
        {
            if (financialYearId <= 0)
                return BadRequest("Financial year ID must be greater than zero.");

            if (fromDate.Date > toDate.Date)
                return BadRequest("From date must be on or before to date.");

            var isAllTypes = string.IsNullOrWhiteSpace(valueType) || valueType.Equals("All", StringComparison.OrdinalIgnoreCase);

            if (!isAllTypes && valueType != "Actual" && valueType != "Projected")
                return BadRequest("Value type must be Actual, Projected, or omitted to return both.");

            await using var connection = CreateConnection();

            await using var command = new SqlCommand(
                "dbo.usp_CashFlow_GetStatementGrid", connection)
            {
                CommandType = CommandType.StoredProcedure
            };

            var config = _calculationEngine.GetDefaultConfig(financialYearId);
            var queryFrom = (fromDate.Date < config.StartDate.Date) ? fromDate.Date : config.StartDate.Date;

            command.Parameters.Add(
                "@FinancialYearId", SqlDbType.Int).Value = financialYearId;

            command.Parameters.Add(
                "@FromDate", SqlDbType.Date).Value = queryFrom;

            command.Parameters.Add(
                "@ToDate", SqlDbType.Date).Value = toDate.Date;

            command.Parameters.Add(
                "@ValueType", SqlDbType.VarChar, 12).Value = isAllTypes ? DBNull.Value : valueType;

            await connection.OpenAsync();

            await using var reader = await command.ExecuteReaderAsync();
            var rawRows = await ReadRowsAsync(reader);

            var calculatedGrid = _calculationEngine.CalculateStatementGrid(
                rawRows, fromDate.Date, toDate.Date, config);

            return Ok(calculatedGrid);
        }

        [HttpGet("summary")]
        public async Task<IActionResult> GetSummary(
            [FromQuery] int financialYearId,
            [FromQuery] DateTime asOfDate,
            [FromQuery] string? valueType = null)
        {
            if (financialYearId <= 0)
                return BadRequest("Financial year ID must be greater than zero.");

            var isAllTypes = string.IsNullOrWhiteSpace(valueType) || valueType.Equals("All", StringComparison.OrdinalIgnoreCase);

            if (!isAllTypes && valueType != "Actual" && valueType != "Projected")
                return BadRequest("Value type must be Actual, Projected, or omitted to return both.");

            await using var connection = CreateConnection();
            await connection.OpenAsync();

            if (isAllTypes)
            {
                var summaryResult = new Dictionary<string, object?>();

                foreach (var vt in new[] { "Actual", "Projected" })
                {
                    await using var cmd = new SqlCommand("dbo.usp_CashFlow_GetSummary", connection)
                    {
                        CommandType = CommandType.StoredProcedure
                    };
                    cmd.Parameters.Add("@FinancialYearId", SqlDbType.Int).Value = financialYearId;
                    cmd.Parameters.Add("@AsOfDate", SqlDbType.Date).Value = asOfDate.Date;
                    cmd.Parameters.Add("@ValueType", SqlDbType.VarChar, 12).Value = vt;

                    await using var r = await cmd.ExecuteReaderAsync();
                    var rows = await ReadRowsAsync(r);
                    summaryResult[vt] = rows.FirstOrDefault();
                }

                return Ok(summaryResult);
            }
            else
            {
                await using var command = new SqlCommand(
                    "dbo.usp_CashFlow_GetSummary", connection)
                {
                    CommandType = CommandType.StoredProcedure
                };

                command.Parameters.Add(
                    "@FinancialYearId", SqlDbType.Int).Value = financialYearId;

                command.Parameters.Add(
                    "@AsOfDate", SqlDbType.Date).Value = asOfDate.Date;

                command.Parameters.Add(
                    "@ValueType", SqlDbType.VarChar, 12).Value = valueType!;

                await using var reader = await command.ExecuteReaderAsync();

                return Ok(await ReadRowsAsync(reader));
            }
        }

        [HttpGet("transactions")]
        public async Task<IActionResult> GetTransactions(
            [FromQuery] int financialYearId)
        {
            if (financialYearId <= 0)
                return BadRequest("Financial year ID must be greater than zero.");

            await using var connection = CreateConnection();

            await using var command = new SqlCommand(
                "dbo.usp_CashFlow_GetTransactions", connection)
            {
                CommandType = CommandType.StoredProcedure
            };

            command.Parameters.Add(
                "@FinancialYearId", SqlDbType.Int).Value = financialYearId;

            await connection.OpenAsync();

            await using var reader = await command.ExecuteReaderAsync();

            return Ok(await ReadRowsAsync(reader));
        }

        [HttpGet("projected-amounts")]
        public async Task<IActionResult> GetProjectedAmounts(
            [FromQuery] int financialYearId,
            [FromQuery] DateTime? entryDate = null)
        {
            if (financialYearId <= 0)
                return BadRequest("Financial year ID must be greater than zero.");

            await using var connection = CreateConnection();
            await connection.OpenAsync();

            if (entryDate.HasValue)
            {
                var bounds = await GetFinancialYearBoundsAsync(connection, financialYearId);
                if (bounds == null)
                    return BadRequest("Financial year not found.");
                if (entryDate.Value.Date < bounds.Value.StartDate || entryDate.Value.Date > bounds.Value.EndDate)
                    return BadRequest($"EntryDate {entryDate.Value:yyyy-MM-dd} falls outside financial year ({bounds.Value.StartDate:yyyy-MM-dd} to {bounds.Value.EndDate:yyyy-MM-dd}).");
            }

            await using var command = new SqlCommand(
                "dbo.usp_CashFlow_GetProjectedAmounts", connection)
            {
                CommandType = CommandType.StoredProcedure
            };

            command.Parameters.Add("@FinancialYearId", SqlDbType.Int).Value = financialYearId;
            command.Parameters.Add("@EntryDate", SqlDbType.Date).Value = entryDate.HasValue ? (object)entryDate.Value.Date : DBNull.Value;

            await using var reader = await command.ExecuteReaderAsync();

            return Ok(await ReadRowsAsync(reader));
        }

        [HttpGet("projected-by-date")]
        public async Task<IActionResult> GetProjectedByDate(
            [FromQuery] int financialYearId,
            [FromQuery] DateTime entryDate)
        {
            if (financialYearId <= 0)
                return BadRequest("Financial year ID must be greater than zero.");

            await using var connection = CreateConnection();
            await connection.OpenAsync();

            var bounds = await GetFinancialYearBoundsAsync(connection, financialYearId);
            if (bounds == null)
                return BadRequest("Financial year not found.");

            var targetDate = entryDate.Date;
            if (targetDate < bounds.Value.StartDate || targetDate > bounds.Value.EndDate)
                return BadRequest($"EntryDate {targetDate:yyyy-MM-dd} falls outside financial year ({bounds.Value.StartDate:yyyy-MM-dd} to {bounds.Value.EndDate:yyyy-MM-dd}).");

            var config = _calculationEngine.GetDefaultConfig(financialYearId);
            config.StartDate = bounds.Value.StartDate;
            config.EndDate = bounds.Value.EndDate;

            const string sql = @"
                SELECT
                    c.CategoryId,
                    c.CategoryName,
                    c.SectionName,
                    c.DisplayOrder,
                    c.RowType,
                    p.EntryDate,
                    'Projected' AS ValueType,
                    p.ProjectedAmount AS Amount,
                    NULL AS [RowVersion]
                FROM dbo.CashFlowCategories c
                LEFT JOIN dbo.FinTeamProjectedMaster p
                    ON  p.CategoryId      = c.CategoryId
                    AND p.FinancialYearId = @FinancialYearId
                    AND p.EntryDate      >= @FromDate
                    AND p.EntryDate      <= @ToDate
                WHERE c.IsActive = 1
                ORDER BY c.SectionName, c.DisplayOrder, c.CategoryId, p.EntryDate;";

            await using var cmd = new SqlCommand(sql, connection);
            cmd.Parameters.Add("@FinancialYearId", SqlDbType.Int).Value = financialYearId;
            cmd.Parameters.Add("@FromDate", SqlDbType.Date).Value = bounds.Value.StartDate;
            cmd.Parameters.Add("@ToDate", SqlDbType.Date).Value = targetDate;

            await using var reader = await cmd.ExecuteReaderAsync();
            var rawRows = await ReadRowsAsync(reader);

            var calculatedGrid = _calculationEngine.CalculateStatementGrid(
                rawRows, targetDate, targetDate, config);

            var result = calculatedGrid
                .Where(r =>
                {
                    var ed = r.GetValueOrDefault("EntryDate") as DateTime?;
                    var vt = Convert.ToString(r.GetValueOrDefault("ValueType"));
                    return ed.HasValue && ed.Value.Date == targetDate && string.Equals(vt, "Projected", StringComparison.OrdinalIgnoreCase);
                })
                .ToList();

            return Ok(result);
        }

        [HttpGet("actual-by-date")]
        public async Task<IActionResult> GetActualByDate(
            [FromQuery] int financialYearId,
            [FromQuery] DateTime entryDate)
        {
            if (financialYearId <= 0)
                return BadRequest("Financial year ID must be greater than zero.");

            await using var connection = CreateConnection();
            await connection.OpenAsync();

            var bounds = await GetFinancialYearBoundsAsync(connection, financialYearId);
            if (bounds == null)
                return BadRequest("Financial year not found.");

            var targetDate = entryDate.Date;
            if (targetDate < bounds.Value.StartDate || targetDate > bounds.Value.EndDate)
                return BadRequest($"EntryDate {targetDate:yyyy-MM-dd} falls outside financial year ({bounds.Value.StartDate:yyyy-MM-dd} to {bounds.Value.EndDate:yyyy-MM-dd}).");

            var config = _calculationEngine.GetDefaultConfig(financialYearId);
            config.StartDate = bounds.Value.StartDate;
            config.EndDate = bounds.Value.EndDate;

            // Query dbo.CashFlowDailyValues directly for ValueType = 'Actual' so legitimate
            // actual entries are never hidden by missing CashFlowDateClassifications rows.
            const string sql = @"
                SELECT
                    c.CategoryId,
                    c.CategoryName,
                    c.SectionName,
                    c.DisplayOrder,
                    c.RowType,
                    d.EntryDate,
                    'Actual' AS ValueType,
                    d.Amount,
                    CAST(d.[RowVersion] AS VARBINARY(8)) AS [RowVersion]
                FROM dbo.CashFlowCategories c
                LEFT JOIN dbo.CashFlowDailyValues d
                    ON  d.CategoryId      = c.CategoryId
                    AND d.FinancialYearId = @FinancialYearId
                    AND d.EntryDate      >= @FromDate
                    AND d.EntryDate      <= @ToDate
                    AND d.ValueType       = 'Actual'
                WHERE c.IsActive = 1
                ORDER BY c.SectionName, c.DisplayOrder, c.CategoryId, d.EntryDate;";

            await using var cmd = new SqlCommand(sql, connection);
            cmd.Parameters.Add("@FinancialYearId", SqlDbType.Int).Value = financialYearId;
            cmd.Parameters.Add("@FromDate", SqlDbType.Date).Value = bounds.Value.StartDate;
            cmd.Parameters.Add("@ToDate", SqlDbType.Date).Value = targetDate;

            await using var reader = await cmd.ExecuteReaderAsync();
            var rawRows = await ReadRowsAsync(reader);

            var calculatedGrid = _calculationEngine.CalculateStatementGrid(
                rawRows, targetDate, targetDate, config);

            var result = calculatedGrid
                .Where(r =>
                {
                    var ed = r.GetValueOrDefault("EntryDate") as DateTime?;
                    var vt = Convert.ToString(r.GetValueOrDefault("ValueType"));
                    return ed.HasValue && ed.Value.Date == targetDate && string.Equals(vt, "Actual", StringComparison.OrdinalIgnoreCase);
                })
                .ToList();

            return Ok(result);
        }

        [HttpPost("projected/save")]
        [Authorize(Roles = "SuperAdministrator,Administrator,TreasuryManager,TreasuryExecutive")]
        public async Task<IActionResult> SaveProjectedBatch([FromBody] SaveProjectedBatchRequest request)
        {
            if (!ModelState.IsValid)
            {
                return BadRequest(new { success = false, error = "Invalid projected submission parameters.", details = ModelState });
            }

            if (request.Cells == null || request.Cells.Count == 0)
            {
                return BadRequest(new { success = false, error = "At least one projected cell must be submitted." });
            }

            var seenKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var cell in request.Cells)
            {
                if (CashFlowCategoryConstants.CalculatedCategoryIds.Contains(cell.CategoryId) ||
                    !CashFlowCategoryConstants.EditableDetailCategoryIds.Contains(cell.CategoryId))
                {
                    return BadRequest(new { success = false, error = $"Category ID {cell.CategoryId} is not an editable detail category." });
                }

                var key = $"{cell.CategoryId}_{cell.EntryDate:yyyy-MM-dd}";
                if (!seenKeys.Add(key))
                {
                    return BadRequest(new { success = false, error = $"Duplicate projected cell in batch: Category {cell.CategoryId} for {cell.EntryDate:yyyy-MM-dd}." });
                }
            }

            await using var connection = CreateConnection();
            await connection.OpenAsync();

            var bounds = await GetFinancialYearBoundsAsync(connection, request.FinancialYearId);
            if (bounds == null)
            {
                return BadRequest(new { success = false, error = "Financial year not found." });
            }

            foreach (var cell in request.Cells)
            {
                if (cell.EntryDate.Date < bounds.Value.StartDate || cell.EntryDate.Date > bounds.Value.EndDate)
                {
                    return BadRequest(new
                    {
                        success = false,
                        error = $"Entry date {cell.EntryDate:yyyy-MM-dd} falls outside financial year ({bounds.Value.StartDate:yyyy-MM-dd} to {bounds.Value.EndDate:yyyy-MM-dd})."
                    });
                }
            }

            await using var tx = (SqlTransaction)await connection.BeginTransactionAsync();
            try
            {
                int rowsModified = 0;

                const string upsertSql = @"
                    MERGE dbo.FinTeamProjectedMaster WITH (HOLDLOCK) AS target
                    USING (SELECT @FinancialYearId AS FinancialYearId, @CategoryId AS CategoryId, @EntryDate AS EntryDate) AS src
                    ON (target.FinancialYearId = src.FinancialYearId AND target.CategoryId = src.CategoryId AND target.EntryDate = src.EntryDate)
                    WHEN MATCHED THEN
                        UPDATE SET ProjectedAmount = @ProjectedAmount, UpdatedAt = GETUTCDATE()
                    WHEN NOT MATCHED THEN
                        INSERT (FinancialYearId, CategoryId, EntryDate, ProjectedAmount, CreatedAt, UpdatedAt)
                        VALUES (@FinancialYearId, @CategoryId, @EntryDate, @ProjectedAmount, GETUTCDATE(), NULL);";

                foreach (var cell in request.Cells)
                {
                    await using var cmd = new SqlCommand(upsertSql, connection, tx);
                    cmd.Parameters.Add("@FinancialYearId", SqlDbType.Int).Value = request.FinancialYearId;
                    cmd.Parameters.Add("@CategoryId", SqlDbType.Int).Value = cell.CategoryId;
                    cmd.Parameters.Add("@EntryDate", SqlDbType.Date).Value = cell.EntryDate.Date;
                    cmd.Parameters.Add("@ProjectedAmount", SqlDbType.Decimal).Value = cell.ProjectedAmount;
                    cmd.Parameters["@ProjectedAmount"].Precision = 19;
                    cmd.Parameters["@ProjectedAmount"].Scale = 4;

                    rowsModified += await cmd.ExecuteNonQueryAsync();
                }

                await tx.CommitAsync();

                return Ok(new
                {
                    success = true,
                    rowsModified,
                    message = $"Successfully saved {rowsModified} projected cell(s) to FinTeamProjectedMaster."
                });
            }
            catch (SqlException ex)
            {
                await tx.RollbackAsync();
                return StatusCode(500, new { success = false, error = $"Database error saving projected data: {ex.Message}" });
            }
            catch (Exception ex)
            {
                await tx.RollbackAsync();
                return StatusCode(500, new { success = false, error = $"Unexpected error saving projected data: {ex.Message}" });
            }
        }

        private static async Task<(DateTime StartDate, DateTime EndDate)?> GetFinancialYearBoundsAsync(
            SqlConnection connection, int financialYearId)
        {
            const string sql = @"
                SELECT StartDate, EndDate
                FROM dbo.CashFlowFinancialYears
                WHERE FinancialYearId = @FinancialYearId;";

            await using var cmd = new SqlCommand(sql, connection);
            cmd.Parameters.Add("@FinancialYearId", SqlDbType.Int).Value = financialYearId;

            await using var reader = await cmd.ExecuteReaderAsync();
            if (!await reader.ReadAsync()) return null;

            return (
                reader.GetDateTime(reader.GetOrdinal("StartDate")).Date,
                reader.GetDateTime(reader.GetOrdinal("EndDate")).Date
            );
        }

        // =================================================================
        // BATCH SAVE ENDPOINT
        // Authorized: Administrator, TreasuryManager, TreasuryExecutive
        // Strictly Denied: Auditor
        // =================================================================
        [HttpPost("save")]
        [Authorize(Roles = "SuperAdministrator,Administrator,TreasuryManager,TreasuryExecutive")]
        public async Task<IActionResult> SaveBatch([FromBody] SaveBatchRequest request)
        {
            if (!ModelState.IsValid)
            {
                return BadRequest(new { success = false, error = "Invalid submission parameters.", details = ModelState });
            }

            if (request.Cells == null || request.Cells.Count == 0)
            {
                return BadRequest(new { success = false, error = "At least one cell change must be submitted." });
            }

            // Calculation Engine Validation: Rejects calculated/summary rows and invalid FY dates
            var (isValidSubmission, validationError) = _calculationEngine.ValidateSaveBatchSubmission(request);
            if (!isValidSubmission)
            {
                return BadRequest(new { success = false, error = validationError });
            }

            // 1. Resolve Identity strictly from authenticated principal
            var userId = User.FindFirstValue(ClaimTypes.NameIdentifier);
            var userEmail = User.FindFirstValue(ClaimTypes.Email);

            if (string.IsNullOrWhiteSpace(userId) || string.IsNullOrWhiteSpace(userEmail))
            {
                var user = await _userManager.GetUserAsync(User);
                if (user != null)
                {
                    userId ??= user.Id;
                    userEmail ??= user.Email;
                }
            }

            if (string.IsNullOrWhiteSpace(userId) || string.IsNullOrWhiteSpace(userEmail))
            {
                return Unauthorized(new { success = false, error = "Authenticated user identity or verified email could not be resolved." });
            }

            // 2. Build Table-Valued Parameter DataTable
            var cellDataTable = new DataTable();
            cellDataTable.Columns.Add("CategoryId", typeof(int));
            cellDataTable.Columns.Add("EntryDate", typeof(DateTime));
            cellDataTable.Columns.Add("ValueType", typeof(string));
            var colAmount = new DataColumn("NewAmount", typeof(decimal)) { AllowDBNull = true };
            var colRowVersion = new DataColumn("RowVersion", typeof(byte[])) { AllowDBNull = true };
            cellDataTable.Columns.Add(colAmount);
            cellDataTable.Columns.Add(colRowVersion);

            var seenKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

            foreach (var cell in request.Cells)
            {
                var key = $"{cell.CategoryId}_{cell.EntryDate:yyyy-MM-dd}_{cell.ValueType}";
                if (!seenKeys.Add(key))
                {
                    return BadRequest(new { success = false, error = $"Duplicate cell in batch: Category {cell.CategoryId} for {cell.EntryDate:yyyy-MM-dd} ({cell.ValueType})." });
                }

                byte[]? rowVersionBytes = null;
                if (!string.IsNullOrWhiteSpace(cell.RowVersion))
                {
                    try
                    {
                        rowVersionBytes = Convert.FromBase64String(cell.RowVersion);
                        if (rowVersionBytes.Length != 8)
                        {
                            return BadRequest(new { success = false, error = "Invalid RowVersion token: Must be exactly 8 bytes." });
                        }
                    }
                    catch (FormatException)
                    {
                        return BadRequest(new { success = false, error = "Invalid RowVersion token format: Base64 decoding failed." });
                    }
                }

                cellDataTable.Rows.Add(
                    cell.CategoryId,
                    cell.EntryDate.Date,
                    cell.ValueType,
                    cell.NewAmount.HasValue ? (object)cell.NewAmount.Value : DBNull.Value,
                    rowVersionBytes != null ? (object)rowVersionBytes : DBNull.Value
                );
            }

            // 3. Execute usp_CashFlow_SaveBatch
            var batchId = Guid.NewGuid();

            try
            {
                await using var connection = CreateConnection();
                await using var command = new SqlCommand("dbo.usp_CashFlow_SaveBatch", connection)
                {
                    CommandType = CommandType.StoredProcedure
                };

                // Always resolve PR Number from authenticated session — never trust the request body.
                var prNumber = User.Identity?.Name
                               ?? User.FindFirstValue(ClaimTypes.NameIdentifier)
                               ?? string.Empty;

                command.Parameters.Add("@FinancialYearId", SqlDbType.Int).Value = request.FinancialYearId;
                command.Parameters.Add("@PrNumber", SqlDbType.NVarChar, 100).Value = prNumber;
                var remarkValue = string.IsNullOrWhiteSpace(request.Remark) ? (object)DBNull.Value : request.Remark.Trim();
                command.Parameters.Add("@Remark", SqlDbType.NVarChar, 1000).Value = remarkValue;
                command.Parameters.Add("@ModifiedByUserId", SqlDbType.NVarChar, 450).Value = userId;
                command.Parameters.Add("@ModifiedByEmail", SqlDbType.NVarChar, 256).Value = userEmail;
                command.Parameters.Add("@BatchId", SqlDbType.UniqueIdentifier).Value = batchId;

                var tvp = command.Parameters.AddWithValue("@Cells", cellDataTable);
                tvp.SqlDbType = SqlDbType.Structured;
                tvp.TypeName = "dbo.CashFlowCellSaveType";

                await connection.OpenAsync();
                await using var reader = await command.ExecuteReaderAsync();

                int rowsModified = 0;
                if (await reader.ReadAsync())
                {
                    rowsModified = reader.GetInt32(reader.GetOrdinal("RowsModified"));
                }

                return Ok(new SaveBatchResponse
                {
                    Success = true,
                    BatchId = batchId,
                    RowsModified = rowsModified,
                    Message = rowsModified > 0
                        ? $"Successfully persisted {rowsModified} cell change(s)."
                        : "No changes detected. Submitted values matched existing records."
                });
            }
            catch (SqlException ex)
            {
                // Concurrency conflicts
                if (ex.Number == 50001 || ex.Number == 50002)
                {
                    return Conflict(new { success = false, error = ex.Message, code = ex.Number });
                }

                // Business validation errors
                if (ex.Number >= 50000 && ex.Number <= 50010)
                {
                    return BadRequest(new { success = false, error = ex.Message, code = ex.Number });
                }

                return StatusCode(500, new { success = false, error = $"Database error during batch save: {ex.Message}" });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { success = false, error = $"Unexpected error during batch save: {ex.Message}" });
            }
        }


        [HttpGet("audit")]
        [Authorize(Roles = "SuperAdministrator,Administrator,TreasuryManager,Auditor")]
        [RequireModule("Audit History")]
        public async Task<IActionResult> GetAuditHistory(
            [FromQuery] int financialYearId = 1,
            [FromQuery] string? prNumber = null,
            [FromQuery] DateTime? fromDate = null,
            [FromQuery] DateTime? toDate = null,
            [FromQuery] int? categoryId = null,
            [FromQuery] string? valueType = null,
            [FromQuery] int pageNumber = 1,
            [FromQuery] int pageSize = 50)
        {
            if (financialYearId <= 0)
                return BadRequest("Financial year ID must be greater than zero.");

            if (fromDate.HasValue && toDate.HasValue && fromDate.Value.Date > toDate.Value.Date)
                return BadRequest("From date must be on or before to date.");

            if (!string.IsNullOrWhiteSpace(valueType) && valueType != "Actual" && valueType != "Projected")
                return BadRequest("Value type filter must be Actual or Projected.");

            if (pageNumber < 1) pageNumber = 1;
            if (pageSize < 1 || pageSize > 200) pageSize = 50;

            try
            {
                await using var connection = CreateConnection();
                await using var command = new SqlCommand("dbo.usp_CashFlow_GetAuditHistory", connection)
                {
                    CommandType = CommandType.StoredProcedure
                };

                command.Parameters.Add("@FinancialYearId", SqlDbType.Int).Value = financialYearId;
                command.Parameters.Add("@PrNumber", SqlDbType.NVarChar, 100).Value =
                    string.IsNullOrWhiteSpace(prNumber) ? DBNull.Value : prNumber.Trim();
                command.Parameters.Add("@FromDate", SqlDbType.Date).Value =
                    fromDate.HasValue ? fromDate.Value.Date : DBNull.Value;
                command.Parameters.Add("@ToDate", SqlDbType.Date).Value =
                    toDate.HasValue ? toDate.Value.Date : DBNull.Value;
                command.Parameters.Add("@CategoryId", SqlDbType.Int).Value =
                    categoryId.HasValue && categoryId.Value > 0 ? categoryId.Value : DBNull.Value;
                command.Parameters.Add("@ValueType", SqlDbType.VarChar, 12).Value =
                    string.IsNullOrWhiteSpace(valueType) ? DBNull.Value : valueType.Trim();
                command.Parameters.Add("@PageNumber", SqlDbType.Int).Value = pageNumber;
                command.Parameters.Add("@PageSize", SqlDbType.Int).Value = pageSize;

                await connection.OpenAsync();
                await using var reader = await command.ExecuteReaderAsync();

                // 1. First result set: Total Count
                int totalCount = 0;
                if (await reader.ReadAsync())
                {
                    totalCount = reader.GetInt32(reader.GetOrdinal("TotalCount"));
                }

                // 2. Second result set: Paged items
                var items = new List<AuditHistoryItem>();
                if (await reader.NextResultAsync())
                {
                    while (await reader.ReadAsync())
                    {
                        items.Add(new AuditHistoryItem
                        {
                            AuditLogId = reader.GetInt64(reader.GetOrdinal("AuditLogId")),
                            BatchId = reader.GetGuid(reader.GetOrdinal("BatchId")),
                            FinancialYearId = reader.GetInt32(reader.GetOrdinal("FinancialYearId")),
                            CategoryId = reader.GetInt32(reader.GetOrdinal("CategoryId")),
                            CategoryName = reader.GetString(reader.GetOrdinal("CategoryName")),
                            SectionName = reader.GetString(reader.GetOrdinal("SectionName")),
                            EntryDate = reader.GetDateTime(reader.GetOrdinal("EntryDate")),
                            ValueType = reader.GetString(reader.GetOrdinal("ValueType")),
                            OldAmount = reader.IsDBNull(reader.GetOrdinal("OldAmount")) ? null : reader.GetDecimal(reader.GetOrdinal("OldAmount")),
                            NewAmount = reader.IsDBNull(reader.GetOrdinal("NewAmount")) ? null : reader.GetDecimal(reader.GetOrdinal("NewAmount")),
                            PrNumber = reader.GetString(reader.GetOrdinal("PrNumber")),
                            Remark = reader.IsDBNull(reader.GetOrdinal("Remark")) ? string.Empty : reader.GetString(reader.GetOrdinal("Remark")),
                            ModifiedByUserId = reader.GetString(reader.GetOrdinal("ModifiedByUserId")),
                            ModifiedByEmail = reader.GetString(reader.GetOrdinal("ModifiedByEmail")),
                            ModifiedAtUtc = reader.GetDateTime(reader.GetOrdinal("ModifiedAtUtc"))
                        });
                    }
                }

                return Ok(new AuditHistoryResponse
                {
                    TotalCount = totalCount,
                    PageNumber = pageNumber,
                    PageSize = pageSize,
                    Items = items
                });
            }
            catch (SqlException ex)
            {
                if (ex.Number >= 50000 && ex.Number <= 50010)
                {
                    return BadRequest(new { success = false, error = ex.Message });
                }
                return StatusCode(500, new { success = false, error = $"Database error: {ex.Message}" });
            }
        }
    }
}