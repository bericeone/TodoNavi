part of 'life_repository.dart';

/// Formats a UTC instant identically to .NET `DateTime.ToString("O")`
/// (`YYYY-MM-DDTHH:MM:SS.fffffffZ`, 7 fractional digits) so SQLite TEXT
/// uniqueness constraints deduplicate byte-for-byte with `TodoNaviWidget.exe`.
String formatDotNetUtcO(DateTime value) {
  final utc = value.toUtc();
  final y = utc.year.toString().padLeft(4, '0');
  final mo = utc.month.toString().padLeft(2, '0');
  final d = utc.day.toString().padLeft(2, '0');
  final h = utc.hour.toString().padLeft(2, '0');
  final mi = utc.minute.toString().padLeft(2, '0');
  final s = utc.second.toString().padLeft(2, '0');
  final ticks = (utc.millisecond * 10000 + utc.microsecond * 10)
      .toString()
      .padLeft(7, '0');
  return '$y-$mo-${d}T$h:$mi:$s.${ticks}Z';
}

extension NotificationRepository on LifeRepository {
  Future<void> _writeTaskNotification(
    String id,
    TaskNotification? notification,
  ) async {
    if (notification == null) {
      return; // callers editing unrelated fields preserve it
    }
    await db.customStatement(
      'UPDATE tasks SET notification_json=? WHERE id=?',
      [jsonEncode(notification.toJson()), id],
    );
  }

  Future<bool> hasTaskReminders() async =>
      (await db
              .customSelect(
                r"SELECT id FROM tasks WHERE json_extract(notification_json,'$.mode') != 'off' AND deleted_at IS NULL AND archived_at IS NULL AND status NOT IN ('completed','cancelled') LIMIT 1",
              )
              .get())
          .isNotEmpty;

  /// Atomically claims a task reminder occurrence in the shared SQLite ledger
  /// (`task_reminder_deliveries`). Returns `true` only for the first claimer
  /// across both Flutter and the native Windows tray companion.
  Future<bool> claimTaskReminder(String taskId, DateTime triggerAtUtc) async {
    final affected = await db.customUpdate(
      'INSERT OR IGNORE INTO task_reminder_deliveries '
      '(task_id, trigger_at, delivered_at) VALUES (?, ?, ?)',
      variables: [
        Variable.withString(taskId),
        Variable.withString(formatDotNetUtcO(triggerAtUtc)),
        Variable.withString(formatDotNetUtcO(DateTime.now())),
      ],
    );
    return affected == 1;
  }

  /// Atomically claims a calendar event reminder occurrence in
  /// `event_reminder_deliveries`.
  Future<bool> claimEventReminder(
    String eventId,
    String nominalDate,
    DateTime startsAtUtc,
  ) async {
    final affected = await db.customUpdate(
      'INSERT OR IGNORE INTO event_reminder_deliveries '
      '(id, event_id, nominal_date, starts_at, delivered_at) '
      'VALUES (?, ?, ?, ?, ?)',
      variables: [
        Variable.withString(_uuid.v4()),
        Variable.withString(eventId),
        Variable.withString(nominalDate),
        Variable.withString(formatDotNetUtcO(startsAtUtc)),
        Variable.withString(formatDotNetUtcO(DateTime.now())),
      ],
    );
    return affected == 1;
  }

  /// Atomically claims a daily reminder (`due` or `summary`) for [localDay]
  /// (`YYYY-MM-DD`) in `notification_deliveries`.
  Future<bool> claimDailyNotification(String kind, String localDay) async {
    if (kind != 'due' && kind != 'summary') {
      throw ArgumentError.value(kind, 'kind', 'Must be due or summary');
    }
    final affected = await db.customUpdate(
      'INSERT OR IGNORE INTO notification_deliveries '
      '(id, kind, local_day, delivered_at) VALUES (?, ?, ?, ?)',
      variables: [
        Variable.withString(_uuid.v4()),
        Variable.withString(kind),
        Variable.withString(localDay),
        Variable.withString(DateTime.now().toUtc().toIso8601String()),
      ],
    );
    return affected == 1;
  }
}

extension NotificationSettingsRepository on LifeRepository {
  Future<NotificationSettings> notificationSettings() async {
    final row = await db
        .customSelect(
          'SELECT due_reminders,daily_summary,local_minute FROM notification_settings WHERE id=1',
        )
        .getSingleOrNull();
    if (row == null) return const NotificationSettings();
    return NotificationSettings(
      dueReminders: row.read<int>('due_reminders') == 1,
      dailySummary: row.read<int>('daily_summary') == 1,
      localMinute: row.read<int>('local_minute'),
    );
  }

  Future<void> saveNotificationSettings(NotificationSettings settings) async {
    if (settings.localMinute < 0 || settings.localMinute > 1439) {
      throw ArgumentError.value(settings.localMinute, 'localMinute');
    }
    await db.customStatement(
      '''
      INSERT INTO notification_settings
        (id,due_reminders,daily_summary,local_minute,updated_at)
      VALUES(1,?,?,?,?)
      ON CONFLICT(id) DO UPDATE SET
        due_reminders=excluded.due_reminders,
        daily_summary=excluded.daily_summary,
        local_minute=excluded.local_minute,
        updated_at=excluded.updated_at
    ''',
      [
        settings.dueReminders ? 1 : 0,
        settings.dailySummary ? 1 : 0,
        settings.localMinute,
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
  }
}
