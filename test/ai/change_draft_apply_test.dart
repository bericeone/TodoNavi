import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/ai/changes/apply_service.dart';
import 'package:life_manager/ai/changes/change_draft.dart';
import 'package:life_manager/ai/changes/undo_service.dart';
import 'package:life_manager/ai/core/permission_policy.dart';
import 'package:life_manager/ai/core/tool_executor.dart';
import 'package:life_manager/ai/core/tool_registry.dart';
import 'package:life_manager/ai/providers/model_provider.dart';
import 'package:life_manager/ai/storage/ai_operation_log.dart';
import 'package:life_manager/ai/tools/draft_tools.dart';
import 'package:life_manager/ai/tools/read_tools.dart';
import 'package:life_manager/ai/tools/tool_result_codec.dart';
import 'package:life_manager/app/app_controller.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/domain/models.dart';
import 'package:life_manager/domain/scheduling_models.dart';

void main() {
  const allowDrafts = PermissionContext(
    aiEnabled: true,
    appLocked: false,
    allowDraftTools: true,
  );

  ToolInvocationContext makeContext({DateTime? now}) => ToolInvocationContext(
    now: now ?? DateTime(2026, 11, 26, 21, 30),
    sendNotes: false,
    cancelToken: ModelCancelToken(),
  );

  test(
    'ChangeDraft contentHash is stable and changes when selection changes',
    () {
      final builder = ChangeDraftBuilder(
        clock: () => DateTime.utc(2026, 11, 26),
      );
      final i1 = builder.add(
        kind: ChangeKind.createTask,
        title: 'Task A',
        after: const {'title': 'Task A'},
      );
      final i2 = builder.add(
        kind: ChangeKind.createTask,
        title: 'Task B',
        after: const {'title': 'Task B'},
      );
      final draft = builder.freeze(runId: 'run-1', draftId: 'draft-1');
      expect(draft.contentHash, draft.computeHash());
      expect(draft.items.length, 2);

      final onlyFirst = draft.withSelectedIds({i1.id});
      expect(onlyFirst.items.map((e) => e.id), [i1.id]);
      expect(onlyFirst.contentHash, isNot(draft.contentHash));
      expect(onlyFirst.id, draft.id);

      final onlySecond = draft.withSelectedIds({i2.id});
      expect(onlySecond.contentHash, isNot(onlyFirst.contentHash));
    },
  );

  test(
    'Draft tools validate inputs and never mutate SQLite before confirmation',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final controller = AppController(LifeRepository(db));
      await controller.refresh();

      final builder = ChangeDraftBuilder();
      final registry = ToolRegistry();
      final readSource = AppControllerReadDataSource(controller);
      registerReadTools(registry, readSource);
      registerDraftTools(registry, readSource, builder);
      final executor = ToolExecutor(registry: registry);

      // Invalid event range (ends_at <= starts_at) rejected before drafting.
      final badEvent = await executor.execute(
        call: const ToolCall(
          id: 'e1',
          name: 'draft_create_event',
          argumentsJson: '{"title":"Bad","starts_at":"2026-11-27T20:00:00+08:00","ends_at":"2026-11-27T19:00:00+08:00"}',
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      );
      expect(badEvent.ok, isFalse);
      expect(badEvent.errorCode, 'invalid_time_range');

      // Valid task & event draft returns applied:false and leaves DB empty.
      final okTask = await executor.execute(
        call: const ToolCall(
          id: 't1',
          name: 'draft_create_task',
          argumentsJson: '{"title":"New AI Task","scheduled_date":"2026-11-28","priority":2}',
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      );
      expect(okTask.ok, isTrue);
      final decoded = jsonDecode(okTask.jsonContent) as Map<String, dynamic>;
      expect((decoded['data'] as Map<String, dynamic>)['applied'], isFalse);

      final okEvent = await executor.execute(
        call: const ToolCall(
          id: 'e2',
          name: 'draft_create_event',
          argumentsJson: '{"title":"Study Flutter","starts_at":"2026-11-27T20:00:00+08:00","ends_at":"2026-11-27T21:00:00+08:00","reminder_minutes":10}',
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      );
      expect(okEvent.ok, isTrue);

      await controller.refresh();
      expect(controller.tasks, isEmpty);
      expect(controller.events, isEmpty);
      expect(builder.length, 2);
    },
  );

  test(
    'finds a free slot and applies an undoable session only after approval',
    () async {
      final dir = Directory.systemTemp.createTempSync('todorbit-ai-session-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repository = LifeRepository(db);
      final controller = AppController(repository);
      final task = await repository.addTask(const TaskDraft(title: 'Study'));
      final day = DateTime(2026, 11, 29);
      final atNine = DateTime(2026, 11, 29, 9);
      final atTen = DateTime(2026, 11, 29, 10);
      final atEleven = DateTime(2026, 11, 29, 11);
      await repository.addEvent(
        EventDraft(title: 'Busy', startsAt: atNine, endsAt: atTen),
      );
      await controller.refresh();
      controller.availability = AvailabilityPlan(
        weekly: {
          day.weekday: [const AvailabilityWindow(540, 660)],
        },
      );

      final builder = ChangeDraftBuilder();
      final source = AppControllerReadDataSource(controller);
      final registry = ToolRegistry();
      registerReadTools(registry, source);
      registerDraftTools(registry, source, builder);
      final executor = ToolExecutor(registry: registry);
      execute(String name, Map<String, Object> arguments) => executor.execute(
        call: ToolCall(
          id: name,
          name: name,
          argumentsJson: jsonEncode(arguments),
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      );
      final slots = await execute('find_free_slots', {
        'from': '2026-11-29',
        'through': '2026-11-29',
        'duration_minutes': 60,
      });
      expect(slots.ok, isTrue);
      final interval =
          (jsonDecode(slots.jsonContent)['data']['slots'] as List).single
              as Map<String, dynamic>;
      expect(DateTime.parse(interval['starts_at'] as String), atTen.toUtc());
      expect(DateTime.parse(interval['ends_at'] as String), atEleven.toUtc());

      final proposed = await execute('draft_schedule_session', {
        'task_id': task.id,
        'starts_at': ToolResultCodec.formatLocalDateTimeWithOffset(atTen),
        'ends_at': ToolResultCodec.formatLocalDateTimeWithOffset(atEleven),
      });
      expect(proposed.ok, isTrue);
      expect(await repository.sessions(), isEmpty);
      final draft = builder.freeze(runId: 'reserve');
      final log = AiOperationLog(File('${dir.path}/operations.json'));
      final applied =
          await ApplyService(controller: controller, operationLog: log).apply(
            draft: draft,
            expectedDraftId: draft.id,
            expectedContentHash: draft.contentHash,
          );
      expect(applied.ok, isTrue);
      expect((await repository.sessions()).single.taskId, task.id);
      expect(
        (await UndoService(
          controller: controller,
          operationLog: log,
        ).undo(draft.id)).ok,
        isTrue,
      );
      expect(await repository.sessions(), isEmpty);
    },
  );

  test('ApplyService & UndoService handle create, update, complete, trash, idempotency, staleness, and persistence', () async {
    final dir = Directory.systemTemp.createTempSync('todorbit-ai-apply-');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final dbFile = File('${dir.path}/life_manager.sqlite');
    final log = AiOperationLog(File('${dir.path}/ai-operation-log.json'));

    final db = AppDatabase(NativeDatabase(dbFile));
    final controller = AppController(LifeRepository(db));
    await controller.refresh();

    // Seed two duplicate tasks like the user's real DeepSeek scenario.
    await controller.addTask(
      const TaskDraft(
        title: '修改ui',
        scheduledDate: '2026-11-27',
        deadlineDate: '2026-11-28',
      ),
    );
    await controller.addTask(
      const TaskDraft(
        title: '修改ui',
        scheduledDate: '2026-11-27',
        deadlineDate: '2026-11-28',
      ),
    );
    final keepTask = controller.tasks[0];
    final trashTask = controller.tasks[1];

    // Draft: update keepTask dates + move trashTask to Trash + create a new event.
    final builder = ChangeDraftBuilder();
    final registry = ToolRegistry();
    final readSource = AppControllerReadDataSource(controller);
    registerDraftTools(registry, readSource, builder);
    final executor = ToolExecutor(registry: registry);

    // Ambiguous title lookup should error cleanly with candidate UUIDs.
    final ambiguous = await executor.execute(
      call: const ToolCall(
        id: 'amb',
        name: 'draft_update_task',
        argumentsJson: '{"task_id":"修改ui","scheduled_date":"2026-11-28"}',
      ),
      permissionContext: allowDrafts,
      invocationContext: makeContext(),
    );
    expect(ambiguous.ok, isFalse);
    expect(ambiguous.errorCode, 'ambiguous_target');

    expect(
      (await executor.execute(
        call: ToolCall(
          id: 'u1',
          name: 'draft_update_task',
          argumentsJson: jsonEncode({
            'task_id': keepTask.id,
            'scheduled_date': '2026-11-28',
            'deadline_date': '2026-11-29',
          }),
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      )).ok,
      isTrue,
    );
    expect(
      (await executor.execute(
        call: ToolCall(
          id: 'del1',
          name: 'draft_move_to_trash',
          argumentsJson: jsonEncode({
            'target_type': 'task',
            'target_id': trashTask.id,
          }),
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      )).ok,
      isTrue,
    );
    expect(
      (await executor.execute(
        call: const ToolCall(
          id: 'ev1',
          name: 'draft_create_event',
          argumentsJson: '{"title":"UI Review","starts_at":"2026-11-28T15:00:00+08:00","ends_at":"2026-11-28T16:00:00+08:00"}',
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      )).ok,
      isTrue,
    );

    final draft = builder.freeze(runId: 'run-1');
    final applyService = ApplyService(
      controller: controller,
      operationLog: log,
    );

    // High-risk draft without secondary confirmation must be rejected.
    final unconfirmed = await applyService.apply(
      draft: draft,
      expectedDraftId: draft.id,
      expectedContentHash: draft.contentHash,
      highRiskConfirmed: false,
    );
    expect(unconfirmed.ok, isFalse);
    expect(unconfirmed.errorCode, 'high_risk_not_confirmed');

    // Hash mismatch must be rejected.
    final wrongHash = await applyService.apply(
      draft: draft,
      expectedDraftId: draft.id,
      expectedContentHash: 'tampered',
      highRiskConfirmed: true,
    );
    expect(wrongHash.ok, isFalse);
    expect(wrongHash.errorCode, 'hash_mismatch');

    // Confirmed apply succeeds.
    final applied = await applyService.apply(
      draft: draft,
      expectedDraftId: draft.id,
      expectedContentHash: draft.contentHash,
      highRiskConfirmed: true,
    );
    expect(applied.ok, isTrue);
    expect(controller.tasks.length, 1);
    expect(controller.tasks.first.id, keepTask.id);
    expect(controller.tasks.first.scheduledDate, '2026-11-28');
    expect(controller.tasks.first.deadlineDate, '2026-11-29');
    expect(controller.trashItems.any((t) => t.id == trashTask.id), isTrue);
    expect(controller.events.any((e) => e.title == 'UI Review'), isTrue);

    // Duplicate apply of same draftId must be rejected (idempotency).
    final duplicate = await applyService.apply(
      draft: draft,
      expectedDraftId: draft.id,
      expectedContentHash: draft.contentHash,
      highRiskConfirmed: true,
    );
    expect(duplicate.ok, isFalse);
    expect(duplicate.errorCode, 'already_applied');

    // Reopen SQLite file to confirm persistence.
    await db.close();
    final db2 = AppDatabase(NativeDatabase(dbFile));
    addTearDown(db2.close);
    final controller2 = AppController(LifeRepository(db2));
    await controller2.refresh();
    expect(controller2.tasks.length, 1);
    expect(controller2.tasks.first.scheduledDate, '2026-11-28');
    expect(controller2.events.any((e) => e.title == 'UI Review'), isTrue);

    // Undo restores trashed task, reverts updated dates, and trashes created event!
    final undoService = UndoService(controller: controller2, operationLog: log);
    final undone = await undoService.undo(draft.id);
    expect(undone.ok, isTrue);
    expect(controller2.tasks.length, 2);
    final restoredKeep = controller2.tasks.firstWhere(
      (t) => t.id == keepTask.id,
    );
    expect(restoredKeep.scheduledDate, '2026-11-27');
    expect(restoredKeep.deadlineDate, '2026-11-28');
    expect(controller2.events.any((e) => e.title == 'UI Review'), isFalse);

    // Staleness guard: modifying task manually after preview causes apply rejection.
    final staleBuilder = ChangeDraftBuilder();
    final staleRegistry = ToolRegistry();
    registerDraftTools(
      staleRegistry,
      AppControllerReadDataSource(controller2),
      staleBuilder,
    );
    await ToolExecutor(registry: staleRegistry).execute(
      call: ToolCall(
        id: 'c1',
        name: 'draft_set_task_complete',
        argumentsJson: jsonEncode({'task_id': keepTask.id, 'completed': true}),
      ),
      permissionContext: allowDrafts,
      invocationContext: makeContext(),
    );
    final staleDraft = staleBuilder.freeze(runId: 'run-stale');

    // Simulate concurrent user edit before confirming draft.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final currentKeep = controller2.tasks.firstWhere(
      (t) => t.id == keepTask.id,
    );
    await controller2.updateTask(
      currentKeep,
      const TaskDraft(title: 'Manually edited title'),
    );
    final staleRes =
        await ApplyService(controller: controller2, operationLog: log).apply(
          draft: staleDraft,
          expectedDraftId: staleDraft.id,
          expectedContentHash: staleDraft.contentHash,
          highRiskConfirmed: true,
        );
    expect(staleRes.ok, isFalse);
    expect(staleRes.errorCode, 'stale_target');
  });

  test(
    'find_free_slots rounds current-day start time up to a 5-minute boundary',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repository = LifeRepository(db);
      final controller = AppController(repository);
      await controller.refresh();
      final day = DateTime(2026, 11, 29);
      controller.availability = AvailabilityPlan(
        weekly: {
          day.weekday: [const AvailabilityWindow(540, 660)],
        },
      );

      final registry = ToolRegistry();
      registerReadTools(registry, AppControllerReadDataSource(controller));
      final executor = ToolExecutor(registry: registry);

      final roundedRes = await executor.execute(
        call: ToolCall(
          id: 'slots-1',
          name: 'find_free_slots',
          argumentsJson: jsonEncode({
            'from': '2026-11-29',
            'through': '2026-11-29',
            'duration_minutes': 30,
          }),
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(
          now: DateTime(2026, 11, 29, 9, 3, 27, 400),
        ),
      );
      expect(roundedRes.ok, isTrue);
      final firstSlot =
          (jsonDecode(roundedRes.jsonContent)['data']['slots'] as List).first
              as Map<String, dynamic>;
      expect(
        DateTime.parse(firstSlot['starts_at'] as String),
        DateTime(2026, 11, 29, 9, 5).toUtc(),
      );
      expect(
        DateTime.parse(firstSlot['ends_at'] as String),
        DateTime(2026, 11, 29, 9, 35).toUtc(),
      );

      // Exact 5-minute boundary should remain unchanged.
      final exactRes = await executor.execute(
        call: ToolCall(
          id: 'slots-2',
          name: 'find_free_slots',
          argumentsJson: jsonEncode({
            'from': '2026-11-29',
            'through': '2026-11-29',
            'duration_minutes': 30,
          }),
        ),
        permissionContext: allowDrafts,
        invocationContext: makeContext(now: DateTime(2026, 11, 29, 9, 10)),
      );
      expect(exactRes.ok, isTrue);
      final exactSlot =
          (jsonDecode(exactRes.jsonContent)['data']['slots'] as List).first
              as Map<String, dynamic>;
      expect(
        DateTime.parse(exactSlot['starts_at'] as String),
        DateTime(2026, 11, 29, 9, 10).toUtc(),
      );
    },
  );

  test(
    'draft_schedule_session chains with draft_create_task via temp_ref and warns on intra-batch overlaps',
    () async {
      final dir = Directory.systemTemp.createTempSync('todorbit-ai-tempref-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repository = LifeRepository(db);
      final controller = AppController(repository);
      await controller.refresh();

      final builder = ChangeDraftBuilder();
      final registry = ToolRegistry();
      registerDraftTools(
        registry,
        AppControllerReadDataSource(controller),
        builder,
      );
      final executor = ToolExecutor(registry: registry);
      Future<ToolExecutionResult> run(
        String id,
        String name,
        Map<String, Object?> args,
      ) => executor.execute(
        call: ToolCall(id: id, name: name, argumentsJson: jsonEncode(args)),
        permissionContext: allowDrafts,
        invocationContext: makeContext(),
      );

      // 1. Create a task and schedule a session referencing its temp_ref in one draft.
      final createRes = await run('t1', 'draft_create_task', {
        'title': 'Write weekly report',
        'scheduled_date': '2026-11-29',
      });
      expect(createRes.ok, isTrue);
      final tempRef =
          jsonDecode(createRes.jsonContent)['data']['temp_ref'] as String;
      expect(tempRef, r'$d1');

      final slotStart = DateTime(2026, 11, 29, 10, 0);
      final slotEnd = DateTime(2026, 11, 29, 11, 0);
      final session1 = await run('s1', 'draft_schedule_session', {
        'task_id': tempRef,
        'starts_at': ToolResultCodec.formatLocalDateTimeWithOffset(slotStart),
        'ends_at': ToolResultCodec.formatLocalDateTimeWithOffset(slotEnd),
      });
      expect(session1.ok, isTrue);
      expect(
        (jsonDecode(session1.jsonContent)['data'] as Map).containsKey(
          'warnings',
        ),
        isFalse,
      );

      // 2. A second overlapping session in the same batch triggers a batch-overlap warning.
      final overlapSession = await run('s2', 'draft_schedule_session', {
        'task_id': tempRef,
        'starts_at': ToolResultCodec.formatLocalDateTimeWithOffset(
          DateTime(2026, 11, 29, 10, 30),
        ),
        'ends_at': ToolResultCodec.formatLocalDateTimeWithOffset(
          DateTime(2026, 11, 29, 11, 30),
        ),
      });
      expect(overlapSession.ok, isTrue);
      final sessionWarnings =
          (jsonDecode(overlapSession.jsonContent)['data']['warnings'] as List)
              .cast<String>();
      expect(sessionWarnings, isNotEmpty);

      // 3. An overlapping event in the same batch also warns.
      final overlapEvent = await run('e1', 'draft_create_event', {
        'title': 'Sync call',
        'starts_at': ToolResultCodec.formatLocalDateTimeWithOffset(
          DateTime(2026, 11, 29, 10, 15),
        ),
        'ends_at': ToolResultCodec.formatLocalDateTimeWithOffset(
          DateTime(2026, 11, 29, 10, 45),
        ),
      });
      expect(overlapEvent.ok, isTrue);
      final eventWarnings =
          (jsonDecode(overlapEvent.jsonContent)['data']['warnings'] as List)
              .cast<String>();
      expect(eventWarnings, isNotEmpty);

      // 4. Unknown temp_ref is rejected cleanly at draft time.
      final badRef = await run('s3', 'draft_schedule_session', {
        'task_id': r'$d99',
        'starts_at': ToolResultCodec.formatLocalDateTimeWithOffset(
          DateTime(2026, 11, 29, 14, 0),
        ),
        'ends_at': ToolResultCodec.formatLocalDateTimeWithOffset(
          DateTime(2026, 11, 29, 15, 0),
        ),
      });
      expect(badRef.ok, isFalse);
      expect(badRef.errorCode, 'not_found');

      // 5. Applying only the first task + session creates both and links them; undo removes both.
      final fullDraft = builder.freeze(runId: 'chain-run');
      final selected = fullDraft.withSelectedIds({'d1', 'd2'});
      final log = AiOperationLog(File('${dir.path}/ops.json'));
      final applyRes =
          await ApplyService(controller: controller, operationLog: log).apply(
            draft: selected,
            expectedDraftId: selected.id,
            expectedContentHash: selected.contentHash,
          );
      expect(applyRes.ok, isTrue);
      final createdTask = (await repository.tasks()).single;
      final createdSession = (await repository.sessions()).single;
      expect(createdTask.title, 'Write weekly report');
      expect(createdSession.taskId, createdTask.id);

      final undoRes = await UndoService(
        controller: controller,
        operationLog: log,
      ).undo(selected.id);
      expect(undoRes.ok, isTrue);
      expect(await repository.sessions(), isEmpty);
      expect(await repository.tasks(), isEmpty);

      // 6. If the user unchecks the create_task item, scheduling against its temp_ref fails safely.
      final orphanDraft = ChangeDraft(
        id: 'orphan-draft',
        runId: 'orphan-run',
        createdAt: DateTime.utc(2026, 11, 26),
        items: [fullDraft.items[1]],
      );
      final orphanRes =
          await ApplyService(controller: controller, operationLog: log).apply(
            draft: orphanDraft,
            expectedDraftId: orphanDraft.id,
            expectedContentHash: orphanDraft.contentHash,
          );
      expect(orphanRes.ok, isFalse);
      expect(await repository.sessions(), isEmpty);
    },
  );
}
