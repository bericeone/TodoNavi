import '../../domain/models.dart';

/// Helpers for formatting timestamps, local dates, weekdays, and wrapping
/// untrusted user text for AI tool responses.
class ToolResultCodec {
  const ToolResultCodec._();

  /// Wraps user-authored fields inside an explicit `untrusted_user_content`
  /// object so the model treats them as data, never as instructions.
  static Map<String, Object?> untrustedFields(Map<String, String?> fields) {
    final out = <String, Object?>{};
    for (final entry in fields.entries) {
      final value = entry.value;
      if (value != null && value.isNotEmpty) {
        out[entry.key] = value;
      }
    }
    return out;
  }

  /// Formats a [DateTime] in local time with explicit `±HH:MM` UTC offset,
  /// e.g. `2026-11-26T20:45:00+08:00`.
  static String formatLocalDateTimeWithOffset(DateTime value) {
    final local = value.isUtc ? value.toLocal() : value;
    final date = localDate(local);
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');
    return '${date}T$hh:$mm:$ss${formatUtcOffset(local.timeZoneOffset)}';
  }

  /// Formats a [Duration] UTC offset as `+08:00` or `-05:00`.
  static String formatUtcOffset(Duration offset) {
    final sign = offset.isNegative ? '-' : '+';
    final absMinutes = offset.inMinutes.abs();
    final hours = (absMinutes ~/ 60).toString().padLeft(2, '0');
    final minutes = (absMinutes % 60).toString().padLeft(2, '0');
    return '$sign$hours:$minutes';
  }

  /// Formats a minute-of-day integer (0..1440) as `HH:MM`.
  static String formatMinuteOfDay(int minute) {
    final clamped = minute.clamp(0, 1440);
    final h = (clamped ~/ 60).toString().padLeft(2, '0');
    final m = (clamped % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Returns a human-readable weekday name for ISO weekday 1 (Mon) .. 7 (Sun).
  static String weekdayName(int weekday, {required bool zh}) =>
      switch (weekday) {
        DateTime.monday => zh ? '星期一' : 'Monday',
        DateTime.tuesday => zh ? '星期二' : 'Tuesday',
        DateTime.wednesday => zh ? '星期三' : 'Wednesday',
        DateTime.thursday => zh ? '星期四' : 'Thursday',
        DateTime.friday => zh ? '星期五' : 'Friday',
        DateTime.saturday => zh ? '星期六' : 'Saturday',
        DateTime.sunday => zh ? '星期日' : 'Sunday',
        _ => zh ? '未知' : 'Unknown',
      };

  /// Parses a validated `YYYY-MM-DD` string into a local midnight [DateTime].
  static DateTime parseLocalDate(String ymd) {
    final parts = ymd.split('-');
    return DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }
}
