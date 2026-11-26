using System.Globalization;
using System.Diagnostics;
using System.Text.Json;

internal static class WidgetLoc {
  private sealed record SavedLanguage(string Path, string Code);
  private static volatile SavedLanguage? lastLanguage;
  private static readonly object UserMessageKey = new();

  internal static string? OverrideLanguage { get; set; }

  internal static string Current {
    get {
      if (OverrideLanguage != null) return OverrideLanguage;
      string? path = null;
      try {
        path = Path.Combine(AppDataPaths.ActiveDirectory, "appearance-settings.json");
        var code = "zh";
        if (File.Exists(path)) {
          using var doc = JsonDocument.Parse(File.ReadAllText(path));
          if (doc.RootElement.ValueKind == JsonValueKind.Object &&
              doc.RootElement.TryGetProperty("language", out var lang) &&
              lang.ValueKind == JsonValueKind.String) {
            code = string.Equals(lang.GetString(), "en", StringComparison.OrdinalIgnoreCase)
              ? "en" : "zh";
          }
        }
        lastLanguage = new SavedLanguage(path, code);
        return code;
      } catch (Exception error) when (error is IOException or JsonException or
          UnauthorizedAccessException or InvalidOperationException) {
        var previous = lastLanguage;
        return previous != null &&
            string.Equals(previous.Path, path, StringComparison.OrdinalIgnoreCase)
          ? previous.Code : "zh";
      }
    }
  }

  internal static bool IsZh => Current == "zh";

  internal static CultureInfo Culture =>
    IsZh ? CultureInfo.GetCultureInfo("zh-CN") : CultureInfo.GetCultureInfo("en-US");

  internal static string FontFamily => IsZh ? "Microsoft YaHei UI" : "Segoe UI";

  internal static string SemiboldFontFamily =>
    IsZh ? "Microsoft YaHei UI" : "Segoe UI Semibold";

  internal static string Tr(string en, string zh) => IsZh ? zh : en;

  internal static Exception UserError(Exception error) {
    error.Data[UserMessageKey] = true;
    return error;
  }

  internal static string FailureMessage(Exception error, string en, string zh) {
    Trace.WriteLine(error);
    return error.Data.Contains(UserMessageKey) ? error.Message : Tr(en, zh);
  }
}
