namespace DotNetMvcTest.Models;

/// <summary>
/// Configuration parameters for the Cash Flow and Borrowing Calculation Engine.
/// Values default to Financial Year 2026–27 verified parameters from reference workbook.
/// </summary>
public class CashFlowEngineConfig
{
    public int FinancialYearId { get; set; } = 1;
    public string FinancialYearName { get; set; } = "2026-2027";
    public DateTime StartDate { get; set; } = new(2026, 4, 1);
    public DateTime EndDate { get; set; } = new(2027, 3, 31);

    /// <summary>
    /// </summary>
    public decimal BaseOpeningBalance { get; set; } = 33.5510m;

    /// <summary>
    /// Ind AS Net Worth divisor for Borrowings-to-Networth ratio (Row 89).
    /// Verified Excel reference: 'LOAN POSITION'!$S$36 = 11811.66 Cr.
    /// </summary>
    public decimal IndAsNetWorth { get; set; } = 11811.66m;

    /// <summary>
    /// SBI consortium sanctioned working capital limit divisor for Row 91/99 ratio.
    /// Verified Excel reference: 3000.00 Cr.
    /// </summary>
    public decimal SbiSanctionLimit { get; set; } = 3000.00m;

    /// <summary>
    /// Base borrowing opening balances as of Day 0 (31-Mar-2026) for rolling recurrence formulas.
    /// Verified from reference workbook CASH FLOW Row 72..86 at Column D.
    /// </summary>
    public Dictionary<int, decimal> BaseBorrowingBalances { get; set; } = new()
    {
        { 72, 0.0000m },
        { 73, 0.001284m },               // Row 73 (Short term Re Loans - SBI)
        { 74, 0.0000m },                 // Row 74 (Commercial paper - SBI)
        { 76, 1609.9682m },              // Row 76 (Short term Re Loans - Others)
        { 77, 0.0000m },                 // Row 77 (Commercial paper - Others)
        { 81, 0.0000m },                 // Row 81 (Short term FC - SBI)
        { 82, 0.0000m },                 // Row 82 (Short term FC - Others)
        { 85, 764.3720m },               // Row 85 (Long Term Rupee Borrowings)
        { 86, 0.0000m },                 // Row 86 (Long Term FC Borrowings)
        { 94, 0.0000m },                 // Category 94 (TREPS Borrowing)
        { 95, 0.0000m }                  // Category 95 (HDFC TAX CARD Borrowing)
    };
}

/// <summary>
/// DTO representing a cash flow cell in the calculation engine and grid response.
/// </summary>
public class CashFlowGridCellDto
{
    public int CategoryId { get; set; }
    public string CategoryName { get; set; } = string.Empty;
    public string SectionName { get; set; } = string.Empty;
    public int DisplayOrder { get; set; }
    public int? SerialNumber { get; set; }
    public string RowType { get; set; } = "Detail";
    public DateTime EntryDate { get; set; }
    public string ValueType { get; set; } = "Actual";
    public decimal? Amount { get; set; }
    public string? RowVersion { get; set; }
    public bool IsCalculated { get; set; }
    public bool IsEditable { get; set; }
}

/// <summary>
/// Static metadata and ID constants for Cash Flow statement categories.
/// </summary>
public static class CashFlowCategoryConstants
{
    // Synthetic Calculated Row Identifiers (guaranteed non-colliding)
    public const int OpeningBalanceId = 20;
    public const int TotalInflowId = 42;
    public const int TotalOutflowId = 70;
    public const int ClosingBalanceId = 71;
    public const int CashCreditSbiId = 72;
    public const int WcdlExclTrepsId = 98;
    public const int SbiQuarterlyRatioId = 99;

    // Detail Inflows (Editable)
    public static readonly HashSet<int> InflowDetailCategoryIds = new()
    {
        26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 90, 91
    };

    // Detail Outflows (Editable)
    public static readonly HashSet<int> OutflowDetailCategoryIds = new()
    {
        46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 92, 93
    };

    // All Editable Detail Categories
    public static readonly HashSet<int> EditableDetailCategoryIds = new(
        InflowDetailCategoryIds.Concat(OutflowDetailCategoryIds)
    );

    // Calculated / Non-Editable Category IDs
    public static readonly HashSet<int> CalculatedCategoryIds = new()
    {
        20, 42, 70, 71, 72, 73, 74, 75, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 98, 99
    };

    /// <summary>
    /// Canonical continuous SerialNumber dictionary for CashFlow categories under Scheme DETAIL_ONLY (1..55).
    /// Continuous sequence across:
    /// Inflow (1..18): Categories 26..41, 90, 91
    /// Outflow (19..44): Categories 46..69, 92, 93
    /// Borrowing (45..55): Categories 72, 73, 74, 76, 77, 94, 95, 81, 82, 85, 86
    /// Subtotals, totals, opening balance, closing balance and ratios return null.
    /// </summary>
    public static readonly IReadOnlyDictionary<int, int> CanonicalSerialNumbers = new Dictionary<int, int>
    {
        // Inflow Detail (1..18)
        [26] = 1,
        [27] = 2,
        [28] = 3,
        [29] = 4,
        [30] = 5,
        [31] = 6,
        [32] = 7,
        [33] = 8,
        [34] = 9,
        [35] = 10,
        [90] = 11,
        [91] = 12,
        [36] = 13,
        [37] = 14,
        [38] = 15,
        [39] = 16,
        [40] = 17,
        [41] = 18,

        // Outflow Detail (19..44)
        [46] = 19,
        [47] = 20,
        [48] = 21,
        [49] = 22,
        [50] = 23,
        [51] = 24,
        [52] = 25,
        [53] = 26,
        [54] = 27,
        [55] = 28,
        [56] = 29,
        [57] = 30,
        [92] = 31,
        [93] = 32,
        [58] = 33,
        [59] = 34,
        [60] = 35,
        [61] = 36,
        [62] = 37,
        [63] = 38,
        [64] = 39,
        [65] = 40,
        [66] = 41,
        [67] = 42,
        [68] = 43,
        [69] = 44,

        // Borrowing Detail (45..55)
        [72] = 45,
        [73] = 46,
        [74] = 47,
        [76] = 48,
        [77] = 49,
        [94] = 50,
        [95] = 51,
        [81] = 52,
        [82] = 53,
        [85] = 54,
        [86] = 55
    };

    public static int? GetCanonicalSerialNumber(int categoryId)
    {
        return CanonicalSerialNumbers.TryGetValue(categoryId, out var sno) ? sno : null;
    }
}
