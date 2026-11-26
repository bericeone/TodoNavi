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
import 'package:life_manager/app/app_controller.dart';
import 'package:life_manager/data/app_database.dart';
import 'package:life_manager/data/life_repository.dart';
import 'package:life_manager/domain/models.dart';

void main() {
  const allowDrafts = PermissionContext(
    aiEnabled: true,
    appLocked: false,
    allowDraftTools: true,
  );

  ToolInvocationContext makeContext() => ToolInvocationContext(
    now: DateTime(2026, 11, 26, 21, 30),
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
}
