import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/app/app_controller.dart';
import 'package:life_manager/app/reminder_coordinator.dart';
import 'package:life_manager/app/sound_service.dart';
import 'package:life_manager/app/window_attention_service.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/data/reminder_preference_store.dart';
import 'package:life_manager/domain/habits.dart';
import 'package:life_manager/domain/models.dart';
import 'package:life_manager/domain/notifications.dart';
import 'package:life_manager/domain/recurrence.dart';
import 'package:life_manager/domain/reminders.dart';

class _FakeSoundBackend implements SoundBackend {
  final played = <String>[];

  @override
  Future<void> play(String assetName, double volume) async {
    played.add(assetName);
  }

  @override
  Future<void> stopAll() async {}
}

class _FakeWindowAttentionBackend implements WindowAttentionBackend {
  _FakeWindowAttentionBackend({this.state = const HostWindowState()});

  HostWindowState state;
  int flashCount = 0;
  int wakeCount = 0;

  @override
  Future<HostWindowState> getWindowState() async => state;

  @override
  Future<bool> flashTaskbar() async {
    flashCount++;
    return true;
  }

  @override
  Future<bool> bringToFront() async {
    wakeCount++;
    return true;
  }
}

void main() {
  test('delivers due task once, plays sound, flashes taskbar, and completes task', () async {
    final dir = await Directory.systemTemp.createTemp('reminder-coord-');
    final db = AppDatabase(NativeDatabase.memory());
    final repo = LifeRepository(db);
    final appController = AppController(repo);
    var now = DateTime(2026, 6, 15, 10, 0);
    final soundBackend = _FakeSoundBackend();
    final soundService = SoundService(
      backend: soundBackend,
      clock: () => now,
      testSilenceOverride: false,
    );
    final attentionBackend = _FakeWindowAttentionBackend(
      state: const HostWindowState(focused: false, minimized: true),
    );
    final attention = WindowAttentionService(
      backend: attentionBackend,
      testSilenceOverride: false,
    );
    final coordinator = ReminderCoordinator(
      appController: appController,
      soundService: soundService,
      windowAttention: attention,
      preferenceStore: ReminderPreferenceStore(File('${dir.path}/prefs.json')),
      stateStore: ReminderStateStore(File('${dir.path}/state.json')),
      clock: () => now,
      disableTimerOverride: true,
    );
    try {
      await appController.addTask(
        TaskDraft(
          title: 'Send status update',
          notification: TaskNotification(
            mode: 'custom',
            at: now.toUtc().subtract(const Duration(minutes: 1)),
          ),
        ),
      );
      await coordinator.initialize();

      final first = await coordinator.checkNow();
      expect(first, hasLength(1));
      expect(coordinator.activeReminder?.title, 'Send status update');
      expect(soundBackend.played, contains('navi_fly_in'));
      expect(attentionBackend.flashCount, 1);
      expect(attentionBackend.wakeCount, 0);

      // Re-checking must not duplicate the claimed reminder.
      final second = await coordinator.checkNow();
      expect(second, isEmpty);

      // Complete from Navi card marks the task completed.
      await coordinator.completeActive();
      expect(coordinator.activeReminder, isNull);
      expect(appController.tasks.single.status, TaskStatus.completed);
    } finally {
      coordinator.dispose();
      appController.dispose();
      await db.close();
      await dir.delete(recursive: true);
    }
  });

  test('snoozes reminder persistently and re-fires when clock advances, waking window if enabled', () async {
    final dir = await Directory.systemTemp.createTemp('reminder-snooze-');
    final db = AppDatabase(NativeDatabase.memory());
    final repo = LifeRepository(db);
    final appController = AppController(repo);
    var now = DateTime(2026, 6, 15, 10, 0);
    final attentionBackend = _FakeWindowAttentionBackend(
      state: const HostWindowState(focused: false, minimized: false),
    );
    final attention = WindowAttentionService(
      backend: attentionBackend,
      testSilenceOverride: false,
    );
    final coordinator = ReminderCoordinator(
      appController: appController,
      windowAttention: attention,
      preferenceStore: ReminderPreferenceStore(File('${dir.path}/prefs.json')),
      stateStore: ReminderStateStore(File('${dir.path}/state.json')),
      clock: () => now,
      disableTimerOverride: true,
    );
    try {
      await coordinator.initialize();
      await coordinator.updatePreferences(
        const ReminderPreferences(wakeWindowWhenBackground: true),
      );
      await appController.addTask(
        TaskDraft(
          title: 'Review PR',
          notification: TaskNotification(
            mode: 'custom',
            at: now.toUtc().subtract(const Duration(seconds: 30)),
          ),
        ),
      );

      await coordinator.checkNow();
      expect(coordinator.activeReminder?.title, 'Review PR');
      expect(attentionBackend.wakeCount, 1);

      await coordinator.snoozeActive(const Duration(minutes: 10));
      expect(coordinator.activeReminder, isNull);

      // Not due after 5 minutes.
      now = now.add(const Duration(minutes: 5));
      expect(await coordinator.checkNow(), isEmpty);

      // Fires again at 10 minutes with isSnoozed == true.
      now = now.add(const Duration(minutes: 5));
      final refired = await coordinator.checkNow();
      expect(refired, hasLength(1));
      expect(coordinator.activeReminder?.title, 'Review PR');
      expect(coordinator.activeReminder?.isSnoozed, isTrue);
    } finally {
      coordinator.dispose();
      appController.dispose();
      await db.close();
      await dir.delete(recursive: true);
    }
  });

  test('triggerPreviewReminder queues immediately and dismiss clears it', () async {
    final dir = await Directory.systemTemp.createTemp('reminder-preview-');
    final db = AppDatabase(NativeDatabase.memory());
    final repo = LifeRepository(db);
    final appController = AppController(repo);
    final coordinator = ReminderCoordinator(
      appController: appController,
      preferenceStore: ReminderPreferenceStore(File('${dir.path}/prefs.json')),
      stateStore: ReminderStateStore(File('${dir.path}/state.json')),
      disableTimerOverride: true,
    );
    try {
      await coordinator.initialize();
      coordinator.triggerPreviewReminder(isZh: false);
      expect(coordinator.activeReminder?.kind, ReminderKind.preview);
      coordinator.dismissActive();
      expect(coordinator.activeReminder, isNull);
    } finally {
      coordinator.dispose();
      appController.dispose();
      await db.close();
      await dir.delete(recursive: true);
    }
  });

  test('delivers habit interval reminder, deduplicates slot, and increments minimum habit on check-in', () async {
    final dir = await Directory.systemTemp.createTemp('reminder-habit-');
    final db = AppDatabase(NativeDatabase.memory());
    final repo = LifeRepository(db);
    final appController = AppController(repo);
    var now = DateTime(2026, 6, 15, 9, 46); // Monday 09:46
    final coordinator = ReminderCoordinator(
      appController: appController,
      preferenceStore: ReminderPreferenceStore(File('${dir.path}/prefs.json')),
      stateStore: ReminderStateStore(File('${dir.path}/state.json')),
      clock: () => now,
      disableTimerOverride: true,
    );
    try {
      await appController.addHabit(
        HabitDraft(
          title: '喝水',
          kind: HabitKind.minimum,
          target: 6,
          unit: '杯',
          rule: RecurrenceRule(
            kind: RecurrenceKind.weekdays,
            startDate: '2026-06-15',
            weekdays: const {1, 2, 3, 4, 5},
          ),
          reminderPlan: const HabitReminderPlan(
            enabled: true,
            windows: [
              HabitTimeWindow(9 * 60, 11 * 60 + 40),
            ],
            rules: [
              HabitReminderRule(
                id: 'sip',
                mode: HabitReminderMode.interval,
                intervalMinutes: 45,
                label: '站起来喝口水',
              ),
            ],
          ),
        ),
      );
      await coordinator.initialize();

      final delivered = await coordinator.checkNow();
      expect(delivered, hasLength(1));
      expect(coordinator.activeReminder?.kind, ReminderKind.habitInterval);
      expect(coordinator.activeReminder?.title, '站起来喝口水');

      // Second check at 09:47 must not duplicate the 09:45 slot.
      now = DateTime(2026, 6, 15, 9, 47);
      expect(await coordinator.checkNow(), isEmpty);

      // Check-in logs value 1.0 for today.
      await coordinator.completeActive();
      expect(coordinator.activeReminder, isNull);
      expect(appController.habitEntries, hasLength(1));
      expect(appController.habitEntries.single.value, 1.0);

      // Next interval slot at 10:30 fires again and increments to 2.0!
      now = DateTime(2026, 6, 15, 10, 31);
      final nextDelivered = await coordinator.checkNow();
      expect(nextDelivered, hasLength(1));
      await coordinator.completeActive();
      expect(appController.habitEntries.single.value, 2.0);
    } finally {
      coordinator.dispose();
      appController.dispose();
      await db.close();
      await dir.delete(recursive: true);
    }
  });

  test('fires recurring event reminders on later occurrences and skips cancelled occurrences', () async {
    final dir = await Directory.systemTemp.createTemp('reminder-recurring-evt-');
    final db = AppDatabase(NativeDatabase.memory());
    final repo = LifeRepository(db);
    final appController = AppController(repo);
    // Series starts on 2026-06-15 at 10:00 local, repeating daily with 15m notice.
    var now = DateTime(2026, 6, 15, 9, 46);
    final coordinator = ReminderCoordinator(
      appController: appController,
      preferenceStore: ReminderPreferenceStore(File('${dir.path}/prefs.json')),
      stateStore: ReminderStateStore(File('${dir.path}/state.json')),
      clock: () => now,
      disableTimerOverride: true,
    );
    try {
      await appController.addEvent(
        EventDraft(
          title: 'Daily standup',
          startsAt: DateTime(2026, 6, 15, 10, 0).toUtc(),
          endsAt: DateTime(2026, 6, 15, 10, 15).toUtc(),
          reminderMinutes: 15,
          repeat: const EventRepeat(kind: EventRepeatKind.daily),
        ),
      );
      // Cancel the Day 2 (2026-06-16) occurrence.
      final day2Occurrences = await repo.eventOccurrences(
        '2026-06-16',
        '2026-06-16',
      );
      expect(day2Occurrences, hasLength(1));
      await appController.setEventOccurrenceCancelled(
        day2Occurrences.single,
        true,
      );
      await coordinator.initialize();

      // Day 2 (cancelled) must NOT fire.
      now = DateTime(2026, 6, 16, 9, 46);
      expect(await coordinator.checkNow(), isEmpty);

      // Day 3 (2026-06-17, later occurrence) MUST fire even though original
      // template started on 2026-06-15!
      now = DateTime(2026, 6, 17, 9, 46);
      final day3 = await coordinator.checkNow();
      expect(day3, hasLength(1));
      expect(day3.single.kind, ReminderKind.event);
      expect(day3.single.title, 'Daily standup');
      expect(day3.single.nominalDate, '2026-06-17');

      // Second check on Day 3 must not duplicate.
      now = DateTime(2026, 6, 17, 9, 47);
      expect(await coordinator.checkNow(), isEmpty);
    } finally {
      coordinator.dispose();
      appController.dispose();
      await db.close();
      await dir.delete(recursive: true);
    }
  });
}
