import '../../app/app_controller.dart';
import '../../data/life_repository.dart';
import '../../domain/habits.dart';
import '../../domain/models.dart';
import '../../domain/trash.dart';
import '../storage/ai_operation_log.dart';
import 'apply_service.dart';
import 'change_draft.dart';

/// Result of attempting to undo an applied AI change batch.
class UndoResult {
  const UndoResult({required this.ok, this.errorCode, this.errorMessage});

  final bool ok;
  final String? errorCode;
  final String? errorMessage;
}

/// Reverses applied AI operations safely using Trash restore, soft-delete,
/// and `updatedAt`-checked snapshot reversion.
class UndoService {
  UndoService({
    required this.controller,
    required this.operationLog,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AppController controller;
  final AiOperationLog operationLog;
  final DateTime Function() _clock;

  Future<UndoResult> undo(String draftId) async {
    final entry = operationLog.findByDraftId(draftId);
    if (entry == null) {
      return const UndoResult(
        ok: false,
        errorCode: 'not_found',
        errorMessage: 'Operation log entry not found.',
      );
    }
    if (entry.undone) {
      return const UndoResult(
        ok: false,
        errorCode: 'already_undone',
        errorMessage: 'This operation has already been undone.',
      );
    }

    await controller.refresh();

    // Verify no modified task was edited manually after AI applied the batch.
    for (final record in entry.items) {
      if (!record.ok) continue;
      if (record.kind == ChangeKind.scheduleSession) {
        final current = controller.sessions
            .where((session) => session.id == record.createdId)
            .firstOrNull;
        if (current != null &&
            current.updatedAt.toUtc().toIso8601String() !=
                record.afterUpdatedAtUtc) {
          return const UndoResult(
            ok: false,
            errorCode: 'modified_since_apply',
            errorMessage: 'Cannot undo because the work session changed after it was scheduled.',
          );
        }
      }
      if ((record.kind == ChangeKind.updateTask ||
              record.kind == ChangeKind.setTaskComplete) &&
          record.targetId != null) {
        final current = _findTask(record.targetId!);
        if (current == null) {
          return const UndoResult(
            ok: false,
            errorCode: 'modified_since_apply',
            errorMessage: 'Cannot undo because the task was deleted or archived since AI modified it.',
          );
        }
        if (record.afterUpdatedAtUtc != null &&
            current.updatedAt.toUtc().toIso8601String() !=
                record.afterUpdatedAtUtc) {
          return UndoResult(
            ok: false,
            errorCode: 'modified_since_apply',
            errorMessage:
                'Cannot undo because "${current.title}" was edited after AI applied changes.',
          );
        }
      }
      if (record.kind == ChangeKind.createHabit && record.createdId != null) {
        final current = _findHabit(record.createdId!);
        if (current != null &&
            record.afterUpdatedAtUtc != null &&
            current.updatedAt.toUtc().toIso8601String() !=
                record.afterUpdatedAtUtc) {
          return UndoResult(
            ok: false,
            errorCode: 'modified_since_apply',
            errorMessage:
                'Cannot undo because habit "${current.title}" was edited after AI created it.',
          );
        }
      }
      if ((record.kind == ChangeKind.updateHabit ||
              record.kind == ChangeKind.archiveHabit) &&
          record.targetId != null) {
        final current = _findHabit(record.targetId!);
        if (current == null) {
          return const UndoResult(
            ok: false,
            errorCode: 'modified_since_apply',
            errorMessage:
                'Cannot undo because the habit no longer exists.',
          );
        }
        if (record.afterUpdatedAtUtc != null &&
            current.updatedAt.toUtc().toIso8601String() !=
                record.afterUpdatedAtUtc) {
          return UndoResult(
            ok: false,
            errorCode: 'modified_since_apply',
            errorMessage:
                'Cannot undo because habit "${current.title}" was edited after AI applied changes.',
          );
        }
      }
    }

    // Reverse applied items in reverse order.
    for (final record in entry.items.reversed) {
      if (!record.ok) continue;
      switch (record.kind) {
        case ChangeKind.createTask:
          if (record.createdId != null) {
            await controller.repository.deleteTask(record.createdId!);
          }
        case ChangeKind.createEvent:
          if (record.createdId != null) {
            await controller.repository.deleteEvent(record.createdId!);
          }
        case ChangeKind.scheduleSession:
          if (controller.sessions.any(
            (session) => session.id == record.createdId,
          )) {
            await controller.repository.deleteSession(record.createdId!);
          }
        case ChangeKind.moveToTrash:
          final expectedKind = record.targetType == 'event'
              ? TrashKind.event
              : TrashKind.task;
          final trashItem = _findTrash(expectedKind, record.targetId);
          if (trashItem != null) {
            await controller.repository.restoreTrashItem(trashItem);
          }
        case ChangeKind.updateTask:
          final current = _findTask(record.targetId!);
          if (current != null) {
            final snap = record.beforeSnapshot;
            await controller.repository.updateTask(
              current,
              TaskDraft(
                title: snap['title'] as String,
                notes: (snap['notes'] as String?) ?? '',
                status: current.status,
                priority: (snap['priority'] as int?) ?? current.priority,
                categoryId: snap['category_id'] as String?,
                projectId: snap['project_id'] as String?,
                scheduledDate: snap['scheduled_date'] as String?,
                deadlineDate: snap['deadline_date'] as String?,
                plannedDurationMinutes:
                    snap['planned_duration_minutes'] as int?,
                remainingWorkMinutes: current.remainingWorkMinutes,
                schedulingLocked: current.schedulingLocked,
                notification: current.notification,
              ),
            );
          }
        case ChangeKind.setTaskComplete:
          final current = _findTask(record.targetId!);
          if (current != null) {
            await controller.repository.setComplete(
              current,
              record.beforeSnapshot['completed'] == true,
            );
          }
        case ChangeKind.createHabit:
          if (record.createdId != null) {
            final current = _findHabit(record.createdId!);
            if (current != null) {
              await controller.repository.deleteHabitIfUnused(current);
            }
          }
        case ChangeKind.updateHabit:
          final current = _findHabit(record.targetId!);
          if (current != null) {
            await controller.repository.updateHabit(
              current,
              ApplyService.habitDraftFromSnapshot(record.beforeSnapshot),
            );
          }
        case ChangeKind.archiveHabit:
          final current = _findHabit(record.targetId!);
          if (current != null) {
            await controller.repository.setHabitArchived(
              current,
              record.beforeSnapshot['archived'] == true,
            );
          }
      }
    }

    await controller.refresh();
    operationLog.markUndone(draftId, now: _clock());
    return const UndoResult(ok: true);
  }

  LifeTask? _findTask(String id) {
    for (final task in controller.tasks) {
      if (task.id == id) return task;
    }
    return null;
  }

  Habit? _findHabit(String id) {
    for (final habit in controller.habits) {
      if (habit.id == id) return habit;
    }
    return null;
  }

  TrashItem? _findTrash(TrashKind kind, String? id) {
    if (id == null) return null;
    for (final item in controller.trashItems) {
      if (item.kind == kind && item.id == id) return item;
    }
    return null;
  }
}
