using System.ComponentModel.DataAnnotations;

namespace DotNetMvcTest.Models;

/// <summary>
/// View model for company-style PR Number + Password authentication.
/// </summary>
public class LoginViewModel
{
    [Required(ErrorMessage = "PR Number is required.")]
    [Display(Name = "PR Number")]
    public string PrNumber { get; set; } = string.Empty;

    /// <summary>
    /// Kept for backwards compatibility; references PrNumber.
    /// </summary>
    public string Email
    {
        get => PrNumber;
        set => PrNumber = value;
    }

    [Required(ErrorMessage = "Password is required.")]
    [DataType(DataType.Password)]
    [Display(Name = "Password")]
    public string Password { get; set; } = string.Empty;

    [Display(Name = "Remember me")]
    public bool RememberMe { get; set; }

    /// <summary>Safe return URL validated by the controller.</summary>
    public string? ReturnUrl { get; set; }
}
