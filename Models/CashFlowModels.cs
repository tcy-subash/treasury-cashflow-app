using System.ComponentModel.DataAnnotations;

namespace DotNetMvcTest.Models
{
    public class SaveBatchRequest
    {
        [Required]
        [Range(1, int.MaxValue, ErrorMessage = "FinancialYearId must be positive.")]
        public int FinancialYearId { get; set; } = 1;

        // PrNumber is ignored from request body; server always uses authenticated user's PR from claims.
        [StringLength(100, ErrorMessage = "PR number cannot exceed 100 characters.")]
        public string? PrNumber { get; set; }

        // Remark is optional — allow null or empty.
        [StringLength(1000, ErrorMessage = "Remark cannot exceed 1000 characters.")]
        public string? Remark { get; set; }

        [Required(ErrorMessage = "At least one cell change must be submitted.")]
        [MinLength(1, ErrorMessage = "Submission batch must contain at least one cell change.")]
        public List<SaveCellItem> Cells { get; set; } = new();
    }

    public class SaveCellItem
    {
        [Range(1, int.MaxValue, ErrorMessage = "Valid CategoryId is required.")]
        public int CategoryId { get; set; }

        [Required(ErrorMessage = "EntryDate is required.")]
        public DateTime EntryDate { get; set; }

        [Required(ErrorMessage = "ValueType is required.")]
        [RegularExpression("^(Actual|Projected)$", ErrorMessage = "ValueType must be Actual or Projected.")]
        public string ValueType { get; set; } = "Actual";

        [Range(0, 999999999999999.9999, ErrorMessage = "Amount must be non-negative and within valid limits.")]
        public decimal? NewAmount { get; set; }

        /// <summary>
        /// Base64-encoded 8-byte rowversion token. Null for newly entered cells.
        /// </summary>
        public string? RowVersion { get; set; }
    }

    public class SaveBatchResponse
    {
        public bool Success { get; set; }
        public Guid BatchId { get; set; }
        public int RowsModified { get; set; }
        public string Message { get; set; } = string.Empty;
    }

    public class AuditHistoryItem
    {
        public long AuditLogId { get; set; }
        public Guid BatchId { get; set; }
        public int FinancialYearId { get; set; }
        public int CategoryId { get; set; }
        public string CategoryName { get; set; } = string.Empty;
        public string SectionName { get; set; } = string.Empty;
        public DateTime EntryDate { get; set; }
        public string ValueType { get; set; } = string.Empty;
        public decimal? OldAmount { get; set; }
        public decimal? NewAmount { get; set; }
        public string PrNumber { get; set; } = string.Empty;
        public string Remark { get; set; } = string.Empty;
        public string ModifiedByUserId { get; set; } = string.Empty;
        public string ModifiedByEmail { get; set; } = string.Empty;
        public DateTime ModifiedAtUtc { get; set; }
    }

    public class AuditHistoryResponse
    {
        public int TotalCount { get; set; }
        public int PageNumber { get; set; }
        public int PageSize { get; set; }
        public List<AuditHistoryItem> Items { get; set; } = new();
    }

    public class DateAmountDto
    {
        public int CategoryId { get; set; }
        public string CategoryName { get; set; } = string.Empty;
        public string SectionName { get; set; } = string.Empty;
        public string RowType { get; set; } = string.Empty;
        public DateTime EntryDate { get; set; }
        public decimal Amount { get; set; }
        public string ValueType { get; set; } = string.Empty;
    }

    public class SaveProjectedCellItem
    {
        [Range(1, int.MaxValue, ErrorMessage = "Valid CategoryId is required.")]
        public int CategoryId { get; set; }

        [Required(ErrorMessage = "EntryDate is required.")]
        public DateTime EntryDate { get; set; }

        [Range(0, 999999999999999.9999, ErrorMessage = "ProjectedAmount must be non-negative and within valid limits.")]
        public decimal ProjectedAmount { get; set; }
    }

    public class SaveProjectedBatchRequest
    {
        [Required]
        [Range(1, int.MaxValue, ErrorMessage = "FinancialYearId must be positive.")]
        public int FinancialYearId { get; set; } = 1;

        [Required(ErrorMessage = "At least one projected cell must be submitted.")]
        [MinLength(1, ErrorMessage = "Submission must contain at least one projected cell.")]
        public List<SaveProjectedCellItem> Cells { get; set; } = new();
    }
}
