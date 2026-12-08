namespace DotNetMvcTest.Models;

public sealed record AvatarItem(string Id, string Path, string Label, string Category);

/// <summary>
/// Central catalogue of approved local avatar illustrations in wwwroot/avatars/
/// and allowed profile themes.
/// </summary>
public static class AvatarCatalog
{
    public const string ThemeMale = "Male";
    public const string ThemeFemale = "Female";

    public static IReadOnlyList<AvatarItem> All { get; } = new List<AvatarItem>
    {
        new("01_male_casual_01",        "/avatars/01_male_casual_01.jpg",        "Casual Male 1",        "Male"),
        new("02_female_saree_01",       "/avatars/02_female_saree_01.jpg",       "Saree Female 1",       "Female"),
        new("03_male_glasses_01",       "/avatars/03_male_glasses_01.jpg",       "Glasses Male",         "Male"),
        new("04_female_yellow_01",      "/avatars/04_female_yellow_01.jpg",      "Yellow Attire Female", "Female"),
        new("05_male_beard_01",         "/avatars/05_male_beard_01.jpg",         "Beard Male",           "Male"),
        new("06_female_hijab_01",       "/avatars/06_female_hijab_01.jpg",       "Hijab Female",         "Female"),
        new("07_male_doctor_01",        "/avatars/07_male_doctor_01.jpg",        "Doctor Male",          "Male"),
        new("08_female_glasses_01",     "/avatars/08_female_glasses_01.jpg",     "Glasses Female",       "Female"),
        new("09_male_engineer_01",      "/avatars/09_male_engineer_01.jpg",      "Engineer Male",        "Male"),
        new("10_female_saree_02",       "/avatars/10_female_saree_02.jpg",       "Saree Female 2",       "Female"),
        new("11_male_hoodie_01",        "/avatars/11_male_hoodie_01.jpg",        "Hoodie Male",          "Male"),
        new("12_female_professional_01","/avatars/12_female_professional_01.jpg","Professional Female",  "Female"),
        new("13_male_suit_01",          "/avatars/13_male_suit_01.jpg",          "Suit Male",            "Male"),
        new("14_female_casual_01",      "/avatars/14_female_casual_01.jpg",      "Casual Female",        "Female"),
        new("15_senior_male_01",        "/avatars/15_senior_male_01.jpg",        "Senior Male 1",        "Male"),
        new("16_female_saree_03",       "/avatars/16_female_saree_03.jpg",       "Saree Female 3",       "Female"),
        new("17_male_headphones_01",    "/avatars/17_male_headphones_01.jpg",    "Headphones Male",      "Male"),
        new("18_senior_female_01",      "/avatars/18_senior_female_01.jpg",      "Senior Female",        "Female"),
        new("19_male_cap_01",           "/avatars/19_male_cap_01.jpg",           "Cap Male",             "Male"),
        new("20_female_doctor_01",      "/avatars/20_female_doctor_01.jpg",      "Doctor Female",        "Female"),
        new("21_male_moustache_01",     "/avatars/21_male_moustache_01.jpg",     "Moustache Male",       "Male"),
        new("22_female_floral_01",      "/avatars/22_female_floral_01.jpg",      "Floral Female",        "Female"),
        new("23_senior_male_02",        "/avatars/23_senior_male_02.jpg",        "Senior Male 2",        "Male"),
        new("24_female_cap_01",         "/avatars/24_female_cap_01.jpg",         "Cap Female",           "Female"),
        new("25_male_casual_02",        "/avatars/25_male_casual_02.jpg",        "Casual Male 2",        "Male")
    };

    private static readonly HashSet<string> _allowedPaths = new(
        All.Select(a => a.Path),
        StringComparer.OrdinalIgnoreCase);

    public static bool IsValidAvatarPath(string? path)
    {
        return !string.IsNullOrWhiteSpace(path) && _allowedPaths.Contains(path.Trim());
    }

    public static string? NormalizeAvatarPath(string? path)
    {
        if (string.IsNullOrWhiteSpace(path)) return null;
        var match = All.FirstOrDefault(a => string.Equals(a.Path, path.Trim(), StringComparison.OrdinalIgnoreCase));
        return match?.Path;
    }

    public static string? NormalizeTheme(string? theme)
    {
        if (string.Equals(theme?.Trim(), ThemeMale, StringComparison.OrdinalIgnoreCase))
            return ThemeMale;
        if (string.Equals(theme?.Trim(), ThemeFemale, StringComparison.OrdinalIgnoreCase))
            return ThemeFemale;
        return null;
    }
}

public sealed class UpdateAvatarRequest
{
    public string AvatarPath { get; set; } = string.Empty;
    public string ProfileTheme { get; set; } = string.Empty;
}

