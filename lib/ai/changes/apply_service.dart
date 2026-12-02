import '../../app/app_controller.dart';
import '../../data/life_repository.dart';
import '../../domain/habits.dart';
import '../../domain/models.dart';
import '../../domain/recurrence.dart';
import '../storage/ai_operation_log.dart';
import 'change_draft.dart';

/// Outcome of applying a user-confirmed [ChangeDraft].
class ApplyResult {
  const ApplyResult({
    required this.ok,
    this.errorCode,
    this.errorMessage,
    this.logEntry,
  });

  final bool ok;
  final String? errorCode;
  final String? errorMessage;
  final AiOperationLogEntry? logEntry;
}

/// Executes user-confirmed [ChangeDraft] batches via [AppController] / [LifeRepository]
/// public methods, enforcing hash binding, idempotency, staleness checks, and logging.
class ApplyService {
  ApplyService({
    required this.controller,
    required this.operationLog,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AppController controller;
  final AiOperationLog operationLog;
  final DateTime Function() _clock;

  Future<ApplyResult> apply({
    required ChangeDraft draft,
    required String expectedDraftId,
    required String expectedContentHash,
    bool highRiskConfirmed = false,
  }) async {
    if (draft.isEmpty) {
      return const ApplyResult(
        ok: false,
        errorCode: 'empty_draft',
        errorMessage: 'No changes selected to apply.',
      );
    }
    if (draft.id != expectedDraftId ||
        draft.contentHash != expectedContentHash ||
        draft.computeHash() != expectedContentHash) {
      return const ApplyResult(
        ok: false,
        errorCode: 'hash_mismatch',
        errorMessage: 'Draft content changed after preview. Please review and confirm again.',
      );
    }
    if (draft.hasHighRisk && !highRiskConfirmed) {
      return const ApplyResult(
        ok: false,
        errorCode: 'high_risk_not_confirmed',
        errorMessage: 'Moving items to Trash requires explicit confirmation on the draft.',
      );
    }
    if (operationLog.hasAppliedDraft(draft.id)) {
      return const ApplyResult(
        ok: false,
        errorCode: 'already_applied',
        errorMessage: 'This change draft has already been applied.',
      );
    }

    // Refresh controller state and validate staleness BEFORE any write.
    await controller.refresh();
    for (final item in draft.items) {
      final staleErr = _checkStaleness(item);
      if (staleErr != null) return staleErr;
    }

    final records = <AiAppliedItemRecord>[];
    final tempRefIds = <String, String>{};
    var anyFailure = false;
    String? firstError;

    for (final item in draft.items) {
      try {
        final record = await _applyItem(item, tempRefIds);
        records.add(record);
        if (record.createdId != null && item.tempRef != null) {
          tempRefIds[item.tempRef!] = record.createdId!;
        }
      } catch (error) {
        anyFailure = true;
        firstError ??= error.toString();
        records.add(
          AiAppliedItemRecord(
            itemId: item.id,
            kind: item.kind,
            ok: false,
            errorMessage: error.toString(),
            targetId: item.targetId,
            targetType: item.targetType,
            beforeSnapshot: item.before,
          ),
        );
      }
    }

    await controller.refresh();

    // Capture post-apply updatedAt for modified tasks/habits so Undo can detect later manual edits.
    final finalizedRecords = [
      for (final record in records)
        if (record.ok &&
            record.targetId != null &&
            (record.kind == ChangeKind.updateTask ||
                record.kind == ChangeKind.setTaskComplete))
          AiAppliedItemRecord(
            itemId: record.itemId,
            kind: record.kind,
            ok: record.ok,
            errorMessage: record.errorMessage,
            createdId: record.createdId,
            targetId: record.targetId,
            targetType: record.targetType,
            beforeSnapshot: record.beforeSnapshot,
            afterUpdatedAtUtc: _findTask(record.targetId!)?.updatedAt
                .toUtc()
                .toIso8601String(),
          )
        else if (record.ok &&
            record.targetId != null &&
            (record.kind == ChangeKind.updateHabit ||
                record.kind == ChangeKind.archiveHabit))
          AiAppliedItemRecord(
            itemId: record.itemId,
            kind: record.kind,
            ok: record.ok,
            errorMessage: record.errorMessage,
            createdId: record.createdId,
            targetId: record.targetId,
            targetType: record.targetType,
            beforeSnapshot: record.beforeSnapshot,
            afterUpdatedAtUtc: _findHabit(record.targetId!)?.updatedAt
                .toUtc()
                .toIso8601String(),
          )
        else
          record,
    ];

    final entry = AiOperationLogEntry(
      draftId: draft.id,
      contentHash: draft.contentHash,
      appliedAtUtc: _clock().toUtc().toIso8601String(),
      items: finalizedRecords,
    );
    operationLog.append(entry);

    return ApplyResult(
      ok: !anyFailure,
      errorCode: anyFailure ? 'partial_failure' : null,
      errorMessage: firstError,
      logEntry: entry,
    );
  }

  ApplyResult? _checkStaleness(ChangeItem item) {
    if (item.targetId == null || item.targetUpdatedAt == null) return null;
    if (item.targetType == 'task') {
      final task = _findTask(item.targetId!);
      if (task == null) {
        return ApplyResult(
          ok: false,
          errorCode: 'stale_target',
          errorMessage:
              'Task "${item.title}" no longer exists. Please re-preview.',
        );
      }
      if (task.updatedAt.toUtc().toIso8601String() != item.targetUpdatedAt) {
        return ApplyResult(
          ok: false,
          errorCode: 'stale_target',
          errorMessage:
              'Task "${item.title}" was modified since preview. Please re-preview.',
        );
      }
    } else if (item.targetType == 'event') {
      final event = _findEvent(item.targetId!);
      if (event == null) {
        return ApplyResult(
          ok: false,
          errorCode: 'stale_target',
          errorMessage:
              'Event "${item.title}" no longer exists. Please re-preview.',
        );
      }
      if (event.updatedAt.toUtc().toIso8601String() != item.targetUpdatedAt) {
        return ApplyResult(
          ok: false,
          errorCode: 'stale_target',
          errorMessage:
              'Event "${item.title}" was modified since preview. Please re-preview.',
        );
      }
    } else if (item.targetType == 'habit') {
      final habit = _findHabit(item.targetId!);
      if (habit == null) {
        return ApplyResult(
          ok: false,
          errorCode: 'stale_target',
          errorMessage:
              'Habit "${item.title}" no longer exists. Please re-preview.',
        );
      }
      if (habit.updatedAt.toUtc().toIso8601String() != item.targetUpdatedAt) {
        return ApplyResult(
          ok: false,
          errorCode: 'stale_target',
          errorMessage:
              'Habit "${item.title}" was modified since preview. Please re-preview.',
        );
      }
    }
    return null;
  }

  Future<AiAppliedItemRecord> _applyItem(
    ChangeItem item,
    Map<String, String> tempRefIds,
  ) async {
    switch (item.kind) {
      case ChangeKind.createTask:
        final created = await controller.repository.addTask(
          TaskDraft(
            title: item.after['title'] as String,
            notes: (item.after['notes'] as String?) ?? '',
            priority: (item.after['priority'] as int?) ?? 0,
            categoryId: item.after['category_id'] as String?,
            projectId: item.after['project_id'] as String?,
            scheduledDate: item.after['scheduled_date'] as String?,
            deadlineDate: item.after['deadline_date'] as String?,
            plannedDurationMinutes:
                item.after['planned_duration_minutes'] as int?,
          ),
        );
        return AiAppliedItemRecord(
          itemId: item.id,
          kind: item.kind,
          ok: true,
          createdId: created.id,
          targetType: 'task',
          afterUpdatedAtUtc: created.updatedAt.toUtc().toIso8601String(),
        );

      case ChangeKind.createEvent:
        final created = await controller.repository.addEvent(
          EventDraft(
            title: item.after['title'] as String,
            notes: (item.after['notes'] as String?) ?? '',
            location: (item.after['location'] as String?) ?? '',
            startsAt: DateTime.parse(item.after['starts_at_utc'] as String),
            endsAt: DateTime.parse(item.after['ends_at_utc'] as String),
            allDay: item.after['all_day'] == true,
            categoryId: item.after['category_id'] as String?,
            reminderMinutes: item.after['reminder_minutes'] as int?,
          ),
        );
        return AiAppliedItemRecord(
          itemId: item.id,
          kind: item.kind,
          ok: true,
          createdId: created.id,
          targetType: 'event',
          afterUpdatedAtUtc: created.updatedAt.toUtc().toIso8601String(),
        );

      case ChangeKind.scheduleSession:
        final rawTargetId = item.targetId!;
        final resolvedTaskId = tempRefIds[rawTargetId] ?? rawTargetId;
        if (resolvedTaskId.startsWith(r'$') ||
            (!tempRefIds.containsKey(rawTargetId) &&
                _findTask(resolvedTaskId) == null)) {
          throw StateError(
            'Cannot schedule a work session because the referenced task was not created or no longer exists.',
          );
        }
        final created = await controller.repository.addSession(
          SessionDraft(
            taskId: resolvedTaskId,
            startsAt: DateTime.parse(item.after['starts_at_utc'] as String),
            endsAt: DateTime.parse(item.after['ends_at_utc'] as String),
          ),
        );
        return AiAppliedItemRecord(
          itemId: item.id,
          kind: item.kind,
          ok: true,
          createdId: created.id,
          targetId: resolvedTaskId,
          targetType: 'session',
          afterUpdatedAtUtc: created.updatedAt.toUtc().toIso8601String(),
        );

      case ChangeKind.updateTask:
        final targetId = tempRefIds[item.targetId] ?? item.targetId!;
        final previous = _findTask(targetId);
        if (previous == null) {
          throw StateError('Task "$targetId" was not found.');
        }
        await controller.repository.updateTask(
          previous,
          TaskDraft(
            title: item.after['title'] as String,
            notes: (item.after['notes'] as String?) ?? '',
            status: previous.status,
            priority: (item.after['priority'] as int?) ?? previous.priority,
            categoryId: item.after['category_id'] as String?,
            projectId: item.after['project_id'] as String?,
            scheduledDate: item.after['scheduled_date'] as String?,
            deadlineDate: item.after['deadline_date'] as String?,
            plannedDurationMinutes:
                item.after['planned_duration_minutes'] as int?,
            remainingWorkMinutes: previous.remainingWorkMinutes,
            schedulingLocked: previous.schedulingLocked,
            notification: previous.notification,
          ),
        );
        return AiAppliedItemRecord(
          itemId: item.id,
          kind: item.kind,
          ok: true,
          targetId: previous.id,
          targetType: 'task',
          beforeSnapshot: item.before,
        );

      case ChangeKind.setTaskComplete:
        final targetId = tempRefIds[item.targetId] ?? item.targetId!;
        final previous = _findTask(targetId);
        if (previous == null) {
          throw StateError('Task "$targetId" was not found.');
        }
        await controller.repository.setComplete(
          previous,
          item.after['completed'] == true,
        );
        return AiAppliedItemRecord(
          itemId: item.id,
          kind: item.kind,
          ok: true,
          targetId: previous.id,
          targetType: 'task',
          beforeSnapshot: item.before,
        );

      case ChangeKind.moveToTrash:
        final targetId = item.targetId!;
        if (item.targetType == 'event') {
          await controller.repository.deleteEvent(targetId);
        } else {
          await controller.repository.deleteTask(targetId);
        }
        return AiAppliedItemRecord(
          itemId: item.id,
          kind: item.kind,
          ok: true,
          targetId: targetId,
          targetType: item.targetType,
          beforeSnapshot: item.before,
        );

      case ChangeKind.createHabit:
        final created = await controller.repository.addHabit(
          habitDraftFromSnapshot(item.after),
        );
        return AiAppliedItemRecord(
          itemId: item.id,
          kind: item.kind,
          ok: true,
          createdId: created.id,
          targetType: 'habit',
          afterUpdatedAtUtc: created.updatedAt.toUtc().toIso8601String(),
        );

      case ChangeKind.updateHabit:
        final targetId = tempRefIds[item.targetId] ?? item.targetId!;
        final previous = _findHabit(targetId);
        if (previous == null) {
          throw StateError('Habit "$targetId" was not found.');
        }
        await controller.repository.updateHabit(
          previous,
          habitDraftFromSnapshot(item.after),
        );
        return AiAppliedItemRecord(
          itemId: item.id,
          kind: item.kind,
          ok: true,
          targetId: previous.id,
          targetType: 'habit',
          beforeSnapshot: item.before,
        );

      case ChangeKind.archiveHabit:
        final targetId = tempRefIds[item.targetId] ?? item.targetId!;
        final previous = _findHabit(targetId);
        if (previous == null) {
          throw StateError('Habit "$targetId" was not found.');
        }
        await controller.repository.setHabitArchived(
          previous,
          item.after['archived'] == true,
        );
        return AiAppliedItemRecord(
          itemId: item.id,
          kind: item.kind,
          ok: true,
          targetId: previous.id,
          targetType: 'habit',
          beforeSnapshot: item.before,
        );
    }
  }

  /// Reconstructs a validated [HabitDraft] from an AI change snapshot map.
  static HabitDraft habitDraftFromSnapshot(Map<String, Object?> snap) {
    final kind = HabitKind.values.byName(snap['kind'] as String);
    final scheduleKind = RecurrenceKind.values.byName(
      snap['schedule_kind'] as String,
    );
    final weekdays = {
      for (final raw in (snap['weekdays'] as List? ?? const []))
        (raw as num).toInt(),
    };
    final rawPlan = snap['reminder_plan'];
    final reminderPlan = rawPlan is Map
        ? HabitReminderPlan.fromJson(Map<String, dynamic>.from(rawPlan))
        : const HabitReminderPlan();
    return HabitDraft(
      title: snap['title'] as String,
      notes: (snap['notes'] as String?) ?? '',
      kind: kind,
      target: (snap['target'] as num?)?.toDouble(),
      unit: (snap['unit'] as String?) ?? '',
      rule: RecurrenceRule(
        kind: scheduleKind,
        startDate: snap['start_date'] as String,
        interval: (snap['interval'] as num?)?.toInt() ?? 1,
        weekdays: scheduleKind == RecurrenceKind.weekdays ? weekdays : const {},
        endDate: snap['end_date'] as String?,
      ),
      reminderPlan: reminderPlan,
    );
  }

  LifeTask? _findTask(String id) {
    for (final task in controller.tasks) {
      if (task.id == id) return task;
    }
    return null;
  }

  FixedEvent? _findEvent(String id) {
    for (final event in controller.events) {
      if (event.id == id) return event;
    }
    return null;
  }

  Habit? _findHabit(String id) {
    for (final habit in controller.habits) {
      if (habit.id == id) return habit;
    }
    return null;
  }
}
