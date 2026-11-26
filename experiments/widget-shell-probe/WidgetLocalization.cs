using System.Globalization;
using System.Text.Json;

internal static class WidgetLoc {
  internal static string? OverrideLanguage { get; set; }

  internal static string Current {
    get {
      if (OverrideLanguage != null) return OverrideLanguage;
      try {
        var path = Path.Combine(AppDataPaths.ActiveDirectory, "appearance-settings.json");
        if (File.Exists(path)) {
          using var doc = JsonDocument.Parse(File.ReadAllText(path));
          if (doc.RootElement.ValueKind == JsonValueKind.Object &&
              doc.RootElement.TryGetProperty("language", out var lang) &&
              lang.ValueKind == JsonValueKind.String) {
            return string.Equals(lang.GetString(), "en", StringComparison.OrdinalIgnoreCase)
              ? "en" : "zh";
          }
        }
      } catch {
        // Fall back to Chinese default when file is temporarily locked or absent.
      }
      return "zh";
    }
  }

  internal static bool IsZh => Current == "zh";

  internal static CultureInfo Culture =>
    IsZh ? CultureInfo.GetCultureInfo("zh-CN") : CultureInfo.GetCultureInfo("en-US");

  internal static string FontFamily => IsZh ? "Microsoft YaHei UI" : "Segoe UI";

  internal static string SemiboldFontFamily =>
    IsZh ? "Microsoft YaHei UI" : "Segoe UI Semibold";

  internal static string Tr(string en, string zh) => IsZh ? zh : en;
}
