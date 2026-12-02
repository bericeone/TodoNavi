import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/ai/changes/apply_service.dart';
import 'package:life_manager/ai/changes/change_draft.dart';
import 'package:life_manager/ai/changes/undo_service.dart';
import 'package:life_manager/ai/context/context_builder.dart';
import 'package:life_manager/ai/core/permission_policy.dart';
import 'package:life_manager/ai/core/tool_executor.dart';
import 'package:life_manager/ai/core/tool_registry.dart';
import 'package:life_manager/ai/providers/model_provider.dart';
import 'package:life_manager/ai/storage/ai_operation_log.dart';
import 'package:life_manager/ai/tools/draft_tools.dart';
import 'package:life_manager/ai/tools/habit_tools.dart';
import 'package:life_manager/ai/tools/read_tools.dart';
import 'package:life_manager/app/app_controller.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/domain/appearance.dart';
import 'package:life_manager/domain/habits.dart';
import 'package:life_manager/features/ai/ai_change_preview.dart';
import 'package:life_manager/l10n/app_locale.dart';
import 'package:life_manager/theme/onetake_theme.dart';

void main() {
  const allowDrafts = PermissionContext(
    aiEnabled: true,
    appLocked: false,
    allowDraftTools: true,
  );

  ToolInvocationContext makeContext({DateTime? now}) => ToolInvocationContext(
    now: now ?? DateTime(2026, 12, 2, 10, 0), // Wednesday
    sendNotes: true,
    cancelToken: ModelCancelToken(),
  );

  test(
    'End-to-end workday routine habit: draft, apply, list, schedule expansion, update, archive, and undo',
    () async {
      final dir = Directory.systemTemp.createTempSync('todorbit-ai-habit-');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repository = LifeRepository(db);
      final controller = AppController(repository);
      await controller.setLanguage(AppLanguage.zh);
      await controller.refresh();
      final log = AiOperationLog(File('${dir.path}/ai-operation-log.json'));

      ToolExecutor buildExecutor(ChangeDraftBuilder builder) {
        final registry = ToolRegistry();
        final source = AppControllerReadDataSource(controller);
        registerReadTools(registry, source);
        registerDraftTools(registry, source, builder);
        return ToolExecutor(registry: registry);
      }

      // 1. System prompt includes habit & routine reminder guidance.
      final systemMsg = const ContextBuilder().buildSystemMessage(
        AppControllerReadDataSource(controller),
        now: DateTime(2026, 12, 2, 10, 0),
      );
      expect(systemMsg.content, contains('draft_create_habit'));
      expect(systemMsg.content, contains('09:00–11:40'));

      // 2. User scenario: Mon-Fri 09:00-11:40 & 14:00-18:00, stand up every 45m & drink water every 60m.
      final createBuilder = ChangeDraftBuilder(
        clock: () => DateTime.utc(2026, 12, 2, 2, 0),
      );
      final createExecutor = buildExecutor(createBuilder);

      final createRes = await createExecutor.execute(
        call: ToolCall(
          id: 'h1',
          name: 'draft_create_habit',
          argumentsJson: jsonEncode({
            'title': '工作日健康提醒',
            'notes': '周一到周五上班期间定时站起来活动和喝水',
            'kind': 'binary',
            'schedule_kind': 'weekdays',
            'weekdays': [1, 2, 3, 4, 5],
            'active_windows': [
              {'start': '09:00', 'end': '11:40'},
              {'start': '14:00', 'end': '18:00'},
            ],
            'reminder_rules': [
              {
                'mode': 'interval',
                'interval_minutes': 45,
                'label': '站起来活动一下',
              },
              {
                'mode': 'interval',
                'interval_minutes': 60,
                'label': '记得喝水',
              },
            ],
          }),
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      );
      expect(createRes.ok, isTrue, reason: createRes.jsonContent);
      final createData =
          (jsonDecode(createRes.jsonContent) as Map<String, dynamic>)['data']
              as Map<String, dynamic>;
      expect(createData['applied'], isFalse);
      // 09:00-11:40 every 45m -> 09:45, 10:30, 11:15; every 60m -> 10:00, 11:00
      // 14:00-18:00 every 45m -> 14:45, 15:30, 16:15, 17:00, 17:45; every 60m -> 15:00, 16:00, 17:00, 18:00
      final previewTimes = (createData['preview_times'] as List).cast<String>();
      expect(
        previewTimes,
        containsAll([
          '09:45',
          '10:00',
          '10:30',
          '11:00',
          '11:15',
          '14:45',
          '15:00',
          '17:45',
          '18:00',
        ]),
      );

      // Must NOT have mutated SQLite before user confirmation.
      expect(await repository.habits(), isEmpty);

      // 3. Apply confirmed draft.
      final createDraft = createBuilder.freeze(runId: 'run-create');
      final applyService = ApplyService(
        controller: controller,
        operationLog: log,
        clock: () => DateTime.utc(2026, 12, 2, 2, 1),
      );
      final createApply = await applyService.apply(
        draft: createDraft,
        expectedDraftId: createDraft.id,
        expectedContentHash: createDraft.contentHash,
      );
      expect(createApply.ok, isTrue, reason: createApply.errorMessage);
      expect(controller.habits, hasLength(1));

      final createdHabit = controller.habits.single;
      expect(createdHabit.title, '工作日健康提醒');
      expect(createdHabit.rule.weekdays, {1, 2, 3, 4, 5});
      expect(createdHabit.reminderPlan.enabled, isTrue);
      expect(createdHabit.reminderPlan.windows.length, 2);
      expect(createdHabit.reminderPlan.rules.length, 2);

      // 4. Verify list_habits and get_habit return structured reminder data.
      final listRes = await createExecutor.execute(
        call: const ToolCall(
          id: 'l1',
          name: 'list_habits',
          argumentsJson: '{"keyword":"喝水"}',
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      );
      expect(listRes.ok, isTrue);
      final listPayload =
          (jsonDecode(listRes.jsonContent) as Map<String, dynamic>)['data']
              as Map<String, dynamic>;
      expect(listPayload['total_matched'], 1);

      final getRes = await createExecutor.execute(
        call: ToolCall(
          id: 'g1',
          name: 'get_habit',
          argumentsJson: jsonEncode({'habit_id': createdHabit.id}),
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      );
      expect(getRes.ok, isTrue);

      // 5. Verify HabitReminderSchedule expands Wed (active) and skips Sat (weekend).
      final wedOccurrences = HabitReminderSchedule.occurrencesInRange(
        habits: controller.habits,
        restDays: controller.habitRestDays,
        entries: controller.habitEntries,
        fromLocal: DateTime(2026, 12, 2, 0, 0),
        throughLocal: DateTime(2026, 12, 2, 23, 59),
      );
      // 8 slots for 45m + 6 slots for 60m = 14 total rule triggers
      expect(wedOccurrences.length, 14);
      expect(
        wedOccurrences.where((o) => o.message == '站起来活动一下').length,
        8,
      );
      expect(wedOccurrences.where((o) => o.message == '记得喝水').length, 6);

      final satOccurrences = HabitReminderSchedule.occurrencesInRange(
        habits: controller.habits,
        restDays: controller.habitRestDays,
        entries: controller.habitEntries,
        fromLocal: DateTime(2026, 12, 5, 0, 0), // Saturday
        throughLocal: DateTime(2026, 12, 5, 23, 59),
      );
      expect(satOccurrences, isEmpty);

      // 6. Update habit via AI (change stand-up interval to 30m and add fixed 09:00 rule).
      final updateBuilder = ChangeDraftBuilder(
        clock: () => DateTime.utc(2026, 12, 2, 2, 5),
      );
      final updateExecutor = buildExecutor(updateBuilder);
      final updateRes = await updateExecutor.execute(
        call: ToolCall(
          id: 'u1',
          name: 'draft_update_habit',
          argumentsJson: jsonEncode({
            'habit_id': createdHabit.id,
            'reminder_rules': [
              {
                'mode': 'interval',
                'interval_minutes': 30,
                'label': '站起来伸展',
              },
              {
                'mode': 'fixed',
                'local_time': '09:00',
                'label': '开始上班前先喝水',
              },
            ],
          }),
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      );
      expect(updateRes.ok, isTrue, reason: updateRes.jsonContent);
      final updateDraft = updateBuilder.freeze(runId: 'run-update');
      final updateApply = await applyService.apply(
        draft: updateDraft,
        expectedDraftId: updateDraft.id,
        expectedContentHash: updateDraft.contentHash,
      );
      expect(updateApply.ok, isTrue, reason: updateApply.errorMessage);
      expect(controller.habits.single.reminderPlan.rules.first.intervalMinutes, 30);
      // Preserved active_windows even though draft_update_habit didn't resend them!
      expect(controller.habits.single.reminderPlan.windows.length, 2);

      // 7. Undo update restores original 45m & 60m rules.
      final undoService = UndoService(
        controller: controller,
        operationLog: log,
        clock: () => DateTime.utc(2026, 12, 2, 2, 6),
      );
      final undoUpdate = await undoService.undo(updateDraft.id);
      expect(undoUpdate.ok, isTrue, reason: undoUpdate.errorMessage);
      expect(
        controller.habits.single.reminderPlan.rules
            .map((r) => r.intervalMinutes)
            .toList(),
        [45, 60],
      );

      // 8. Archive habit via AI, then undo archive.
      final archiveBuilder = ChangeDraftBuilder(
        clock: () => DateTime.utc(2026, 12, 2, 2, 7),
      );
      final archiveExecutor = buildExecutor(archiveBuilder);
      final archiveRes = await archiveExecutor.execute(
        call: ToolCall(
          id: 'a1',
          name: 'draft_archive_habit',
          argumentsJson: jsonEncode({
            'habit_id': createdHabit.id,
            'archived': true,
          }),
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      );
      expect(archiveRes.ok, isTrue);
      final archiveDraft = archiveBuilder.freeze(runId: 'run-archive');
      expect(
        (await applyService.apply(
          draft: archiveDraft,
          expectedDraftId: archiveDraft.id,
          expectedContentHash: archiveDraft.contentHash,
        )).ok,
        isTrue,
      );
      expect(controller.habits.single.archivedAt, isNotNull);

      expect((await undoService.undo(archiveDraft.id)).ok, isTrue);
      expect(controller.habits.single.archivedAt, isNull);
    },
  );

  test(
    'Weekend start_date auto-snaps for Mon-Fri habit and invalid reminder plans are rejected',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final controller = AppController(LifeRepository(db));
      await controller.setLanguage(AppLanguage.zh);
      await controller.refresh();

      final builder = ChangeDraftBuilder();
      final registry = ToolRegistry();
      final source = AppControllerReadDataSource(controller);
      registerHabitDraftTools(registry, source, builder);
      final executor = ToolExecutor(registry: registry);

      // Saturday 2026-12-05 -> Mon-Fri habit should auto-snap to Monday 2026-12-07.
      final weekendRes = await executor.execute(
        call: ToolCall(
          id: 'w1',
          name: 'draft_create_habit',
          argumentsJson: jsonEncode({
            'title': '工作日喝水',
            'schedule_kind': 'weekdays',
            'weekdays': [1, 2, 3, 4, 5],
            'active_windows': [
              {'start': '09:00', 'end': '11:40'},
            ],
            'reminder_rules': [
              {'mode': 'interval', 'interval_minutes': 60},
            ],
          }),
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(now: DateTime(2026, 12, 5, 11, 0)),
      );
      expect(weekendRes.ok, isTrue, reason: weekendRes.jsonContent);
      final data =
          (jsonDecode(weekendRes.jsonContent) as Map<String, dynamic>)['data']
              as Map<String, dynamic>;
      expect(data['start_date'], '2026-12-07');
      expect(data['warnings'], isNotEmpty);

      // Interval rule without any active_windows must fail cleanly before drafting.
      final missingWindow = await executor.execute(
        call: ToolCall(
          id: 'w2',
          name: 'draft_create_habit',
          argumentsJson: jsonEncode({
            'title': 'Bad interval',
            'reminder_rules': [
              {'mode': 'interval', 'interval_minutes': 30},
            ],
          }),
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      );
      expect(missingWindow.ok, isFalse);
      expect(missingWindow.errorCode, 'invalid_reminder_plan');

      // Overlapping active_windows must fail cleanly before drafting.
      final overlapWindow = await executor.execute(
        call: ToolCall(
          id: 'w3',
          name: 'draft_create_habit',
          argumentsJson: jsonEncode({
            'title': 'Overlapping',
            'active_windows': [
              {'start': '09:00', 'end': '12:00'},
              {'start': '11:30', 'end': '14:00'},
            ],
          }),
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      );
      expect(overlapWindow.ok, isFalse);
      expect(overlapWindow.errorCode, 'invalid_reminder_plan');
    },
  );

  test(
    'Undo of freshly AI-created habit removes unused habit cleanly',
    () async {
      final dir = Directory.systemTemp.createTempSync('todorbit-ai-habit-undo-');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final controller = AppController(LifeRepository(db));
      await controller.refresh();
      final log = AiOperationLog(File('${dir.path}/ai-operation-log.json'));

      final builder = ChangeDraftBuilder();
      final registry = ToolRegistry();
      registerHabitDraftTools(
        registry,
        AppControllerReadDataSource(controller),
        builder,
      );
      final executor = ToolExecutor(registry: registry);
      await executor.execute(
        call: ToolCall(
          id: 'c1',
          name: 'draft_create_habit',
          argumentsJson: jsonEncode({
            'title': '临时测试习惯',
            'reminder_rules': [
              {'mode': 'fixed', 'local_time': '08:30'},
            ],
          }),
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      );
      final draft = builder.freeze(runId: 'run-undo-create');
      final apply = await ApplyService(
        controller: controller,
        operationLog: log,
      ).apply(
        draft: draft,
        expectedDraftId: draft.id,
        expectedContentHash: draft.contentHash,
      );
      expect(apply.ok, isTrue);
      expect(controller.habits, hasLength(1));

      final undo = await UndoService(
        controller: controller,
        operationLog: log,
      ).undo(draft.id);
      expect(undo.ok, isTrue, reason: undo.errorMessage);
      expect(controller.habits, isEmpty);
    },
  );

  testWidgets('AiChangePreview renders habit schedule, windows, and reminder rules', (
    tester,
  ) async {
    AppLocale.current = AppLanguage.zh;
    final plan = HabitReminderPlan(
      enabled: true,
      windows: const [
        HabitTimeWindow(540, 700),
        HabitTimeWindow(840, 1080),
      ],
      rules: const [
        HabitReminderRule(
          id: 'r1',
          mode: HabitReminderMode.interval,
          intervalMinutes: 45,
          label: '站起来活动',
        ),
        HabitReminderRule(
          id: 'r2',
          mode: HabitReminderMode.interval,
          intervalMinutes: 60,
          label: '喝水',
        ),
      ],
    );
    final draft = ChangeDraft(
      id: 'habit-draft',
      runId: 'run-preview',
      createdAt: DateTime(2026, 12, 2),
      items: [
        ChangeItem(
          id: 'd1',
          kind: ChangeKind.createHabit,
          title: '工作日健康提醒',
          targetType: 'habit',
          after: {
            'title': '工作日健康提醒',
            'notes': '',
            'kind': 'binary',
            'target': null,
            'unit': '',
            'schedule_kind': 'weekdays',
            'start_date': '2026-12-02',
            'interval': 1,
            'weekdays': const [1, 2, 3, 4, 5],
            'end_date': null,
            'reminder_plan': plan.toJson(),
            'preview_times': const ['09:45', '10:00', '10:30'],
          },
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: [
            OnetakeTheme.fromPalette(Brightness.light, ThemePalette.light),
          ],
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: AiChangePreview(
              draft: draft,
              status: AiDraftUiStatus.pending,
              onConfirm: (_, {required highRiskConfirmed}) async {},
              onReject: () {},
              onUndo: () async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('新建习惯'), findsOneWidget);
    expect(find.text('工作日健康提醒'), findsOneWidget);
    expect(find.textContaining('09:00–11:40, 14:00–18:00'), findsOneWidget);
    expect(find.textContaining('每 45 分钟（站起来活动）'), findsOneWidget);
    expect(find.textContaining('每 60 分钟（喝水）'), findsOneWidget);
    expect(find.textContaining('09:45, 10:00, 10:30'), findsOneWidget);
  });
}
