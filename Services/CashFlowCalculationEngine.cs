using DotNetMvcTest.Models;

namespace DotNetMvcTest.Services;

public class CashFlowCalculationEngine : ICashFlowCalculationEngine
{
    public CashFlowEngineConfig GetDefaultConfig(int financialYearId = 1)
    {
        return new CashFlowEngineConfig
        {
            FinancialYearId = financialYearId,
            FinancialYearName = "2026-2027",
            StartDate = new DateTime(2026, 4, 1),
            EndDate = new DateTime(2027, 3, 31),
            BaseOpeningBalance = 0m,
            IndAsNetWorth = 11811.66m,
            SbiSanctionLimit = 3000.00m
        };
    }

    public (bool IsValid, string? ErrorMessage) ValidateSaveBatchSubmission(SaveBatchRequest request)
    {
        if (request?.Cells == null || request.Cells.Count == 0)
        {
            return (false, "Submission batch must contain at least one cell change.");
        }

        foreach (var cell in request.Cells)
        {
            if (!string.Equals(cell.ValueType, "Actual", StringComparison.OrdinalIgnoreCase))
            {
                return (false, "Actual entry endpoint accepts only Actual values. Projected values must be managed via FinTeamProjectedMaster.");
            }

            // Reject any calculated, subtotal, or summary rows
            if (CashFlowCategoryConstants.CalculatedCategoryIds.Contains(cell.CategoryId))
            {
                return (false, $"Category ID {cell.CategoryId} is a calculated or summary metric and cannot be manually modified or persisted.");
            }

            // Ensure submitted cells belong strictly to eligible detail categories
            if (!CashFlowCategoryConstants.EditableDetailCategoryIds.Contains(cell.CategoryId))
            {
                return (false, $"Category ID {cell.CategoryId} is not an authorized editable detail category.");
            }

            if (cell.EntryDate.Date < new DateTime(2026, 4, 1) || cell.EntryDate.Date > new DateTime(2027, 3, 31))
            {
                return (false, $"Entry date {cell.EntryDate:yyyy-MM-dd} falls outside the active financial year (01-Apr-2026 to 31-Mar-2027).");
            }
        }

        return (true, null);
    }

    public List<Dictionary<string, object?>> CalculateStatementGrid(
        IEnumerable<Dictionary<string, object?>> rawDbRows,
        DateTime fromDate,
        DateTime toDate,
        CashFlowEngineConfig? config = null)
    {
        config ??= GetDefaultConfig();

        var requestedFrom = fromDate.Date;
        var requestedTo = toDate.Date;
        var fyStart = config.StartDate.Date;

        // Ensure calculations run chronologically from FY start up to requested toDate
        var calcStart = (requestedFrom < fyStart) ? requestedFrom : fyStart;
        var calcEnd = (requestedTo > config.EndDate.Date) ? requestedTo : requestedTo;

        var allCalcDates = new List<DateTime>();
        for (var d = calcStart; d <= calcEnd; d = d.AddDays(1))
        {
            allCalcDates.Add(d);
        }

        // 1. Ingest raw database rows into in-memory cell lookups
        // Key: (CategoryId, EntryDate, ValueType) -> { Amount, RowVersion }
        var rawCellMap = new Dictionary<(int CategoryId, DateTime EntryDate, string ValueType), (decimal? Amount, string? RowVersion)>();
        var categoryMetadataMap = new Dictionary<int, (string CategoryName, string SectionName, int DisplayOrder, string RowType, int? SerialNumber)>();
        var distinctValueTypes = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "Actual" };

        foreach (var row in rawDbRows)
        {
            if (!row.TryGetValue("CategoryId", out var catIdObj) || catIdObj == null || catIdObj == DBNull.Value)
            {
                continue;
            }

            var catId = Convert.ToInt32(catIdObj);
            var catName = Convert.ToString(row.GetValueOrDefault("CategoryName")) ?? "";
            var secName = Convert.ToString(row.GetValueOrDefault("SectionName")) ?? "";
            var dispOrder = row.TryGetValue("DisplayOrder", out var doObj) && doObj != null && doObj != DBNull.Value ? Convert.ToInt32(doObj) : 100;
            var rType = Convert.ToString(row.GetValueOrDefault("RowType")) ?? "Detail";

            int? serialNo = null;
            if (row.TryGetValue("SerialNumber", out var snoObj) && snoObj != null && snoObj != DBNull.Value)
            {
                serialNo = Convert.ToInt32(snoObj);
            }

            // Cache category metadata from database projection
            if (!categoryMetadataMap.ContainsKey(catId) || !string.IsNullOrWhiteSpace(catName))
            {
                categoryMetadataMap[catId] = (catName, secName, dispOrder, rType, serialNo);
            }

            var vt = Convert.ToString(row.GetValueOrDefault("ValueType")) ?? "Actual";
            if (string.IsNullOrWhiteSpace(vt)) vt = "Actual";
            distinctValueTypes.Add(vt);

            var entryDate = ExtractEntryDate(row.GetValueOrDefault("EntryDate"));
            if (!entryDate.HasValue)
            {
                // Row has no date associated (e.g. from LEFT JOIN on unpopulated category)
                continue;
            }

            decimal? amt = null;
            if (row.TryGetValue("Amount", out var amtObj) && amtObj != null && amtObj != DBNull.Value)
            {
                amt = Convert.ToDecimal(amtObj);
            }

            string? rv = null;
            if (row.TryGetValue("RowVersion", out var rvObj) && rvObj != null && rvObj != DBNull.Value)
            {
                rv = rvObj is byte[] b ? Convert.ToBase64String(b) : Convert.ToString(rvObj);
            }

            rawCellMap[(catId, entryDate.Value, vt)] = (amt, rv);
        }

        var results = new List<Dictionary<string, object?>>();

        // 2. Process each value type (Actual, Projected) independently across the timeline
        foreach (var valueType in distinctValueTypes)
        {
            // State tracking across chronological timeline
            decimal? previousDayClosing = null;

            // Rolling debt balances
            var rollingDebt = new Dictionary<int, decimal>(config.BaseBorrowingBalances);

            // Quarterly accumulation for Row 99 SBI Utilization Ratio
            // Key: QuarterStartDate -> (CountOfDays, SumOfRow75)
            var quarterStats = new Dictionary<DateTime, (int DayCount, decimal Row75Sum)>();

            foreach (var currentDate in allCalcDates)
            {
                var isWithinRequestedWindow = (currentDate >= requestedFrom && currentDate <= requestedTo);

                // Helper to get detail amount from rawCellMap
                decimal GetDetailAmount(int cId)
                {
                    if (rawCellMap.TryGetValue((cId, currentDate, valueType), out var item) && item.Amount.HasValue)
                    {
                        return item.Amount.Value;
                    }
                    return 0.0m;
                }

                // Helper to emit a cell dictionary
                void EmitCell(int cId, string cName, string secName, int order, string rType, decimal? amount, string? rowVer = null, bool isCalculated = false, int? serialNo = null)
                {
                    if (!isWithinRequestedWindow) return;

                    if (!serialNo.HasValue && categoryMetadataMap.TryGetValue(cId, out var meta) && meta.SerialNumber.HasValue)
                    {
                        serialNo = meta.SerialNumber;
                    }

                    if (!serialNo.HasValue)
                    {
                        serialNo = CashFlowCategoryConstants.GetCanonicalSerialNumber(cId);
                    }

                    results.Add(new Dictionary<string, object?>
                    {
                        ["CategoryId"] = cId,
                        ["CategoryName"] = cName,
                        ["SectionName"] = secName,
                        ["DisplayOrder"] = order,
                        ["SerialNumber"] = serialNo,
                        ["RowType"] = rType,
                        ["EntryDate"] = currentDate,
                        ["ValueType"] = valueType,
                        ["Amount"] = amount,
                        ["RowVersion"] = rowVer,
                        ["IsCalculated"] = isCalculated
                    });
                }

                // -------------------------------------------------------------
                // A. Emit Inflow Detail Rows
                // -------------------------------------------------------------
                decimal dailyTotalInflow = 0.0m;
                foreach (var catId in CashFlowCategoryConstants.InflowDetailCategoryIds)
                {
                    var amt = GetDetailAmount(catId);
                    dailyTotalInflow += amt;

                    rawCellMap.TryGetValue((catId, currentDate, valueType), out var cellData);
                    categoryMetadataMap.TryGetValue(catId, out var meta);
                    var catName = !string.IsNullOrWhiteSpace(meta.CategoryName) ? meta.CategoryName : GetCategoryName(catId);
                    var dispOrder = meta.DisplayOrder > 0 ? meta.DisplayOrder : catId;

                    EmitCell(catId, catName, "Inflow", dispOrder, "Detail", amt, cellData.RowVersion, isCalculated: false);
                }

                // -------------------------------------------------------------
                // B. Emit Row 42: Total Cash Inflow
                // -------------------------------------------------------------
                EmitCell(42, "Total Cash Inflow", "Inflow", 999, "Total", dailyTotalInflow, isCalculated: true);

                // -------------------------------------------------------------
                // C. Emit Outflow Detail Rows (including Row 59 CP Repay)
                // -------------------------------------------------------------
                decimal dailyTotalOutflow = 0.0m;
                foreach (var catId in CashFlowCategoryConstants.OutflowDetailCategoryIds)
                {
                    var amt = GetDetailAmount(catId);
                    dailyTotalOutflow += amt;

                    rawCellMap.TryGetValue((catId, currentDate, valueType), out var cellData);
                    categoryMetadataMap.TryGetValue(catId, out var meta);
                    var catName = !string.IsNullOrWhiteSpace(meta.CategoryName) ? meta.CategoryName : GetCategoryName(catId);
                    var dispOrder = meta.DisplayOrder > 0 ? meta.DisplayOrder : catId;

                    EmitCell(catId, catName, "Outflow", dispOrder, "Detail", amt, cellData.RowVersion, isCalculated: false);
                }

                // -------------------------------------------------------------
                // D. Emit Row 70: Total Cash Outflow
                // -------------------------------------------------------------
                EmitCell(70, "Total Cash Outflow", "Outflow", 999, "Total", dailyTotalOutflow, isCalculated: true);

                // -------------------------------------------------------------
                // E. Row 20: OPENING BALANCE
                // Day 1 (01-Apr): BaseOpeningBalance (33.5510 Cr).
                // Subsequent days: Previous day's Closing Balance (negative carryover preserved).
                // -------------------------------------------------------------
                decimal dailyOpeningBalance;
                if (!previousDayClosing.HasValue)
                {
                    dailyOpeningBalance = config.BaseOpeningBalance;
                }
                else
                {
                    dailyOpeningBalance = previousDayClosing.Value;
                }

                EmitCell(20, "OPENING BALANCE", "Inflow", 1, "Opening", dailyOpeningBalance, isCalculated: true);

                // -------------------------------------------------------------
                // F. Row 71: CLOSING BALANCE
                // Opening Balance + Total Inflow - Total Outflow
                // -------------------------------------------------------------
                var dailyClosingBalance = dailyOpeningBalance + dailyTotalInflow - dailyTotalOutflow;
                EmitCell(71, "CLOSING BALANCE", "Borrowing", 1, "Closing", dailyClosingBalance, isCalculated: true);

                // Update previous day closing state for next iteration
                previousDayClosing = dailyClosingBalance;

                // -------------------------------------------------------------
                // G. Row 72: CASH CREDIT - SBI
                // If Closing Balance < 0, return -ClosingBalance; otherwise 0.
                // Never offsets closing balance or inflow.
                // -------------------------------------------------------------
                var dailyCashCreditSbi = (dailyClosingBalance < 0.0m) ? -dailyClosingBalance : 0.0m;
                EmitCell(72, "CASH CREDIT - SBI", "Borrowing", 10, "Detail", dailyCashCreditSbi, isCalculated: true);

                // -------------------------------------------------------------
                // H. Borrowing Recurrence Calculations (Rows 73, 74, 76, 77, 81, 82, 85, 86)
                // -------------------------------------------------------------
                // Row 73 (Short term Re Loans - SBI): Prev + Inflow(31) - Repay(56) + CC_as_WCL(32)
                var prev73 = rollingDebt.GetValueOrDefault(73, 0.0m);
                var row73 = prev73 + GetDetailAmount(31) - GetDetailAmount(56) + GetDetailAmount(32);
                rollingDebt[73] = row73;
                EmitCell(73, "Short term Re Loans - SBI", "Borrowing", 20, "Detail", row73, isCalculated: true);

                // Row 74 (Commercial paper - SBI): Prev + Inflow(37) - Repay(60)
                var prev74 = rollingDebt.GetValueOrDefault(74, 0.0m);
                var row74 = prev74 + GetDetailAmount(37) - GetDetailAmount(60);
                rollingDebt[74] = row74;
                EmitCell(74, "Commercial paper - SBI", "Borrowing", 30, "Detail", row74, isCalculated: true);

                // Row 75 (Total SBI Utilization): Row 72 + Row 73 + Row 74
                var row75 = dailyCashCreditSbi + row73 + row74;
                EmitCell(75, "Total SBI Utilization", "Borrowing", 40, "Subtotal", row75, isCalculated: true);

                // Row 76 (Short term Re Loans - Others): Prev + Inflow(33) - Repay(57) - Prepay(58)
                var prev76 = rollingDebt.GetValueOrDefault(76, 0.0m);
                var row76 = prev76 + GetDetailAmount(33) - GetDetailAmount(57) - GetDetailAmount(58);
                rollingDebt[76] = row76;
                EmitCell(76, "Short term Re Loans - Others", "Borrowing", 50, "Detail", row76, isCalculated: true);

                // Row 77 (Commercial paper - Others): Prev + Inflow(36) - Repay(59)
                var prev77 = rollingDebt.GetValueOrDefault(77, 0.0m);
                var row77 = prev77 + GetDetailAmount(36) - GetDetailAmount(59);
                rollingDebt[77] = row77;
                EmitCell(77, "Commercial paper - Others", "Borrowing", 60, "Detail", row77, isCalculated: true);

                // Dynamic Categories 94 (TREPS) and 95 (HDFC TAX CARD) under Borrowing
                var prev94 = rollingDebt.GetValueOrDefault(94, 0.0m);
                var row94 = prev94 + GetDetailAmount(90) - GetDetailAmount(92);
                rollingDebt[94] = row94;
                EmitCell(94, "TREPS", "Borrowing", 63, "Detail", row94, isCalculated: true);

                var prev95 = rollingDebt.GetValueOrDefault(95, 0.0m);
                var row95 = prev95 + GetDetailAmount(91) - GetDetailAmount(93);
                rollingDebt[95] = row95;
                EmitCell(95, "HDFC TAX CARD", "Borrowing", 66, "Detail", row95, isCalculated: true);

                // Row 78 (Total Rupee Others): Row 76 + Row 77
                var row78 = row76 + row77;
                EmitCell(78, "Total Rupee Others", "Borrowing", 70, "Subtotal", row78, isCalculated: true);

                // Row 79 (Total Commercial paper Limit utilized): Row 74 + Row 77
                var row79 = row74 + row77;
                EmitCell(79, "Total Commercial paper Limit utilized", "Borrowing", 80, "Subtotal", row79, isCalculated: true);

                // Row 80 (Total Short Term Rupee Borrowings): Row 75 + Row 78
                var row80 = row75 + row78;
                EmitCell(80, "Total Short Term Rupee Borrowings", "Borrowing", 90, "Subtotal", row80, isCalculated: true);

                // Row 81 (Short term FC - SBI): Prev + Inflow(34) - Repay(61)
                var prev81 = rollingDebt.GetValueOrDefault(81, 0.0m);
                var row81 = prev81 + GetDetailAmount(34) - GetDetailAmount(61);
                rollingDebt[81] = row81;
                EmitCell(81, "Short term FC - SBI", "Borrowing", 100, "Detail", row81, isCalculated: true);

                // Row 82 (Short term FC - Others): Prev + Inflow(35) - Repay(62)
                var prev82 = rollingDebt.GetValueOrDefault(82, 0.0m);
                var row82 = prev82 + GetDetailAmount(35) - GetDetailAmount(62);
                rollingDebt[82] = row82;
                EmitCell(82, "Short term FC - Others", "Borrowing", 110, "Detail", row82, isCalculated: true);

                // Row 83 (Total Short Term FC Borrowings): Row 81 + Row 82
                var row83 = row81 + row82;
                EmitCell(83, "Total Short Term FC Borrowings", "Borrowing", 120, "Subtotal", row83, isCalculated: true);

                // Row 84 (Total Short Term Borrowings): Row 80 + Row 83
                var row84 = row80 + row83;
                EmitCell(84, "Total Short Term Borrowings", "Borrowing", 130, "Subtotal", row84, isCalculated: true);

                // Row 85 (Long Term Rupee Borrowings): Prev + Inflow(38) - Repay(53)
                var prev85 = rollingDebt.GetValueOrDefault(85, 0.0m);
                var row85 = prev85 + GetDetailAmount(38) - GetDetailAmount(53);
                rollingDebt[85] = row85;
                EmitCell(85, "Long Term Rupee Borrowings", "Borrowing", 140, "Detail", row85, isCalculated: true);

                // Row 86 (Long Term FC Borrowings): Prev + Inflow(39) - Repay(54)
                var prev86 = rollingDebt.GetValueOrDefault(86, 0.0m);
                var row86 = prev86 + GetDetailAmount(39) - GetDetailAmount(54);
                rollingDebt[86] = row86;
                EmitCell(86, "Long Term FC Borrowings", "Borrowing", 150, "Detail", row86, isCalculated: true);

                // Row 87 (Total Long Term Borrowings): Row 85 + Row 86
                var row87 = row85 + row86;
                EmitCell(87, "Total Long Term Borrowings", "Borrowing", 160, "Subtotal", row87, isCalculated: true);

                // Row 88 (Total Borrowings Gross): Row 84 + Row 87
                var row88 = row84 + row87;
                EmitCell(88, "Total Borrowings (Gross)", "Borrowing", 990, "Total", row88, isCalculated: true);

                // Row 89: Borrowings to Networth: Row 88 / config.IndAsNetWorth (11811.66 Cr)
                var row89 = (config.IndAsNetWorth > 0.0m) ? Math.Round(row88 / config.IndAsNetWorth, 6) : 0.0m;
                EmitCell(89, "Borrowings to Networth", "Borrowing", 995, "Ratio", row89, isCalculated: true);

                // Row 98: Short Term Borrowing - WCDL exl TREPS
                // Rule 6: Do not implement guessed formula; mark clearly as pending confirmation (null amount)
                EmitCell(98, "Short Term Borrowing - WCDL exl TREPS", "Borrowing", 996, "Subtotal", null, isCalculated: true);

                // -------------------------------------------------------------
                // I. Row 99: SBI UTILISATION FOR THE QUARTER AS ON DATE
                // Average of Row 75 from current quarter start to date / config.SbiSanctionLimit (3000 Cr)
                // -------------------------------------------------------------
                var qtrStart = GetQuarterStartDate(currentDate);
                if (!quarterStats.ContainsKey(qtrStart))
                {
                    quarterStats[qtrStart] = (0, 0.0m);
                }

                var (curDays, curSum) = quarterStats[qtrStart];
                curDays += 1;
                curSum += row75;
                quarterStats[qtrStart] = (curDays, curSum);

                var qtrAvg = curSum / curDays;
                var row99 = (config.SbiSanctionLimit > 0.0m) ? Math.Round(qtrAvg / config.SbiSanctionLimit, 8) : 0.0m;
                EmitCell(99, "SBI UTILISATION FOR THE QUARTER AS ON DATE", "Borrowing", 997, "Ratio", row99, isCalculated: true);
            }
        }

        // Return ordered by SectionName, DisplayOrder, CategoryId, EntryDate
        return results
            .OrderBy(r => GetSectionSortOrder(Convert.ToString(r["SectionName"])))
            .ThenBy(r => Convert.ToInt32(r["DisplayOrder"]))
            .ThenBy(r => Convert.ToInt32(r["CategoryId"]))
            .ThenBy(r => Convert.ToDateTime(r["EntryDate"]))
            .ToList();
    }

    private static DateTime GetQuarterStartDate(DateTime date)
    {
        var y = date.Year;
        // Q1: Apr 1 - Jun 30
        if (date.Month >= 4 && date.Month <= 6) return new DateTime(y, 4, 1);
        // Q2: Jul 1 - Sep 30
        if (date.Month >= 7 && date.Month <= 9) return new DateTime(y, 7, 1);
        // Q3: Oct 1 - Dec 31
        if (date.Month >= 10 && date.Month <= 12) return new DateTime(y, 10, 1);
        // Q4: Jan 1 - Mar 31
        return new DateTime(y, 1, 1);
    }

    private static int GetSectionSortOrder(string? section) => section switch
    {
        "Inflow" => 1,
        "Outflow" => 2,
        "Borrowing" => 3,
        _ => 4
    };

    private static string GetCategoryName(int categoryId) => categoryId switch
    {
        20 => "OPENING BALANCE",
        26 => "SALES - MANALI",
        27 => "OTHER RECEIPTS",
        28 => "SALES - Terminal & Other OMCs",
        29 => "EXCISE DUTY",
        30 => "SALES TAX / GST",
        31 => "SHORT TERM LOAN -SBI",
        32 => "SHORT TERM LOAN -CC as WCL",
        33 => "SHORT TERM LOAN - Others",
        34 => "SHORT TERM FC - SBI",
        35 => "SHORT TERM FC - Others",
        36 => "COMMERCIAL PAPER",
        37 => "COMMERCIAL PAPER- SBI",
        38 => "LONG TERM- RUPEE",
        39 => "LONG TERM- FC",
        40 => "INVESTMENT MATURITY - Income",
        41 => "INVESTMENT MATURITY - Principal",
        42 => "Total Cash Inflow",
        46 => "CRUDE - IOC",
        47 => "CRUDE - ONGC / OTHERS",
        48 => "CRUDE - CBR",
        49 => "CUST. DUTY / WHARFAGE / FREIGHT",
        50 => "EXCISE DUTY",
        51 => "SALES TAX / GST (Incl TDS)",
        52 => "PROJECT - PLAN & NON PLAN",
        53 => "LONG TERM RUPEE LOANS",
        54 => "LONG TERM FC LOANS",
        55 => "INTEREST - OIDB / OTHER LT LOANS",
        56 => "SHORT TERM LOAN - SBI REPAY",
        57 => "SHORT TERM LOAN-Others REPAY",
        58 => "SHORT TERM LOAN - PREPAYMENT",
        59 => "COMMERCIAL PAPER REPAY",
        60 => "COMMERCIAL PAPER REPAY - SBI",
        61 => "FOREIGN CURRENCY LOAN REPAY- SBI",
        62 => "FOREIGN CURRENCY LOAN REPAY - Others",
        63 => "INCOME TAX",
        64 => "Payroll & Off cycle",
        65 => "PUR.CONT.MISC",
        66 => "INVESTMENTS",
        67 => "INTEREST",
        68 => "DIVIDEND - EQUITY",
        69 => "DIVIDEND - PREFERENCE",
        70 => "Total Cash Outflow",
        71 => "CLOSING BALANCE",
        72 => "CASH CREDIT - SBI",
        73 => "Short term Re Loans - SBI",
        74 => "Commercial paper - SBI",
        75 => "Total SBI Utilization",
        76 => "Short term Re Loans - Others",
        77 => "Commercial paper - Others",
        78 => "Total Rupee Others",
        79 => "Total Commercial paper Limit utilized",
        80 => "Total Short Term Rupee Borrowings",
        81 => "Short term FC - SBI",
        82 => "Short term FC - Others",
        83 => "Total Short Term FC Borrowings",
        84 => "Total Short Term Borrowings",
        85 => "Long Term Rupee Borrowings",
        86 => "Long Term FC Borrowings",
        87 => "Total Long Term Borrowings",
        88 => "Total Borrowings (Gross)",
        89 => "Borrowings to Networth",
        90 => "TREPS",
        91 => "HDFC TAX CARD",
        92 => "TREPS",
        93 => "HDFC TAX CARD",
        94 => "TREPS",
        95 => "HDFC TAX CARD",
        98 => "Short Term Borrowing - WCDL exl TREPS",
        99 => "SBI UTILISATION FOR THE QUARTER AS ON DATE",
        _ => $"Category {categoryId}"
    };

    private static DateTime? ExtractEntryDate(object? edObj)
    {
        if (edObj == null || edObj == DBNull.Value)
        {
            return null;
        }

        if (edObj is DateTime dt)
        {
            return dt.Date;
        }

        if (edObj is DateOnly dOnly)
        {
            return dOnly.ToDateTime(TimeOnly.MinValue);
        }

        var str = Convert.ToString(edObj)?.Trim();
        if (string.IsNullOrWhiteSpace(str))
        {
            return null;
        }

        var formats = new[]
        {
            "yyyy-MM-dd",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-ddTHH:mm:ss",
            "yyyy-MM-ddTHH:mm:ss.fff",
            "dd-MM-yyyy",
            "MM/dd/yyyy",
            "dd/MM/yyyy"
        };

        if (DateTime.TryParseExact(str, formats, System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.None, out var parsedExact))
        {
            return parsedExact.Date;
        }

        if (DateTime.TryParse(str, System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.None, out var parsedGeneral))
        {
            return parsedGeneral.Date;
        }

        return null;
    }
}

