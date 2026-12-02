import 'habits.dart';
import 'models.dart';
import 'notifications.dart';

/// Category of reminder delivered by Navi.
enum ReminderKind {
  task,
  event,
  session,
  habitInterval,
  habitFixed,
  dailyDue,
  dailySummary,
  preview,
}

/// Preferred corner inside the workspace where Navi presents the reminder card.
enum ReminderFlyoutCorner {
  topRight,
  bottomRight,
}

/// User preferences for in-app Navi reminder flyouts and Windows background alerts.
class ReminderPreferences {
  const ReminderPreferences({
    this.naviFlyoutEnabled = true,
    this.playSound = true,
    this.wakeWindowWhenBackground = false,
    this.defaultSnoozeMinutes = 10,
    this.flyoutCorner = ReminderFlyoutCorner.topRight,
  });

  final bool naviFlyoutEnabled;
  final bool playSound;
  final bool wakeWindowWhenBackground;
  final int defaultSnoozeMinutes;
  final ReminderFlyoutCorner flyoutCorner;

  static const supportedSnoozeOptions = <int>[5, 10, 15, 30, 60];

  ReminderPreferences copyWith({
    bool? naviFlyoutEnabled,
    bool? playSound,
    bool? wakeWindowWhenBackground,
    int? defaultSnoozeMinutes,
    ReminderFlyoutCorner? flyoutCorner,
  }) => ReminderPreferences(
    naviFlyoutEnabled: naviFlyoutEnabled ?? this.naviFlyoutEnabled,
    playSound: playSound ?? this.playSound,
    wakeWindowWhenBackground:
        wakeWindowWhenBackground ?? this.wakeWindowWhenBackground,
    defaultSnoozeMinutes: (defaultSnoozeMinutes ?? this.defaultSnoozeMinutes)
        .clamp(1, 240),
    flyoutCorner: flyoutCorner ?? this.flyoutCorner,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'version': 1,
    'naviFlyoutEnabled': naviFlyoutEnabled,
    'playSound': playSound,
    'wakeWindowWhenBackground': wakeWindowWhenBackground,
    'defaultSnoozeMinutes': defaultSnoozeMinutes,
    'flyoutCorner': flyoutCorner.name,
  };

  factory ReminderPreferences.fromJson(Map<String, Object?> json) {
    final naviFlyoutEnabled = json['naviFlyoutEnabled'] is bool
        ? json['naviFlyoutEnabled']! as bool
        : true;
    final playSound = json['playSound'] is bool
        ? json['playSound']! as bool
        : true;
    final wakeWindowWhenBackground = json['wakeWindowWhenBackground'] is bool
        ? json['wakeWindowWhenBackground']! as bool
        : false;
    final rawSnooze = json['defaultSnoozeMinutes'];
    final defaultSnoozeMinutes = rawSnooze is int
        ? rawSnooze.clamp(1, 240)
        : 10;
    final rawCorner = json['flyoutCorner'];
    final flyoutCorner = ReminderFlyoutCorner.values.firstWhere(
      (c) => c.name == rawCorner,
      orElse: () => ReminderFlyoutCorner.topRight,
    );
    return ReminderPreferences(
      naviFlyoutEnabled: naviFlyoutEnabled,
      playSound: playSound,
      wakeWindowWhenBackground: wakeWindowWhenBackground,
      defaultSnoozeMinutes: defaultSnoozeMinutes,
      flyoutCorner: flyoutCorner,
    );
  }
}

/// Unified reminder payload presented by Navi and tracked for deduplication / snooze.
class ReminderItem {
  const ReminderItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.scheduledAtUtc,
    this.body = '',
    this.sourceId,
    this.nominalDate,
    this.eventStartsAtUtc,
    this.dailyKind,
    this.dailyDay,
    this.habitId,
    this.habitRuleId,
    this.habitLocalDate,
    this.canComplete = false,
    this.canSnooze = true,
    this.canOpen = false,
    this.isSnoozed = false,
    this.urgent = false,
  });

  /// Deterministic dedup key for this reminder occurrence.
  final String id;
  final ReminderKind kind;
  final String title;
  final String body;
  final DateTime scheduledAtUtc;

  /// Source entity identifier (taskId, eventId, sessionId, or habitId).
  final String? sourceId;

  /// Nominal calendar date (`YYYY-MM-DD`) for recurring events.
  final String? nominalDate;

  /// Event start instant in UTC (used for SQLite `event_reminder_deliveries` claim).
  final DateTime? eventStartsAtUtc;

  /// Daily notification ledger kind (`due` or `summary`).
  final String? dailyKind;

  /// Local calendar day (`YYYY-MM-DD`) for daily ledger claims.
  final String? dailyDay;

  /// Habit metadata when [kind] is `habitInterval` or `habitFixed`.
  final String? habitId;
  final String? habitRuleId;
  final String? habitLocalDate;

  final bool canComplete;
  final bool canSnooze;
  final bool canOpen;
  final bool isSnoozed;
  final bool urgent;

  bool get isHabit =>
      kind == ReminderKind.habitInterval || kind == ReminderKind.habitFixed;

  ReminderItem copyWith({
    String? id,
    String? title,
    String? body,
    DateTime? scheduledAtUtc,
    bool? isSnoozed,
    bool? urgent,
  }) => ReminderItem(
    id: id ?? this.id,
    kind: kind,
    title: title ?? this.title,
    body: body ?? this.body,
    scheduledAtUtc: scheduledAtUtc ?? this.scheduledAtUtc,
    sourceId: sourceId,
    nominalDate: nominalDate,
    eventStartsAtUtc: eventStartsAtUtc,
    dailyKind: dailyKind,
    dailyDay: dailyDay,
    habitId: habitId,
    habitRuleId: habitRuleId,
    habitLocalDate: habitLocalDate,
    canComplete: canComplete,
    canSnooze: canSnooze,
    canOpen: canOpen,
    isSnoozed: isSnoozed ?? this.isSnoozed,
    urgent: urgent ?? this.urgent,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'kind': kind.name,
    'title': title,
    'body': body,
    'scheduledAtUtc': scheduledAtUtc.toUtc().toIso8601String(),
    'sourceId': sourceId,
    'nominalDate': nominalDate,
    'eventStartsAtUtc': eventStartsAtUtc?.toUtc().toIso8601String(),
    'dailyKind': dailyKind,
    'dailyDay': dailyDay,
    'habitId': habitId,
    'habitRuleId': habitRuleId,
    'habitLocalDate': habitLocalDate,
    'canComplete': canComplete,
    'canSnooze': canSnooze,
    'canOpen': canOpen,
    'isSnoozed': isSnoozed,
    'urgent': urgent,
  };

  static ReminderItem? fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final kindRaw = json['kind'];
    final title = json['title'];
    final scheduledRaw = json['scheduledAtUtc'];
    if (id is! String ||
        id.isEmpty ||
        kindRaw is! String ||
        title is! String ||
        scheduledRaw is! String) {
      return null;
    }
    final kind = ReminderKind.values.where((k) => k.name == kindRaw).firstOrNull;
    final scheduledAtUtc = DateTime.tryParse(scheduledRaw)?.toUtc();
    if (kind == null || scheduledAtUtc == null) return null;
    final eventStartsRaw = json['eventStartsAtUtc'];
    return ReminderItem(
      id: id,
      kind: kind,
      title: title,
      body: json['body'] is String ? json['body']! as String : '',
      scheduledAtUtc: scheduledAtUtc,
      sourceId: json['sourceId'] is String ? json['sourceId']! as String : null,
      nominalDate:
          json['nominalDate'] is String ? json['nominalDate']! as String : null,
      eventStartsAtUtc: eventStartsRaw is String
          ? DateTime.tryParse(eventStartsRaw)?.toUtc()
          : null,
      dailyKind:
          json['dailyKind'] is String ? json['dailyKind']! as String : null,
      dailyDay: json['dailyDay'] is String ? json['dailyDay']! as String : null,
      habitId: json['habitId'] is String ? json['habitId']! as String : null,
      habitRuleId:
          json['habitRuleId'] is String ? json['habitRuleId']! as String : null,
      habitLocalDate: json['habitLocalDate'] is String
          ? json['habitLocalDate']! as String
          : null,
      canComplete: json['canComplete'] == true,
      canSnooze: json['canSnooze'] is bool ? json['canSnooze']! as bool : true,
      canOpen: json['canOpen'] == true,
      isSnoozed: json['isSnoozed'] == true,
      urgent: json['urgent'] == true,
    );
  }
}

/// A user-snoozed reminder persisted across app restarts.
class SnoozedReminder {
  const SnoozedReminder({
    required this.reminder,
    required this.fireAtUtc,
  });

  final ReminderItem reminder;
  final DateTime fireAtUtc;

  Map<String, Object?> toJson() => <String, Object?>{
    'reminder': reminder.toJson(),
    'fireAtUtc': fireAtUtc.toUtc().toIso8601String(),
  };

  static SnoozedReminder? fromJson(Map<String, Object?> json) {
    final fireRaw = json['fireAtUtc'];
    final remRaw = json['reminder'];
    if (fireRaw is! String || remRaw is! Map) return null;
    final fireAtUtc = DateTime.tryParse(fireRaw)?.toUtc();
    if (fireAtUtc == null) return null;
    final remMap = remRaw.map((k, v) => MapEntry(k.toString(), v));
    final reminder = ReminderItem.fromJson(remMap);
    if (reminder == null) return null;
    return SnoozedReminder(reminder: reminder, fireAtUtc: fireAtUtc);
  }
}

/// Profile-local runtime ledger for habit reminder slot claims and active snoozes.
class ReminderRuntimeState {
  const ReminderRuntimeState({
    this.claimedHabitSlots = const <String, String>{},
    this.snoozed = const <SnoozedReminder>[],
  });

  /// Maps `deliveryKey` -> `YYYY-MM-DD` local date so stale days auto-prune.
  final Map<String, String> claimedHabitSlots;
  final List<SnoozedReminder> snoozed;

  ReminderRuntimeState copyWith({
    Map<String, String>? claimedHabitSlots,
    List<SnoozedReminder>? snoozed,
  }) => ReminderRuntimeState(
    claimedHabitSlots: claimedHabitSlots ?? this.claimedHabitSlots,
    snoozed: snoozed ?? this.snoozed,
  );

  /// Prunes habit slot receipts older than [keepFromDay] (`YYYY-MM-DD`).
  ReminderRuntimeState pruned(String keepFromDay) {
    final nextClaimed = <String, String>{
      for (final entry in claimedHabitSlots.entries)
        if (entry.value.compareTo(keepFromDay) >= 0) entry.key: entry.value,
    };
    return ReminderRuntimeState(
      claimedHabitSlots: nextClaimed,
      snoozed: snoozed,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'version': 1,
    'claimedHabitSlots': claimedHabitSlots,
    'snoozed': [for (final item in snoozed) item.toJson()],
  };

  factory ReminderRuntimeState.fromJson(Map<String, Object?> json) {
    final claimed = <String, String>{};
    final rawClaimed = json['claimedHabitSlots'];
    if (rawClaimed is Map) {
      for (final entry in rawClaimed.entries) {
        if (entry.key is String && entry.value is String) {
          claimed[entry.key as String] = entry.value as String;
        }
      }
    }
    final snoozed = <SnoozedReminder>[];
    final rawSnoozed = json['snoozed'];
    if (rawSnoozed is List) {
      for (final item in rawSnoozed) {
        if (item is Map) {
          final parsed = SnoozedReminder.fromJson(
            item.map((k, v) => MapEntry(k.toString(), v)),
          );
          if (parsed != null) snoozed.add(parsed);
        }
      }
    }
    return ReminderRuntimeState(
      claimedHabitSlots: claimed,
      snoozed: snoozed,
    );
  }
}

/// Pure, deterministic reminder evaluator shared by `ReminderCoordinator` and tests.
abstract final class ReminderEvaluator {
  /// Matches the native companion's 5-minute catch-up window so waking from
  /// sleep never replays hours-old alerts.
  static const Duration catchUpWindow = Duration(minutes: 5);

  /// Evaluates tasks, events, daily summary/due reminders, and due snoozes.
  ///
  /// Habit reminders are evaluated via [evaluateHabits] once `HabitReminderSchedule`
  /// is supplied, keeping each source cleanly testable.
  static List<ReminderItem> evaluateCore({
    required DateTime nowLocal,
    required List<LifeTask> tasks,
    required List<FixedEvent> events,
    required List<WorkSession> sessions,
    required NotificationSettings notificationSettings,
    required List<SnoozedReminder> snoozed,
    required bool isZh,
  }) {
    final nowUtc = nowLocal.toUtc();
    final lowerUtc = nowUtc.subtract(catchUpWindow);
    final results = <ReminderItem>[];

    // 1. Due snoozed reminders (highest priority — user explicitly asked for these).
    for (final entry in snoozed) {
      if (!entry.fireAtUtc.isAfter(nowUtc)) {
        results.add(
          entry.reminder.copyWith(
            scheduledAtUtc: entry.fireAtUtc,
            isSnoozed: true,
          ),
        );
      }
    }

    // 2. Per-task reminders (custom UTC instant or relative to next upcoming session).
    final sessionsByTask = <String, List<WorkSession>>{};
    for (final session in sessions) {
      if (session.outcome == SessionOutcome.upcoming &&
          session.endsAt.toUtc().isAfter(nowUtc)) {
        (sessionsByTask[session.taskId] ??= <WorkSession>[]).add(session);
      }
    }
    for (final list in sessionsByTask.values) {
      list.sort((a, b) => a.startsAt.compareTo(b.startsAt));
    }

    for (final task in tasks) {
      if (!task.isOpen || !task.notification.enabled) continue;
      final config = task.notification;
      DateTime? triggerUtc;
      String body = '';
      if (config.mode == 'custom' && config.at != null) {
        triggerUtc = config.at!.toUtc();
        body = _formatLocalClock(triggerUtc.toLocal(), isZh);
      } else if (config.mode == 'session') {
        final nextSession = sessionsByTask[task.id]?.firstOrNull;
        if (nextSession != null) {
          final offset = config.minutesBefore.clamp(0, 10080);
          triggerUtc = nextSession.startsAt
              .toUtc()
              .subtract(Duration(minutes: offset));
          final startText = _formatLocalClock(
            nextSession.startsAt.toLocal(),
            isZh,
          );
          body = offset == 0
              ? (isZh ? '计划工作时段开始（$startText）' : 'Work session starts at $startText')
              : (isZh
                    ? '工作时段将于 $startText 开始（提前 $offset 分钟）'
                    : 'Work session at $startText ($offset min notice)');
        }
      }
      if (triggerUtc == null) continue;
      if (_inWindow(triggerUtc, lowerUtc, nowUtc)) {
        results.add(
          ReminderItem(
            id: 'task:${task.id}:${triggerUtc.toIso8601String()}',
            kind: config.mode == 'session'
                ? ReminderKind.session
                : ReminderKind.task,
            title: task.title,
            body: body,
            scheduledAtUtc: triggerUtc,
            sourceId: task.id,
            canComplete: true,
            canSnooze: true,
            canOpen: true,
            urgent: task.priority >= 3,
          ),
        );
      }
    }

    // 3. Calendar FixedEvent reminders.
    for (final event in events) {
      if (event.cancelled) continue;
      final minutes = event.reminderMinutes;
      if (minutes == null || minutes < 0 || minutes > 10080) continue;
      final startUtc = event.startsAt.toUtc();
      final triggerUtc = startUtc.subtract(Duration(minutes: minutes));
      if (!_inWindow(triggerUtc, lowerUtc, nowUtc)) continue;
      final nominal = event.nominalDate ?? localDate(event.startsAt.toLocal());
      final startClock = _formatLocalClock(event.startsAt.toLocal(), isZh);
      final body = minutes == 0
          ? (isZh ? '日程开始（$startClock）' : 'Starting at $startClock')
          : (isZh
                ? '将于 $startClock 开始（提前 $minutes 分钟）'
                : 'At $startClock ($minutes min before)');
      results.add(
        ReminderItem(
          id: 'event:${event.id}:$nominal:${startUtc.toIso8601String()}',
          kind: ReminderKind.event,
          title: event.title,
          body: body,
          scheduledAtUtc: triggerUtc,
          sourceId: event.id,
          nominalDate: nominal,
          eventStartsAtUtc: startUtc,
          canComplete: false,
          canSnooze: true,
          canOpen: true,
        ),
      );
    }

    // 4. Daily due & summary reminders (matches companion's 60-minute window).
    if (notificationSettings.enabled) {
      final nowMinutes = nowLocal.hour * 60 + nowLocal.minute;
      final elapsed = nowMinutes - notificationSettings.localMinute;
      if (elapsed >= 0 && elapsed < 60) {
        final today = localDate(nowLocal);
        final dueCount = tasks
            .where(
              (t) =>
                  t.isOpen &&
                  t.deadlineDate != null &&
                  t.deadlineDate!.compareTo(today) <= 0,
            )
            .length;
        final plannedCount = tasks
            .where((t) => t.isOpen && t.scheduledDate == today)
            .length;
        final scheduledLocal = DateTime(
          nowLocal.year,
          nowLocal.month,
          nowLocal.day,
          notificationSettings.localMinute ~/ 60,
          notificationSettings.localMinute % 60,
        );
        if (notificationSettings.dueReminders && dueCount > 0) {
          results.add(
            ReminderItem(
              id: 'daily:due:$today',
              kind: ReminderKind.dailyDue,
              title: isZh ? '今日到期任务提醒' : 'Due task reminder',
              body: isZh
                  ? '有 $dueCount 项未完成任务今日到期或已逾期。'
                  : '$dueCount open task${dueCount == 1 ? '' : 's'} due today or overdue.',
              scheduledAtUtc: scheduledLocal.toUtc(),
              dailyKind: 'due',
              dailyDay: today,
              canComplete: false,
              canSnooze: true,
              canOpen: true,
              urgent: true,
            ),
          );
        }
        if (notificationSettings.dailySummary) {
          results.add(
            ReminderItem(
              id: 'daily:summary:$today',
              kind: ReminderKind.dailySummary,
              title: isZh ? '今日待办概览' : 'Daily summary',
              body: isZh
                  ? '今日计划 $plannedCount 项任务，其中 $dueCount 项到期或已逾期。'
                  : 'Today: $plannedCount planned task${plannedCount == 1 ? '' : 's'}, $dueCount due or overdue.',
              scheduledAtUtc: scheduledLocal.toUtc(),
              dailyKind: 'summary',
              dailyDay: today,
              canComplete: false,
              canSnooze: false,
              canOpen: true,
            ),
          );
        }
      }
    }

    results.sort(_comparePriority);
    return results;
  }

  /// Evaluates scheduled habit reminders (both fixed-time and windowed interval
  /// reminders) within the 5-minute catch-up window using [HabitReminderSchedule].
  static List<ReminderItem> evaluateHabits({
    required DateTime nowLocal,
    required Iterable<Habit> habits,
    required Iterable<HabitRestDay> restDays,
    required Iterable<HabitEntry> entries,
    required bool isZh,
  }) {
    final fromLocal = nowLocal.subtract(catchUpWindow);
    final occurrences = HabitReminderSchedule.occurrencesInRange(
      habits: habits,
      restDays: restDays,
      entries: entries,
      fromLocal: fromLocal,
      throughLocal: nowLocal,
    );
    final results = <ReminderItem>[];
    for (final occ in occurrences) {
      // Exclusive lower bound matches evaluateCore's (now - 5m, now] window.
      if (!occ.triggerAtUtc.isAfter(fromLocal.toUtc())) continue;
      final isInterval = occ.mode == HabitReminderMode.interval;
      final clockText = _formatLocalClock(occ.triggerAtLocal, isZh);
      final title = occ.message.trim().isEmpty ? occ.habitTitle : occ.message;
      final subtitleParts = <String>[];
      if (occ.habitTitle != title) {
        subtitleParts.add(occ.habitTitle);
      }
      subtitleParts.add(
        isInterval
            ? (isZh ? '定时习惯提醒 · $clockText' : 'Routine interval · $clockText')
            : (isZh ? '习惯提醒 · $clockText' : 'Habit reminder · $clockText'),
      );
      results.add(
        ReminderItem(
          id: 'habit:${occ.deliveryKey}',
          kind: isInterval
              ? ReminderKind.habitInterval
              : ReminderKind.habitFixed,
          title: title,
          body: subtitleParts.join(' · '),
          scheduledAtUtc: occ.triggerAtUtc,
          sourceId: occ.habitId,
          habitId: occ.habitId,
          habitRuleId: occ.ruleId,
          habitLocalDate: occ.localDate,
          canComplete: occ.habitKind != HabitKind.maximum,
          canSnooze: true,
          canOpen: true,
        ),
      );
    }
    return results;
  }

  static bool _inWindow(DateTime triggerUtc, DateTime lowerUtc, DateTime nowUtc) =>
      triggerUtc.isAfter(lowerUtc) && !triggerUtc.isAfter(nowUtc);

  static int _comparePriority(ReminderItem a, ReminderItem b) {
    if (a.isSnoozed != b.isSnoozed) return a.isSnoozed ? -1 : 1;
    if (a.urgent != b.urgent) return a.urgent ? -1 : 1;
    return a.scheduledAtUtc.compareTo(b.scheduledAtUtc);
  }

  static String _formatLocalClock(DateTime local, bool isZh) {
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}
