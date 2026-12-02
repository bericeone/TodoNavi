import 'dart:convert';

import 'models.dart' show localDate;
import 'recurrence.dart';

enum HabitKind { binary, minimum, maximum }

enum HabitReminderMode { fixed, interval }

/// An active local time-of-day window in minutes since midnight (`0..1440`).
class HabitTimeWindow {
  const HabitTimeWindow(this.startMinute, this.endMinute)
    : assert(startMinute >= 0 && startMinute < endMinute && endMinute <= 1440);

  final int startMinute;
  final int endMinute;

  String get startLabel => formatClockMinute(startMinute);
  String get endLabel => formatClockMinute(endMinute);
  String get rangeLabel => '$startLabel–$endLabel';

  bool overlaps(HabitTimeWindow other) =>
      startMinute < other.endMinute && endMinute > other.startMinute;

  Map<String, dynamic> toJson() => {
    'startMinute': startMinute,
    'endMinute': endMinute,
  };

  factory HabitTimeWindow.fromJson(Map<String, dynamic> json) {
    final start = json['startMinute'];
    final end = json['endMinute'];
    if (start is! int ||
        end is! int ||
        start < 0 ||
        start >= 1440 ||
        end <= start ||
        end > 1440) {
      throw const FormatException('Invalid habit active time window');
    }
    return HabitTimeWindow(start, end);
  }

  /// Parses an `HH:MM` clock string into minutes since midnight.
  /// When [allow2400] is true, `"24:00"` parses to `1440`.
  static int parseClockMinute(String raw, {bool allow2400 = false}) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(raw.trim());
    if (match == null) {
      throw FormatException('Invalid time format: $raw');
    }
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (allow2400 && hour == 24 && minute == 0) return 1440;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      throw FormatException('Invalid clock time: $raw');
    }
    return hour * 60 + minute;
  }

  static String formatClockMinute(int minute) {
    final clamped = minute.clamp(0, 1440);
    final h = (clamped ~/ 60).toString().padLeft(2, '0');
    final m = (clamped % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  bool operator ==(Object other) =>
      other is HabitTimeWindow &&
      startMinute == other.startMinute &&
      endMinute == other.endMinute;

  @override
  int get hashCode => Object.hash(startMinute, endMinute);
}

/// A single fixed-time or periodic-interval reminder rule belonging to a habit.
class HabitReminderRule {
  const HabitReminderRule({
    required this.id,
    required this.mode,
    this.localMinute,
    this.intervalMinutes,
    this.includeWindowStart = false,
    bool? stopWhenCompletedToday,
    this.label = '',
    this.enabled = true,
  }) : stopWhenCompletedToday =
           stopWhenCompletedToday ?? (mode == HabitReminderMode.fixed);

  static const int minIntervalMinutes = 5;
  static const int maxIntervalMinutes = 720;

  final String id;
  final HabitReminderMode mode;
  final int? localMinute;
  final int? intervalMinutes;
  final bool includeWindowStart;
  final bool stopWhenCompletedToday;
  final String label;
  final bool enabled;

  void validate() {
    if (id.trim().isEmpty) {
      throw const FormatException('Habit reminder rule ID is required');
    }
    if (label.length > 200) {
      throw const FormatException('Habit reminder label is too long');
    }
    switch (mode) {
      case HabitReminderMode.fixed:
        if (localMinute == null || localMinute! < 0 || localMinute! > 1439) {
          throw const FormatException(
            'Fixed habit reminder needs a valid time of day',
          );
        }
      case HabitReminderMode.interval:
        if (intervalMinutes == null ||
            intervalMinutes! < minIntervalMinutes ||
            intervalMinutes! > maxIntervalMinutes) {
          throw const FormatException(
            'Interval habit reminder must be between 5 and 720 minutes',
          );
        }
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'mode': mode.name,
    if (localMinute != null) 'localMinute': localMinute,
    if (intervalMinutes != null) 'intervalMinutes': intervalMinutes,
    'includeWindowStart': includeWindowStart,
    'stopWhenCompletedToday': stopWhenCompletedToday,
    'label': label,
    'enabled': enabled,
  };

  factory HabitReminderRule.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final rawMode = json['mode'];
    if (rawId is! String || rawId.trim().isEmpty || rawMode is! String) {
      throw const FormatException('Invalid habit reminder rule');
    }
    final HabitReminderMode mode;
    try {
      mode = HabitReminderMode.values.byName(rawMode);
    } catch (_) {
      throw const FormatException('Unsupported habit reminder mode');
    }
    final localMinute = json['localMinute'];
    final intervalMinutes = json['intervalMinutes'];
    if (localMinute != null && localMinute is! int) {
      throw const FormatException('Invalid habit reminder minute');
    }
    if (intervalMinutes != null && intervalMinutes is! int) {
      throw const FormatException('Invalid habit reminder interval');
    }
    final includeWindowStart = json['includeWindowStart'] ?? false;
    final stopWhenCompleted =
        json['stopWhenCompletedToday'] ?? (mode == HabitReminderMode.fixed);
    final label = json['label'] ?? '';
    final enabled = json['enabled'] ?? true;
    if (includeWindowStart is! bool ||
        stopWhenCompleted is! bool ||
        label is! String ||
        enabled is! bool) {
      throw const FormatException('Invalid habit reminder rule fields');
    }
    final rule = HabitReminderRule(
      id: rawId.trim(),
      mode: mode,
      localMinute: mode == HabitReminderMode.fixed ? localMinute as int? : null,
      intervalMinutes: mode == HabitReminderMode.interval
          ? intervalMinutes as int?
          : null,
      includeWindowStart: includeWindowStart,
      stopWhenCompletedToday: stopWhenCompleted,
      label: label.trim(),
      enabled: enabled,
    );
    rule.validate();
    return rule;
  }

  HabitReminderRule copyWith({
    String? id,
    HabitReminderMode? mode,
    int? localMinute,
    int? intervalMinutes,
    bool? includeWindowStart,
    bool? stopWhenCompletedToday,
    String? label,
    bool? enabled,
  }) => HabitReminderRule(
    id: id ?? this.id,
    mode: mode ?? this.mode,
    localMinute: localMinute ?? this.localMinute,
    intervalMinutes: intervalMinutes ?? this.intervalMinutes,
    includeWindowStart: includeWindowStart ?? this.includeWindowStart,
    stopWhenCompletedToday:
        stopWhenCompletedToday ?? this.stopWhenCompletedToday,
    label: label ?? this.label,
    enabled: enabled ?? this.enabled,
  );

  @override
  bool operator ==(Object other) =>
      other is HabitReminderRule &&
      id == other.id &&
      mode == other.mode &&
      localMinute == other.localMinute &&
      intervalMinutes == other.intervalMinutes &&
      includeWindowStart == other.includeWindowStart &&
      stopWhenCompletedToday == other.stopWhenCompletedToday &&
      label == other.label &&
      enabled == other.enabled;

  @override
  int get hashCode => Object.hash(
    id,
    mode,
    localMinute,
    intervalMinutes,
    includeWindowStart,
    stopWhenCompletedToday,
    label,
    enabled,
  );
}

/// Versioned reminder configuration attached to a [Habit].
///
/// Supports multiple daily active [windows] (e.g. 09:00–11:40 and 14:00–18:00)
/// combined with periodic [HabitReminderMode.interval] rules and/or standalone
/// [HabitReminderMode.fixed] clock-time rules.
class HabitReminderPlan {
  const HabitReminderPlan({
    this.enabled = false,
    this.windows = const [],
    this.rules = const [],
  });

  static const int currentVersion = 1;
  static const int maxWindows = 8;
  static const int maxRules = 12;

  final bool enabled;
  final List<HabitTimeWindow> windows;
  final List<HabitReminderRule> rules;

  bool get isEmpty => windows.isEmpty && rules.isEmpty;
  bool get hasActiveRules => enabled && rules.any((r) => r.enabled);
  bool get hasIntervalRules =>
      rules.any((r) => r.mode == HabitReminderMode.interval);

  /// Validates and returns a canonically sorted copy of this plan.
  HabitReminderPlan validated() {
    if (windows.length > maxWindows) {
      throw const FormatException('Too many habit active time windows');
    }
    if (rules.length > maxRules) {
      throw const FormatException('Too many habit reminder rules');
    }
    final sortedWindows = [...windows]
      ..sort((a, b) => a.startMinute.compareTo(b.startMinute));
    for (var i = 0; i < sortedWindows.length; i++) {
      final w = sortedWindows[i];
      if (w.startMinute < 0 ||
          w.startMinute >= 1440 ||
          w.endMinute <= w.startMinute ||
          w.endMinute > 1440) {
        throw const FormatException('Invalid habit active time window');
      }
      if (i > 0 && sortedWindows[i - 1].endMinute > w.startMinute) {
        throw const FormatException('Habit active time windows must not overlap');
      }
    }
    final seenRuleIds = <String>{};
    final cleanedRules = <HabitReminderRule>[];
    for (final rule in rules) {
      rule.validate();
      if (!seenRuleIds.add(rule.id)) {
        throw const FormatException('Duplicate habit reminder rule ID');
      }
      cleanedRules.add(
        HabitReminderRule(
          id: rule.id.trim(),
          mode: rule.mode,
          localMinute: rule.mode == HabitReminderMode.fixed
              ? rule.localMinute
              : null,
          intervalMinutes: rule.mode == HabitReminderMode.interval
              ? rule.intervalMinutes
              : null,
          includeWindowStart: rule.includeWindowStart,
          stopWhenCompletedToday: rule.stopWhenCompletedToday,
          label: rule.label.trim(),
          enabled: rule.enabled,
        ),
      );
    }
    if (cleanedRules.any((r) => r.mode == HabitReminderMode.interval) &&
        sortedWindows.isEmpty) {
      throw const FormatException(
        'Interval habit reminders require at least one active time window',
      );
    }
    return HabitReminderPlan(
      enabled: enabled,
      windows: List.unmodifiable(sortedWindows),
      rules: List.unmodifiable(cleanedRules),
    );
  }

  Map<String, dynamic> toJson() => {
    'version': currentVersion,
    'enabled': enabled,
    'windows': [for (final w in windows) w.toJson()],
    'rules': [for (final r in rules) r.toJson()],
  };

  String toJsonString() => jsonEncode(validated().toJson());

  factory HabitReminderPlan.fromJson(Map<String, dynamic> json) {
    if (json['version'] != currentVersion) {
      throw const FormatException('Unsupported habit reminder plan');
    }
    final enabled = json['enabled'];
    final rawWindows = json['windows'];
    final rawRules = json['rules'];
    if (enabled is! bool || rawWindows is! List || rawRules is! List) {
      throw const FormatException('Invalid habit reminder plan');
    }
    final windows = <HabitTimeWindow>[
      for (final raw in rawWindows)
        if (raw is Map<String, dynamic>)
          HabitTimeWindow.fromJson(raw)
        else if (raw is Map)
          HabitTimeWindow.fromJson(Map<String, dynamic>.from(raw))
        else
          throw const FormatException('Invalid habit active time window'),
    ];
    final rules = <HabitReminderRule>[
      for (final raw in rawRules)
        if (raw is Map<String, dynamic>)
          HabitReminderRule.fromJson(raw)
        else if (raw is Map)
          HabitReminderRule.fromJson(Map<String, dynamic>.from(raw))
        else
          throw const FormatException('Invalid habit reminder rule'),
    ];
    return HabitReminderPlan(
      enabled: enabled,
      windows: windows,
      rules: rules,
    ).validated();
  }

  factory HabitReminderPlan.fromJsonString(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('Invalid habit reminder JSON');
    }
    return HabitReminderPlan.fromJson(Map<String, dynamic>.from(decoded));
  }

  bool sameAs(HabitReminderPlan other) {
    if (enabled != other.enabled ||
        windows.length != other.windows.length ||
        rules.length != other.rules.length) {
      return false;
    }
    for (var i = 0; i < windows.length; i++) {
      if (windows[i] != other.windows[i]) return false;
    }
    for (var i = 0; i < rules.length; i++) {
      if (rules[i] != other.rules[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) => other is HabitReminderPlan && sameAs(other);

  @override
  int get hashCode => Object.hash(
    enabled,
    Object.hashAll(windows),
    Object.hashAll(rules),
  );
}

/// A concrete scheduled reminder instant expanded from a [Habit]'s reminder plan.
class HabitReminderOccurrence {
  const HabitReminderOccurrence({
    required this.habitId,
    required this.habitTitle,
    required this.habitKind,
    required this.ruleId,
    required this.message,
    required this.mode,
    required this.localDate,
    required this.triggerAtLocal,
    required this.stopWhenCompletedToday,
  });

  final String habitId;
  final String habitTitle;
  final HabitKind habitKind;
  final String ruleId;
  final String message;
  final HabitReminderMode mode;
  final String localDate;
  final DateTime triggerAtLocal;
  final bool stopWhenCompletedToday;

  DateTime get triggerAtUtc => triggerAtLocal.toUtc();

  String get deliveryKey =>
      '$habitId::$ruleId::${triggerAtUtc.toIso8601String()}';
}

/// Pure domain evaluator expanding habit reminder plans into concrete local instants.
class HabitReminderSchedule {
  const HabitReminderSchedule._();

  /// Computes sorted minutes-of-day (`0..1439`) when [rule] triggers on an active day.
  static List<int> minutesForRule(
    HabitReminderRule rule,
    List<HabitTimeWindow> windows,
  ) {
    if (!rule.enabled) return const [];
    switch (rule.mode) {
      case HabitReminderMode.fixed:
        final minute = rule.localMinute;
        if (minute == null || minute < 0 || minute > 1439) return const [];
        return [minute];
      case HabitReminderMode.interval:
        final step = rule.intervalMinutes;
        if (step == null || step < HabitReminderRule.minIntervalMinutes) {
          return const [];
        }
        final sortedWindows = [...windows]
          ..sort((a, b) => a.startMinute.compareTo(b.startMinute));
        final minutes = <int>{};
        for (final window in sortedWindows) {
          final first = rule.includeWindowStart
              ? window.startMinute
              : window.startMinute + step;
          for (var m = first; m <= window.endMinute && m < 1440; m += step) {
            minutes.add(m);
          }
        }
        return minutes.toList()..sort();
    }
  }

  /// Returns all sorted minutes-of-day across every enabled rule in [plan].
  static List<int> previewMinutesForPlan(HabitReminderPlan plan) {
    if (!plan.enabled) return const [];
    final minutes = <int>{};
    for (final rule in plan.rules) {
      minutes.addAll(minutesForRule(rule, plan.windows));
    }
    return minutes.toList()..sort();
  }

  /// Expands all due reminder occurrences for a single [habit] on [localDay].
  static List<HabitReminderOccurrence> occurrencesForDay({
    required Habit habit,
    required String localDay,
    Iterable<HabitRestDay> restDays = const [],
    Iterable<HabitEntry> entries = const [],
  }) {
    if (habit.archivedAt != null || !habit.reminderPlan.hasActiveRules) {
      return const [];
    }
    if (!habit.scheduledOn(localDay)) return const [];
    final isRestDay = restDays.any(
      (rest) => rest.habitId == habit.id && rest.localDate == localDay,
    );
    if (isRestDay) return const [];
    HabitEntry? dayEntry;
    for (final entry in entries) {
      if (entry.habitId == habit.id && entry.localDate == localDay) {
        dayEntry = entry;
        break;
      }
    }
    final succeededToday = dayEntry != null && habit.succeeds(dayEntry.value);
    final parts = localDay.split('-');
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final day = int.parse(parts[2]);

    final out = <HabitReminderOccurrence>[];
    for (final rule in habit.reminderPlan.rules) {
      if (!rule.enabled) continue;
      if (rule.stopWhenCompletedToday && succeededToday) continue;
      final minutes = minutesForRule(rule, habit.reminderPlan.windows);
      final resolvedMessage = rule.label.trim().isNotEmpty
          ? rule.label.trim()
          : habit.title;
      for (final minute in minutes) {
        out.add(
          HabitReminderOccurrence(
            habitId: habit.id,
            habitTitle: habit.title,
            habitKind: habit.kind,
            ruleId: rule.id,
            message: resolvedMessage,
            mode: rule.mode,
            localDate: localDay,
            triggerAtLocal: DateTime(
              year,
              month,
              day,
              minute ~/ 60,
              minute % 60,
            ),
            stopWhenCompletedToday: rule.stopWhenCompletedToday,
          ),
        );
      }
    }
    out.sort(_compareOccurrences);
    return out;
  }

  /// Expands all habit reminder occurrences whose local trigger time falls in
  /// `[fromLocal, throughLocal]` inclusive.
  static List<HabitReminderOccurrence> occurrencesInRange({
    required Iterable<Habit> habits,
    required Iterable<HabitRestDay> restDays,
    Iterable<HabitEntry> entries = const [],
    required DateTime fromLocal,
    required DateTime throughLocal,
  }) {
    final startLocal = fromLocal.isUtc ? fromLocal.toLocal() : fromLocal;
    final endLocal = throughLocal.isUtc ? throughLocal.toLocal() : throughLocal;
    if (endLocal.isBefore(startLocal)) return const [];

    final activeHabits = [
      for (final habit in habits)
        if (habit.archivedAt == null && habit.reminderPlan.hasActiveRules)
          habit,
    ];
    if (activeHabits.isEmpty) return const [];

    final restByHabit = <String, Set<String>>{};
    for (final rest in restDays) {
      (restByHabit[rest.habitId] ??= <String>{}).add(rest.localDate);
    }
    final entryByHabitDay = <(String, String), HabitEntry>{};
    for (final entry in entries) {
      entryByHabitDay[(entry.habitId, entry.localDate)] = entry;
    }

    final firstDay = localDate(startLocal);
    final lastDay = localDate(endLocal);
    final out = <HabitReminderOccurrence>[];
    var cursorDay = firstDay;
    while (cursorDay.compareTo(lastDay) <= 0) {
      final parts = cursorDay.split('-');
      final year = int.parse(parts[0]);
      final month = int.parse(parts[1]);
      final day = int.parse(parts[2]);

      for (final habit in activeHabits) {
        if (!habit.scheduledOn(cursorDay)) continue;
        if (restByHabit[habit.id]?.contains(cursorDay) == true) continue;
        final dayEntry = entryByHabitDay[(habit.id, cursorDay)];
        final succeededToday =
            dayEntry != null && habit.succeeds(dayEntry.value);

        for (final rule in habit.reminderPlan.rules) {
          if (!rule.enabled) continue;
          if (rule.stopWhenCompletedToday && succeededToday) continue;
          final minutes = minutesForRule(rule, habit.reminderPlan.windows);
          final resolvedMessage = rule.label.trim().isNotEmpty
              ? rule.label.trim()
              : habit.title;
          for (final minute in minutes) {
            final trigger = DateTime(
              year,
              month,
              day,
              minute ~/ 60,
              minute % 60,
            );
            if (trigger.isBefore(startLocal) || trigger.isAfter(endLocal)) {
              continue;
            }
            out.add(
              HabitReminderOccurrence(
                habitId: habit.id,
                habitTitle: habit.title,
                habitKind: habit.kind,
                ruleId: rule.id,
                message: resolvedMessage,
                mode: rule.mode,
                localDate: cursorDay,
                triggerAtLocal: trigger,
                stopWhenCompletedToday: rule.stopWhenCompletedToday,
              ),
            );
          }
        }
      }
      cursorDay = RecurrenceRule.shiftDate(cursorDay, 1);
    }
    out.sort(_compareOccurrences);
    return out;
  }

  static int _compareOccurrences(
    HabitReminderOccurrence a,
    HabitReminderOccurrence b,
  ) {
    final cmpTime = a.triggerAtLocal.compareTo(b.triggerAtLocal);
    if (cmpTime != 0) return cmpTime;
    final cmpHabit = a.habitId.compareTo(b.habitId);
    if (cmpHabit != 0) return cmpHabit;
    return a.ruleId.compareTo(b.ruleId);
  }
}

class HabitDraft {
  const HabitDraft({
    required this.title,
    required this.kind,
    required this.rule,
    this.notes = '',
    this.target,
    this.unit = '',
    this.reminderPlan = const HabitReminderPlan(),
  });

  final String title;
  final String notes;
  final HabitKind kind;
  final double? target;
  final String unit;
  final RecurrenceRule rule;
  final HabitReminderPlan reminderPlan;
}

class Habit {
  const Habit({
    required this.id,
    required this.title,
    required this.notes,
    required this.kind,
    required this.target,
    required this.unit,
    required this.rule,
    required this.createdAt,
    required this.updatedAt,
    this.archivedAt,
    this.reminderPlan = const HabitReminderPlan(),
  });

  final String id;
  final String title;
  final String notes;
  final HabitKind kind;
  final double? target;
  final String unit;
  final RecurrenceRule rule;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? archivedAt;
  final HabitReminderPlan reminderPlan;

  bool succeeds(double value) => switch (kind) {
    HabitKind.binary => value == 1,
    HabitKind.minimum => value >= target!,
    HabitKind.maximum => value <= target!,
  };

  bool scheduledOn(String date) => rule.between(date, date).isNotEmpty;
}

class HabitEntry {
  const HabitEntry({
    required this.id,
    required this.habitId,
    required this.localDate,
    required this.value,
    required this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String habitId;
  final String localDate;
  final double value;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;
}

class HabitRestDay {
  const HabitRestDay({
    required this.id,
    required this.habitId,
    required this.localDate,
    required this.notes,
  });

  final String id;
  final String habitId;
  final String localDate;
  final String notes;
}

class HabitStatistics {
  const HabitStatistics({
    required this.due,
    required this.successful,
    required this.recorded,
    required this.streak,
  });

  final int due;
  final int successful;
  final int recorded;
  final int streak;
  double get completionRate => due == 0 ? 0 : successful / due;

  static HabitStatistics calculate({
    required Habit habit,
    required Iterable<HabitEntry> entries,
    required Iterable<HabitRestDay> restDays,
    required String fromDate,
    required String throughDate,
    required String today,
  }) {
    final entryByDate = {
      for (final entry in entries.where((item) => item.habitId == habit.id))
        entry.localDate: entry,
    };
    final restDates = {
      for (final rest in restDays.where((item) => item.habitId == habit.id))
        rest.localDate,
    };
    final archiveDay = habit.archivedAt == null
        ? null
        : localDate(habit.archivedAt!.toLocal());
    var cap = throughDate.compareTo(today) > 0 ? today : throughDate;
    if (archiveDay != null && cap.compareTo(archiveDay) > 0) {
      cap = archiveDay;
    }
    final slots = cap.compareTo(fromDate) < 0
        ? <RecurrenceSlot>[]
        : habit.rule.between(fromDate, cap);
    var due = 0;
    var successful = 0;
    var recorded = 0;
    for (final slot in slots) {
      final day = slot.nominalDate;
      if (restDates.contains(day)) continue;
      final entry = entryByDate[day];
      if ((day == today || day == archiveDay) && entry == null) continue;
      due++;
      if (entry != null) {
        recorded++;
        if (habit.succeeds(entry.value)) successful++;
      }
    }
    final all = habit.rule.between(habit.rule.startDate, cap).reversed;
    var streak = 0;
    for (final slot in all) {
      final day = slot.nominalDate;
      if (restDates.contains(day)) continue;
      final entry = entryByDate[day];
      if ((day == today || day == archiveDay) && entry == null) continue;
      if (entry == null || !habit.succeeds(entry.value)) break;
      streak++;
    }
    return HabitStatistics(
      due: due,
      successful: successful,
      recorded: recorded,
      streak: streak,
    );
  }
}
