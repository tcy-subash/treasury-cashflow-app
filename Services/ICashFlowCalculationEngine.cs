using DotNetMvcTest.Models;

namespace DotNetMvcTest.Services;

public interface ICashFlowCalculationEngine
{
    CashFlowEngineConfig GetDefaultConfig(int financialYearId = 1);

    /// <summary>
    /// Executes the full chronological cash flow and borrowing calculation engine.
    /// Ingests raw persisted detail rows, runs historical timeline calculations from FY Start Date up to toDate,
    /// and returns the complete calculated statement grid filtered to [fromDate, toDate].
    /// </summary>
    List<Dictionary<string, object?>> CalculateStatementGrid(
        IEnumerable<Dictionary<string, object?>> rawDbRows,
        DateTime fromDate,
        DateTime toDate,
        CashFlowEngineConfig? config = null);

    /// <summary>
    /// Validates an incoming SaveBatch submission ensuring that only editable Detail rows are submitted,
    /// rejecting any attempt to persist calculated, summary, or ratio rows.
    /// </summary>
    (bool IsValid, string? ErrorMessage) ValidateSaveBatchSubmission(SaveBatchRequest request);
}

