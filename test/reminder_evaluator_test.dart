import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/data/reminder_preference_store.dart';
import 'package:life_manager/domain/habits.dart';
import 'package:life_manager/domain/models.dart';
import 'package:life_manager/domain/notifications.dart';
import 'package:life_manager/domain/recurrence.dart';
import 'package:life_manager/domain/reminders.dart';

void main() {
  group('ReminderEvaluator.evaluateCore', () {
    test('evaluates custom and session task reminders within 5m catch-up window', () {
      final nowLocal = DateTime(2026, 6, 15, 10, 0);
      final nowUtc = nowLocal.toUtc();
      final customTask = LifeTask(
        id: 'task-custom',
        title: 'Submit quarterly report',
        notes: '',
        status: TaskStatus.notStarted,
        priority: 3,
        createdAt: nowUtc,
        updatedAt: nowUtc,
        notification: TaskNotification(
          mode: 'custom',
          at: nowUtc.subtract(const Duration(minutes: 2)),
        ),
      );
      final staleTask = LifeTask(
        id: 'task-stale',
        title: 'Too old',
        notes: '',
        status: TaskStatus.notStarted,
        priority: 0,
        createdAt: nowUtc,
        updatedAt: nowUtc,
        notification: TaskNotification(
          mode: 'custom',
          at: nowUtc.subtract(const Duration(minutes: 10)),
        ),
      );
      final completedTask = LifeTask(
        id: 'task-done',
        title: 'Already done',
        notes: '',
        status: TaskStatus.completed,
        priority: 0,
        createdAt: nowUtc,
        updatedAt: nowUtc,
        notification: TaskNotification(
          mode: 'custom',
          at: nowUtc.subtract(const Duration(minutes: 1)),
        ),
      );
      final sessionTask = LifeTask(
        id: 'task-session',
        title: 'Deep work block',
        notes: '',
        status: TaskStatus.inProgress,
        priority: 1,
        createdAt: nowUtc,
        updatedAt: nowUtc,
        notification: const TaskNotification(
          mode: 'session',
          minutesBefore: 15,
        ),
      );
      final upcomingSession = WorkSession(
        id: 'sess-1',
        taskId: 'task-session',
        startsAt: nowUtc.add(const Duration(minutes: 13)),
        endsAt: nowUtc.add(const Duration(minutes: 73)),
        outcome: SessionOutcome.upcoming,
        createdAt: nowUtc,
        updatedAt: nowUtc,
      );

      final items = ReminderEvaluator.evaluateCore(
        nowLocal: nowLocal,
        tasks: [customTask, staleTask, completedTask, sessionTask],
        events: const [],
        sessions: [upcomingSession],
        notificationSettings: const NotificationSettings(),
        snoozed: const [],
        isZh: false,
      );

      expect(items.map((e) => e.sourceId), ['task-custom', 'task-session']);
      expect(items.first.kind, ReminderKind.task);
      expect(items.first.urgent, isTrue);
      expect(items.first.canComplete, isTrue);
      expect(items.last.kind, ReminderKind.session);
      expect(items.last.body, contains('15 min'));
    });

    test('evaluates non-cancelled event reminders and skips cancelled ones', () {
      final nowLocal = DateTime(2026, 6, 15, 13, 50);
      final nowUtc = nowLocal.toUtc();
      final activeEvent = FixedEvent(
        id: 'evt-1',
        title: 'Architecture sync',
        notes: '',
        startsAt: nowUtc.add(const Duration(minutes: 10)),
        endsAt: nowUtc.add(const Duration(minutes: 40)),
        createdAt: nowUtc,
        updatedAt: nowUtc,
        reminderMinutes: 10,
        nominalDate: '2026-06-15',
      );
      final cancelledEvent = FixedEvent(
        id: 'evt-2',
        title: 'Cancelled sync',
        notes: '',
        startsAt: nowUtc.add(const Duration(minutes: 10)),
        endsAt: nowUtc.add(const Duration(minutes: 40)),
        createdAt: nowUtc,
        updatedAt: nowUtc,
        reminderMinutes: 10,
        cancelled: true,
        nominalDate: '2026-06-15',
      );

      final items = ReminderEvaluator.evaluateCore(
        nowLocal: nowLocal,
        tasks: const [],
        events: [activeEvent, cancelledEvent],
        sessions: const [],
        notificationSettings: const NotificationSettings(),
        snoozed: const [],
        isZh: true,
      );

      expect(items, hasLength(1));
      expect(items.single.kind, ReminderKind.event);
      expect(items.single.sourceId, 'evt-1');
      expect(items.single.nominalDate, '2026-06-15');
      expect(items.single.canComplete, isFalse);
      expect(items.single.canOpen, isTrue);
    });

    test('evaluates daily due and summary notifications within 60-minute window', () {
      final nowLocal = DateTime(2026, 6, 15, 9, 20);
      final nowUtc = nowLocal.toUtc();
      final dueTask = LifeTask(
        id: 'due-1',
        title: 'Pay invoice',
        notes: '',
        status: TaskStatus.notStarted,
        priority: 2,
        scheduledDate: '2026-06-15',
        deadlineDate: '2026-06-15',
        createdAt: nowUtc,
        updatedAt: nowUtc,
      );

      final items = ReminderEvaluator.evaluateCore(
        nowLocal: nowLocal,
        tasks: [dueTask],
        events: const [],
        sessions: const [],
        notificationSettings: const NotificationSettings(
          dueReminders: true,
          dailySummary: true,
          localMinute: 9 * 60,
        ),
        snoozed: const [],
        isZh: false,
      );

      expect(items.map((e) => e.kind), [
        ReminderKind.dailyDue,
        ReminderKind.dailySummary,
      ]);
      expect(items.first.dailyKind, 'due');
      expect(items.first.dailyDay, '2026-06-15');
      expect(items.last.dailyKind, 'summary');
    });

    test('prioritizes due snoozed reminders ahead of regular items', () {
      final nowLocal = DateTime(2026, 6, 15, 10, 0);
      final nowUtc = nowLocal.toUtc();
      final snoozed = SnoozedReminder(
        reminder: ReminderItem(
          id: 'task:snoozed:1',
          kind: ReminderKind.task,
          title: 'Follow up',
          scheduledAtUtc: nowUtc.subtract(const Duration(minutes: 15)),
          sourceId: 'snoozed',
          canComplete: true,
        ),
        fireAtUtc: nowUtc.subtract(const Duration(seconds: 5)),
      );
      final futureSnooze = SnoozedReminder(
        reminder: ReminderItem(
          id: 'task:snoozed:2',
          kind: ReminderKind.task,
          title: 'Later',
          scheduledAtUtc: nowUtc,
          sourceId: 'later',
        ),
        fireAtUtc: nowUtc.add(const Duration(minutes: 5)),
      );

      final items = ReminderEvaluator.evaluateCore(
        nowLocal: nowLocal,
        tasks: const [],
        events: const [],
        sessions: const [],
        notificationSettings: const NotificationSettings(),
        snoozed: [snoozed, futureSnooze],
        isZh: false,
      );

      expect(items, hasLength(1));
      expect(items.single.id, 'task:snoozed:1');
      expect(items.single.isSnoozed, isTrue);
    });
  });

  group('ReminderEvaluator.evaluateHabits', () {
    test('fires Mon-Fri windowed interval reminders and skips lunch & weekends', () {
      // 2026-06-15 is a Monday.
      final createdUtc = DateTime.utc(2026, 6, 15, 0, 0);
      final habit = Habit(
        id: 'habit-work-health',
        title: '工作日健康提醒',
        notes: '',
        kind: HabitKind.minimum,
        target: 6,
        unit: '次',
        rule: RecurrenceRule(
          kind: RecurrenceKind.weekdays,
          startDate: '2026-06-15',
          weekdays: const {1, 2, 3, 4, 5},
        ),
        createdAt: createdUtc,
        updatedAt: createdUtc,
        reminderPlan: const HabitReminderPlan(
          enabled: true,
          windows: [
            HabitTimeWindow(9 * 60, 11 * 60 + 40),
            HabitTimeWindow(14 * 60, 18 * 60),
          ],
          rules: [
            HabitReminderRule(
              id: 'stand',
              mode: HabitReminderMode.interval,
              intervalMinutes: 45,
              label: '站起来活动',
            ),
            HabitReminderRule(
              id: 'water',
              mode: HabitReminderMode.interval,
              intervalMinutes: 60,
              label: '喝水',
            ),
          ],
        ),
      );

      // 09:46 Monday -> 09:45 stand-up fires; 10:00 water not yet due.
      final morning = ReminderEvaluator.evaluateHabits(
        nowLocal: DateTime(2026, 6, 15, 9, 46),
        habits: [habit],
        restDays: const [],
        entries: const [],
        isZh: true,
      );
      expect(morning, hasLength(1));
      expect(morning.single.kind, ReminderKind.habitInterval);
      expect(morning.single.title, '站起来活动');
      expect(morning.single.canComplete, isTrue);

      // 10:01 Monday -> 10:00 drink water fires.
      final tenAm = ReminderEvaluator.evaluateHabits(
        nowLocal: DateTime(2026, 6, 15, 10, 1),
        habits: [habit],
        restDays: const [],
        entries: const [],
        isZh: true,
      );
      expect(tenAm, hasLength(1));
      expect(tenAm.single.title, '喝水');

      // 12:30 Monday (lunch break outside windows) -> nothing fires.
      final lunch = ReminderEvaluator.evaluateHabits(
        nowLocal: DateTime(2026, 6, 15, 12, 30),
        habits: [habit],
        restDays: const [],
        entries: const [],
        isZh: true,
      );
      expect(lunch, isEmpty);

      // 14:46 Monday (afternoon window) -> 14:45 stand-up fires.
      final afternoon = ReminderEvaluator.evaluateHabits(
        nowLocal: DateTime(2026, 6, 15, 14, 46),
        habits: [habit],
        restDays: const [],
        entries: const [],
        isZh: true,
      );
      expect(afternoon, hasLength(1));
      expect(afternoon.single.title, '站起来活动');

      // Saturday 2026-06-20 09:46 -> weekend skipped.
      final saturday = ReminderEvaluator.evaluateHabits(
        nowLocal: DateTime(2026, 6, 20, 9, 46),
        habits: [habit],
        restDays: const [],
        entries: const [],
        isZh: true,
      );
      expect(saturday, isEmpty);
    });
  });

  group('ReminderPreferenceStore & ReminderStateStore', () {
    test('round-trips preferences and runtime state atomically and prunes old days', () async {
      final dir = await Directory.systemTemp.createTemp('reminder-stores-');
      try {
        final prefStore = ReminderPreferenceStore(
          File('${dir.path}/reminder-preferences.json'),
        );
        const prefs = ReminderPreferences(
          naviFlyoutEnabled: false,
          playSound: false,
          wakeWindowWhenBackground: true,
          defaultSnoozeMinutes: 15,
          flyoutCorner: ReminderFlyoutCorner.bottomRight,
        );
        await prefStore.save(prefs);
        final loadedPrefs = await prefStore.load();
        expect(loadedPrefs.naviFlyoutEnabled, isFalse);
        expect(loadedPrefs.playSound, isFalse);
        expect(loadedPrefs.wakeWindowWhenBackground, isTrue);
        expect(loadedPrefs.defaultSnoozeMinutes, 15);
        expect(loadedPrefs.flyoutCorner, ReminderFlyoutCorner.bottomRight);

        final stateStore = ReminderStateStore(
          File('${dir.path}/reminder-state.json'),
        );
        final state = ReminderRuntimeState(
          claimedHabitSlots: const {
            'habit:old': '2026-06-10',
            'habit:today': '2026-06-15',
          },
          snoozed: [
            SnoozedReminder(
              reminder: ReminderItem(
                id: 'task:1:t',
                kind: ReminderKind.task,
                title: 'Saved snooze',
                scheduledAtUtc: DateTime.utc(2026, 6, 15, 10, 0),
                sourceId: '1',
                canComplete: true,
              ),
              fireAtUtc: DateTime.utc(2026, 6, 15, 10, 10),
            ),
          ],
        );
        await stateStore.save(state);
        final loadedState = (await stateStore.load()).pruned('2026-06-14');
        expect(loadedState.claimedHabitSlots, {'habit:today': '2026-06-15'});
        expect(loadedState.snoozed, hasLength(1));
        expect(loadedState.snoozed.single.reminder.title, 'Saved snooze');
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  group('SQLite atomic reminder claims', () {
    test('claims task, event, and daily reminders at most once', () async {
      final db = AppDatabase(NativeDatabase.memory());
      try {
        final repo = LifeRepository(db);
        final task = await repo.addTask(const TaskDraft(title: 'Claimed task'));
        final trigger = DateTime.utc(2026, 6, 15, 10, 0);
        expect(await repo.claimTaskReminder(task.id, trigger), isTrue);
        expect(await repo.claimTaskReminder(task.id, trigger), isFalse);

        final event = await repo.addEvent(
          EventDraft(
            title: 'Standup',
            startsAt: DateTime.utc(2026, 6, 15, 11, 0),
            endsAt: DateTime.utc(2026, 6, 15, 11, 30),
            reminderMinutes: 10,
          ),
        );
        expect(
          await repo.claimEventReminder(
            event.id,
            '2026-06-15',
            DateTime.utc(2026, 6, 15, 11, 0),
          ),
          isTrue,
        );
        expect(
          await repo.claimEventReminder(
            event.id,
            '2026-06-15',
            DateTime.utc(2026, 6, 15, 11, 0),
          ),
          isFalse,
        );

        expect(await repo.claimDailyNotification('due', '2026-06-15'), isTrue);
        expect(await repo.claimDailyNotification('due', '2026-06-15'), isFalse);
        expect(
          await repo.claimDailyNotification('summary', '2026-06-15'),
          isTrue,
        );
      } finally {
        await db.close();
      }
    });

    test('deduplicates against .NET 7-digit ISO-8601 rows written by TodoNaviWidget.exe', () async {
      expect(
        formatDotNetUtcO(DateTime.utc(2026, 12, 2, 9, 0, 0)),
        '2026-12-02T09:00:00.0000000Z',
      );
      expect(
        formatDotNetUtcO(DateTime.utc(2026, 12, 2, 9, 0, 0, 123, 456)),
        '2026-12-02T09:00:00.1234560Z',
      );

      final db = AppDatabase(NativeDatabase.memory());
      try {
        final repo = LifeRepository(db);
        final task = await repo.addTask(const TaskDraft(title: 'Companion claimed'));
        final triggerUtc = DateTime.utc(2026, 12, 2, 9, 0, 0);
        // Simulate TodoNaviWidget.exe claiming first with .ToString("O").
        await db.customStatement(
          'INSERT INTO task_reminder_deliveries (task_id, trigger_at, delivered_at) '
          "VALUES (?, '2026-12-02T09:00:00.0000000Z', '2026-12-02T09:00:01.0000000Z')",
          [task.id],
        );
        expect(await repo.claimTaskReminder(task.id, triggerUtc), isFalse);

        final event = await repo.addEvent(
          EventDraft(
            title: 'Companion event',
            startsAt: DateTime.utc(2026, 12, 2, 10, 0, 0),
            endsAt: DateTime.utc(2026, 12, 2, 11, 0, 0),
            reminderMinutes: 10,
          ),
        );
        await db.customStatement(
          'INSERT INTO event_reminder_deliveries '
          '(id, event_id, nominal_date, starts_at, delivered_at) '
          "VALUES ('companion-row', ?, '2026-12-02', '2026-12-02T10:00:00.0000000Z', '2026-12-02T09:50:00.0000000Z')",
          [event.id],
        );
        expect(
          await repo.claimEventReminder(
            event.id,
            '2026-12-02',
            DateTime.utc(2026, 12, 2, 10, 0, 0),
          ),
          isFalse,
        );

        // Newly claimed task row stores exact 7-digit UTC format.
        final secondTrigger = DateTime.utc(2026, 12, 2, 11, 15, 0);
        expect(await repo.claimTaskReminder(task.id, secondTrigger), isTrue);
        final rows = await db
            .customSelect(
              'SELECT trigger_at FROM task_reminder_deliveries WHERE task_id = ? ORDER BY trigger_at',
              variables: [Variable.withString(task.id)],
            )
            .get();
        expect(
          rows.map((r) => r.read<String>('trigger_at')),
          ['2026-12-02T09:00:00.0000000Z', '2026-12-02T11:15:00.0000000Z'],
        );
      } finally {
        await db.close();
      }
    });
  });
}
