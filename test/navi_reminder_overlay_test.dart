import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/app/app_controller.dart';
import 'package:life_manager/app/reminder_coordinator.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/data/reminder_preference_store.dart';
import 'package:life_manager/domain/appearance.dart';
import 'package:life_manager/domain/models.dart';
import 'package:life_manager/domain/notifications.dart';
import 'package:life_manager/domain/reminders.dart';
import 'package:life_manager/features/ai/navi_stage.dart';
import 'package:life_manager/features/reminders/navi_reminder_overlay.dart';
import 'package:life_manager/features/settings/notification_dialog.dart';
import 'package:life_manager/features/widget/native_widget_service.dart';
import 'package:life_manager/theme/onetake_theme.dart';

import 'test_locale.dart';

void main() {
  useEnglishTestLocale();

  testWidgets(
    'NaviReminderOverlay shows reminder card and handles Done, Snooze, Open, Dismiss',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 700));
      final dir = Directory.systemTemp.createTempSync('navi-overlay-test-');
      final db = AppDatabase(NativeDatabase.memory());
      final repo = LifeRepository(db);
      final controller = AppController(repo);
      final now = DateTime.now();
      final coordinator = ReminderCoordinator(
        appController: controller,
        preferenceStore: ReminderPreferenceStore(
          File('${dir.path}/prefs.json'),
        ),
        stateStore: ReminderStateStore(File('${dir.path}/state.json')),
        clock: () => now,
        disableTimerOverride: true,
      );
      final opened = <ReminderItem>[];
      try {
        await tester.runAsync(() async {
          await controller.addTask(
            TaskDraft(
              title: 'Prepare sprint demo',
              notification: TaskNotification(
                mode: 'custom',
                at: now.toUtc().subtract(const Duration(minutes: 1)),
              ),
            ),
          );
          await controller.addEvent(
            EventDraft(
              title: 'Design review',
              startsAt: now.toUtc().add(const Duration(minutes: 10)),
              endsAt: now.toUtc().add(const Duration(minutes: 40)),
              reminderMinutes: 10,
            ),
          );
          await coordinator.initialize();
          await coordinator.checkNow();
        });

        final theme = ThemeData(
          useMaterial3: true,
          extensions: [
            OnetakeTheme.fromPalette(
              Brightness.light,
              const ThemeCustomization().light,
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appControllerProvider.overrideWith((ref) => controller),
              reminderCoordinatorProvider.overrideWith((ref) => coordinator),
            ],
            child: MaterialApp(
              theme: theme,
              home: Scaffold(
                body: NaviStageHost(
                  inAiView: false,
                  child: Stack(
                    children: [
                      const Center(child: Text('Workspace content')),
                      Positioned.fill(
                        child: NaviReminderOverlay(
                          onOpenReminder: opened.add,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Prepare sprint demo'), findsOneWidget);
        expect(find.text('+1'), findsOneWidget);
        expect(find.text('Done'), findsOneWidget);
        expect(find.text('Snooze 10m'), findsOneWidget);

        // Tap Done to complete the task and advance to the event reminder.
        await tester.tap(find.text('Done'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pumpAndSettle();

        expect(controller.tasks.single.status, TaskStatus.completed);
        expect(find.text('Design review'), findsOneWidget);
        expect(find.text('Open'), findsOneWidget);

        // Tap Open to navigate to the event and dismiss the flyout.
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(opened, hasLength(1));
        expect(opened.single.title, 'Design review');
        expect(coordinator.activeReminder, isNull);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() => db.close());
        dir.deleteSync(recursive: true);
        await tester.binding.setSurfaceSize(null);
      }
    },
  );

  testWidgets(
    'NotificationDialog allows configuring Navi flyout and saving even without companion exe',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 720));
      final dir = Directory.systemTemp.createTempSync('notif-dialog-navi-');
      final db = AppDatabase(NativeDatabase.memory());
      final repo = LifeRepository(db);
      final controller = AppController(repo);
      final coordinator = ReminderCoordinator(
        appController: controller,
        preferenceStore: ReminderPreferenceStore(
          File('${dir.path}/prefs.json'),
        ),
        stateStore: ReminderStateStore(File('${dir.path}/state.json')),
        disableTimerOverride: true,
      );
      try {
        await tester.runAsync(() => coordinator.initialize());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appControllerProvider.overrideWith((ref) => controller),
              reminderCoordinatorProvider.overrideWith((ref) => coordinator),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => FilledButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => NotificationDialog(
                        service: NativeWidgetService(
                          widgetExecutable: 'missing-companion.exe',
                        ),
                      ),
                    ),
                    child: const Text('Open settings'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open settings'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();

        await tester.scrollUntilVisible(
          find.text('Wake window when in background'),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Enable Navi flyout'), findsOneWidget);
        expect(find.text('Test Navi Reminder'), findsOneWidget);

        await tester.tap(find.text('Wake window when in background'));
        await tester.pump();
        await tester.tap(find.text('Save'));
        final prefsFile = File('${dir.path}/prefs.json');
        for (var i = 0; i < 20 && !prefsFile.existsSync(); i++) {
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        await tester.pumpAndSettle();

        expect(coordinator.preferences.wakeWindowWhenBackground, isTrue);
        expect(prefsFile.existsSync(), isTrue);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() => db.close());
        if (dir.existsSync()) dir.deleteSync(recursive: true);
        await tester.binding.setSurfaceSize(null);
      }
    },
  );

  testWidgets(
    'NaviReminderOverlay transitions cleanly between queued reminders with active AnimatedSwitcher overlap (no duplicate GlobalKey)',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 700));
      final dir = Directory.systemTemp.createTempSync('navi-overlay-anim-');
      final db = AppDatabase(NativeDatabase.memory());
      final repo = LifeRepository(db);
      final controller = AppController(repo);
      final now = DateTime.now();
      final coordinator = ReminderCoordinator(
        appController: controller,
        preferenceStore: ReminderPreferenceStore(
          File('${dir.path}/prefs.json'),
        ),
        stateStore: ReminderStateStore(File('${dir.path}/state.json')),
        clock: () => now,
        disableTimerOverride: true,
      );
      try {
        await tester.runAsync(() async {
          await controller.addTask(
            TaskDraft(
              title: 'First queued task',
              notification: TaskNotification(
                mode: 'custom',
                at: now.toUtc().subtract(const Duration(minutes: 2)),
              ),
            ),
          );
          await controller.addTask(
            TaskDraft(
              title: 'Second queued task',
              notification: TaskNotification(
                mode: 'custom',
                at: now.toUtc().subtract(const Duration(minutes: 1)),
              ),
            ),
          );
          await coordinator.initialize();
          await coordinator.checkNow();
        });

        final theme = ThemeData(
          useMaterial3: true,
          extensions: [
            OnetakeTheme.fromPalette(
              Brightness.light,
              const ThemeCustomization().light,
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appControllerProvider.overrideWith((ref) => controller),
              reminderCoordinatorProvider.overrideWith((ref) => coordinator),
            ],
            child: MaterialApp(
              theme: theme,
              home: Scaffold(
                body: NaviStageHost(
                  inAiView: false,
                  child: Stack(
                    children: [
                      const Center(child: Text('Workspace content')),
                      Positioned.fill(
                        child: NaviReminderOverlay(
                          enableTransitionsInTest: true,
                          onOpenReminder: (_) {},
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('First queued task'), findsOneWidget);

        // Dismiss #1 so #2 enters while #1 is mid-exit inside AnimatedSwitcher!
        coordinator.dismissActive();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);

        // Trigger a preview while #2 is still transitioning in.
        coordinator.triggerPreviewReminder(isZh: false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);

        await tester.pumpAndSettle();
        expect(find.text('Hey! Time to stretch & drink water'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() => db.close());
        if (dir.existsSync()) dir.deleteSync(recursive: true);
        await tester.binding.setSurfaceSize(null);
      }
    },
  );
}
