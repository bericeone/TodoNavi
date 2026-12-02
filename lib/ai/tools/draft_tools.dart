import '../../domain/models.dart';
import '../../l10n/app_locale.dart';
import '../changes/change_draft.dart';
import '../core/permission_policy.dart';
import '../core/tool_registry.dart';
import '../providers/model_provider.dart';
import 'habit_tools.dart';
import 'read_tools.dart';
import 'tool_result_codec.dart';

/// Registers Phase 2 write-intent tools into [registry].
///
/// INVARIANT: None of these tools EVER call [AppController] or [LifeRepository]
/// mutation methods. They only validate inputs against [AiReadDataSource] and
/// append [ChangeItem]s to [draftBuilder], returning `applied: false`.
void registerDraftTools(
  ToolRegistry registry,
  AiReadDataSource dataSource,
  ChangeDraftBuilder draftBuilder,
) {
  registry.register(_buildDraftCreateTaskTool(dataSource, draftBuilder));
  registry.register(_buildDraftCreateEventTool(dataSource, draftBuilder));
  registry.register(_buildDraftScheduleSessionTool(dataSource, draftBuilder));
  registry.register(_buildDraftUpdateTaskTool(dataSource, draftBuilder));
  registry.register(_buildDraftSetTaskCompleteTool(dataSource, draftBuilder));
  registry.register(_buildDraftMoveToTrashTool(dataSource, draftBuilder));
  registerHabitDraftTools(registry, dataSource, draftBuilder);
}

RegisteredTool _buildDraftCreateTaskTool(
  AiReadDataSource dataSource,
  ChangeDraftBuilder draftBuilder,
) => RegisteredTool(
  permission: ToolPermission.draft,
  definition: const ToolDefinition(
    name: 'draft_create_task',
    description: 'Drafts creating a new task (date-only; no clock time). Does NOT save immediately—requires user confirmation. For clock-time commitments use draft_create_event.',
    parametersSchema: {
      'type': 'object',
      'required': ['title'],
      'properties': {
        'title': {'type': 'string', 'minLength': 1, 'maxLength': 200},
        'notes': {'type': 'string', 'maxLength': 2000},
        'priority': {'type': 'integer', 'minimum': 0, 'maximum': 3},
        'scheduled_date': {'type': 'string', 'format': 'date'},
        'deadline_date': {'type': 'string', 'format': 'date'},
        'category_id': {'type': 'string', 'maxLength': 128},
        'project_id': {'type': 'string', 'maxLength': 128},
        'planned_duration_minutes': {
          'type': 'integer',
          'minimum': 1,
          'maximum': 1440,
        },
      },
      'additionalProperties': false,
    },
  ),
  handler: (args, ctx) async {
    final title = (args['title'] as String).trim();
    if (title.isEmpty) {
      return const ToolHandlerOutput.error(
        code: 'invalid_arguments',
        message: 'Task title cannot be blank.',
      );
    }
    final categoryId = args['category_id'] as String?;
    final projectId = args['project_id'] as String?;
    final metaErr = _validateCategoryProject(dataSource, categoryId, projectId);
    if (metaErr != null) return metaErr;

    final scheduledDate = args['scheduled_date'] as String?;
    final deadlineDate = args['deadline_date'] as String?;
    final today = localDate(ctx.now.toLocal());
    final warnings = <String>[];
    if (scheduledDate != null && scheduledDate.compareTo(today) < 0) {
      warnings.add('Scheduled date $scheduledDate is in the past.');
    }
    if (deadlineDate != null && deadlineDate.compareTo(today) < 0) {
      warnings.add('Deadline date $deadlineDate is in the past.');
    }
    if (scheduledDate != null &&
        deadlineDate != null &&
        scheduledDate.compareTo(deadlineDate) > 0) {
      warnings.add(
        'Scheduled date ($scheduledDate) is after deadline ($deadlineDate).',
      );
    }

    final item = draftBuilder.add(
      kind: ChangeKind.createTask,
      title: title,
      targetType: 'task',
      after: {
        'title': title,
        'notes': (args['notes'] as String?) ?? '',
        'priority': (args['priority'] as int?) ?? 0,
        'scheduled_date': scheduledDate,
        'deadline_date': deadlineDate,
        'category_id': categoryId,
        'project_id': projectId,
        'planned_duration_minutes': args['planned_duration_minutes'] as int?,
      },
      warnings: warnings,
      assignTempRef: true,
    );

    return ToolHandlerOutput.ok({
      'status': 'drafted',
      'draft_item_id': item.id,
      'temp_ref': item.tempRef,
      'applied': false,
      if (warnings.isNotEmpty) 'warnings': warnings,
    });
  },
);

RegisteredTool _buildDraftCreateEventTool(
  AiReadDataSource dataSource,
  ChangeDraftBuilder draftBuilder,
) => RegisteredTool(
  permission: ToolPermission.draft,
  definition: const ToolDefinition(
    name: 'draft_create_event',
    description: 'Drafts creating a single (non-recurring) fixed calendar event with start/end timestamps (must include timezone offset) and optional reminder. Does NOT save immediately.',
    parametersSchema: {
      'type': 'object',
      'required': ['title', 'starts_at', 'ends_at'],
      'properties': {
        'title': {'type': 'string', 'minLength': 1, 'maxLength': 200},
        'starts_at': {'type': 'string', 'format': 'date-time'},
        'ends_at': {'type': 'string', 'format': 'date-time'},
        'all_day': {'type': 'boolean'},
        'location': {'type': 'string', 'maxLength': 200},
        'notes': {'type': 'string', 'maxLength': 2000},
        'category_id': {'type': 'string', 'maxLength': 128},
        'reminder_minutes': {'type': 'integer', 'minimum': 0, 'maximum': 10080},
      },
      'additionalProperties': false,
    },
  ),
  handler: (args, ctx) async {
    final title = (args['title'] as String).trim();
    if (title.isEmpty) {
      return const ToolHandlerOutput.error(
        code: 'invalid_arguments',
        message: 'Event title cannot be blank.',
      );
    }
    final startsAt = DateTime.parse(args['starts_at'] as String);
    final endsAt = DateTime.parse(args['ends_at'] as String);
    final allDay = (args['all_day'] as bool?) ?? false;
    if (!endsAt.isAfter(startsAt)) {
      return const ToolHandlerOutput.error(
        code: 'invalid_time_range',
        message: '"ends_at" must be strictly after "starts_at".',
      );
    }
    if (!allDay && endsAt.difference(startsAt) > const Duration(hours: 24)) {
      return const ToolHandlerOutput.error(
        code: 'duration_too_long',
        message: 'Non-all-day events cannot span more than 24 hours.',
      );
    }

    final categoryId = args['category_id'] as String?;
    final metaErr = _validateCategoryProject(dataSource, categoryId, null);
    if (metaErr != null) return metaErr;

    final warnings = <String>[];
    if (startsAt.isBefore(ctx.now.toUtc())) {
      warnings.add('Event start time is in the past.');
    }
    if (!allDay &&
        _hasDraftBatchOverlap(draftBuilder, startsAt.toLocal(), endsAt.toLocal())) {
      warnings.add(
        dataSource.language == AppLanguage.zh
            ? '该时段与本次草案中的其他日程或工作时段重叠。'
            : 'This time overlaps another event or work session in this draft.',
      );
    }

    final item = draftBuilder.add(
      kind: ChangeKind.createEvent,
      title: title,
      targetType: 'event',
      after: {
        'title': title,
        'starts_at': ToolResultCodec.formatLocalDateTimeWithOffset(startsAt),
        'ends_at': ToolResultCodec.formatLocalDateTimeWithOffset(endsAt),
        'starts_at_utc': startsAt.toUtc().toIso8601String(),
        'ends_at_utc': endsAt.toUtc().toIso8601String(),
        'all_day': allDay,
        'location': (args['location'] as String?) ?? '',
        'notes': (args['notes'] as String?) ?? '',
        'category_id': categoryId,
        'reminder_minutes': args['reminder_minutes'] as int?,
      },
      warnings: warnings,
      assignTempRef: true,
    );

    return ToolHandlerOutput.ok({
      'status': 'drafted',
      'draft_item_id': item.id,
      'temp_ref': item.tempRef,
      'applied': false,
      if (warnings.isNotEmpty) 'warnings': warnings,
    });
  },
);

RegisteredTool _buildDraftScheduleSessionTool(
  AiReadDataSource dataSource,
  ChangeDraftBuilder draftBuilder,
) => RegisteredTool(
  permission: ToolPermission.draft,
  definition: const ToolDefinition(
    name: 'draft_schedule_session',
    description: 'Drafts a planned work session for an existing open task (by exact UUID) or a task drafted earlier in the same batch (by its temp_ref, e.g. "\$d1"). Use timezone-offset start and end timestamps. The work session is saved only when the user confirms the draft.',
    parametersSchema: {
      'type': 'object',
      'required': ['task_id', 'starts_at', 'ends_at'],
      'properties': {
        'task_id': {'type': 'string', 'maxLength': 128},
        'starts_at': {'type': 'string', 'format': 'date-time'},
        'ends_at': {'type': 'string', 'format': 'date-time'},
      },
      'additionalProperties': false,
    },
  ),
  handler: (args, ctx) async {
    final rawTaskId = (args['task_id'] as String).trim();
    late final String taskTitle;
    late final String targetId;
    String? targetUpdatedAt;

    ChangeItem? pendingTask;
    for (final existing in draftBuilder.items) {
      if (existing.kind == ChangeKind.createTask &&
          existing.tempRef == rawTaskId) {
        pendingTask = existing;
        break;
      }
    }
    if (pendingTask != null) {
      taskTitle = pendingTask.title;
      targetId = pendingTask.tempRef!;
      targetUpdatedAt = null;
    } else if (rawTaskId.startsWith(r'$')) {
      return ToolHandlerOutput.error(
        code: 'not_found',
        message:
            'Drafted task reference "$rawTaskId" was not found in the current draft. Call draft_create_task first or pass an existing task UUID.',
      );
    } else {
      final resolution = _resolveTaskById(dataSource, rawTaskId);
      if (resolution.error case final error?) return error;
      final task = resolution.task!;
      if (!task.isOpen) {
        return const ToolHandlerOutput.error(
          code: 'task_closed',
          message: 'Only open tasks can receive a new planned work session.',
        );
      }
      taskTitle = task.title;
      targetId = task.id;
      targetUpdatedAt = task.updatedAt.toUtc().toIso8601String();
    }

    final start = DateTime.parse(args['starts_at'] as String).toLocal();
    final end = DateTime.parse(args['ends_at'] as String).toLocal();
    if (!end.isAfter(start) ||
        end.difference(start) > const Duration(hours: 24)) {
      return const ToolHandlerOutput.error(
        code: 'invalid_time_range',
        message: 'A planned session must end after its start and last at most 24 hours.',
      );
    }
    if (start.isBefore(ctx.now)) {
      return const ToolHandlerOutput.error(
        code: 'session_in_past',
        message: 'Use a future start time for a planned work session.',
      );
    }
    final events = await dataSource.eventOccurrences(
      localDate(start),
      localDate(end),
    );
    bool overlaps(DateTime otherStart, DateTime otherEnd) =>
        start.isBefore(otherEnd) && end.isAfter(otherStart);
    final calendarConflict =
        events.any(
          (event) =>
              !event.cancelled &&
              !event.allDay &&
              overlaps(event.startsAt, event.endsAt),
        ) ||
        dataSource.sessions.any(
          (session) =>
              session.outcome != SessionOutcome.skipped &&
              overlaps(session.startsAt, session.endsAt),
        );
    final batchConflict = _hasDraftBatchOverlap(draftBuilder, start, end);
    final warnings = [
      if (calendarConflict)
        dataSource.language == AppLanguage.zh
            ? '该时段与已有日程或工作时段重叠。'
            : 'This time overlaps an existing event or work session.',
      if (batchConflict)
        dataSource.language == AppLanguage.zh
            ? '该时段与本次草案中的其他日程或工作时段重叠。'
            : 'This time overlaps another event or work session in this draft.',
    ];
    final item = draftBuilder.add(
      kind: ChangeKind.scheduleSession,
      title: taskTitle,
      targetType: 'task',
      targetId: targetId,
      targetUpdatedAt: targetUpdatedAt,
      after: {
        'starts_at': ToolResultCodec.formatLocalDateTimeWithOffset(start),
        'ends_at': ToolResultCodec.formatLocalDateTimeWithOffset(end),
        'starts_at_utc': start.toUtc().toIso8601String(),
        'ends_at_utc': end.toUtc().toIso8601String(),
      },
      warnings: warnings,
    );
    return ToolHandlerOutput.ok({
      'status': 'drafted',
      'draft_item_id': item.id,
      'applied': false,
      if (warnings.isNotEmpty) 'warnings': warnings,
    });
  },
);

bool _hasDraftBatchOverlap(
  ChangeDraftBuilder draftBuilder,
  DateTime start,
  DateTime end,
) {
  for (final item in draftBuilder.items) {
    if (item.kind != ChangeKind.scheduleSession &&
        item.kind != ChangeKind.createEvent) {
      continue;
    }
    if (item.kind == ChangeKind.createEvent && item.after['all_day'] == true) {
      continue;
    }
    final otherStartRaw = item.after['starts_at_utc'] as String?;
    final otherEndRaw = item.after['ends_at_utc'] as String?;
    if (otherStartRaw == null || otherEndRaw == null) continue;
    final otherStart = DateTime.parse(otherStartRaw).toLocal();
    final otherEnd = DateTime.parse(otherEndRaw).toLocal();
    if (start.isBefore(otherEnd) && end.isAfter(otherStart)) {
      return true;
    }
  }
  return false;
}

RegisteredTool _buildDraftUpdateTaskTool(
  AiReadDataSource dataSource,
  ChangeDraftBuilder draftBuilder,
) => RegisteredTool(
  permission: ToolPermission.draft,
  definition: const ToolDefinition(
    name: 'draft_update_task',
    description: 'Drafts modifying an existing task by its exact UUID (title, notes, priority, scheduled_date, deadline_date, category_id, project_id, planned_duration_minutes). Does NOT change completion status (use draft_set_task_complete) and does NOT apply immediately.',
    parametersSchema: {
      'type': 'object',
      'required': ['task_id'],
      'properties': {
        'task_id': {'type': 'string', 'minLength': 1, 'maxLength': 128},
        'title': {'type': 'string', 'minLength': 1, 'maxLength': 200},
        'notes': {'type': 'string', 'maxLength': 2000},
        'priority': {'type': 'integer', 'minimum': 0, 'maximum': 3},
        'scheduled_date': {'type': 'string', 'format': 'date'},
        'clear_scheduled_date': {'type': 'boolean'},
        'deadline_date': {'type': 'string', 'format': 'date'},
        'clear_deadline_date': {'type': 'boolean'},
        'category_id': {'type': 'string', 'maxLength': 128},
        'project_id': {'type': 'string', 'maxLength': 128},
        'planned_duration_minutes': {
          'type': 'integer',
          'minimum': 1,
          'maximum': 1440,
        },
      },
      'additionalProperties': false,
    },
  ),
  handler: (args, ctx) async {
    final lookup = _resolveTaskById(dataSource, args['task_id'] as String);
    if (lookup.error != null) return lookup.error!;
    final task = lookup.task!;

    final nextCategoryId = args.containsKey('category_id')
        ? args['category_id'] as String?
        : task.categoryId;
    final nextProjectId = args.containsKey('project_id')
        ? args['project_id'] as String?
        : task.projectId;
    if (args.containsKey('category_id') || args.containsKey('project_id')) {
      final metaErr = _validateCategoryProject(
        dataSource,
        nextCategoryId,
        nextProjectId,
      );
      if (metaErr != null) return metaErr;
    }

    final nextTitle = args.containsKey('title')
        ? (args['title'] as String).trim()
        : task.title;
    if (nextTitle.isEmpty) {
      return const ToolHandlerOutput.error(
        code: 'invalid_arguments',
        message: 'Task title cannot be blank.',
      );
    }
    final nextNotes = args.containsKey('notes')
        ? args['notes'] as String
        : task.notes;
    final nextPriority = args.containsKey('priority')
        ? args['priority'] as int
        : task.priority;
    final nextScheduled = args['clear_scheduled_date'] == true
        ? null
        : (args.containsKey('scheduled_date')
              ? args['scheduled_date'] as String?
              : task.scheduledDate);
    final nextDeadline = args['clear_deadline_date'] == true
        ? null
        : (args.containsKey('deadline_date')
              ? args['deadline_date'] as String?
              : task.deadlineDate);
    final nextDuration = args.containsKey('planned_duration_minutes')
        ? args['planned_duration_minutes'] as int?
        : task.plannedDurationMinutes;

    final before = <String, Object?>{
      'title': task.title,
      'notes': task.notes,
      'priority': task.priority,
      'scheduled_date': task.scheduledDate,
      'deadline_date': task.deadlineDate,
      'category_id': task.categoryId,
      'project_id': task.projectId,
      'planned_duration_minutes': task.plannedDurationMinutes,
    };
    final after = <String, Object?>{
      'title': nextTitle,
      'notes': nextNotes,
      'priority': nextPriority,
      'scheduled_date': nextScheduled,
      'deadline_date': nextDeadline,
      'category_id': nextCategoryId,
      'project_id': nextProjectId,
      'planned_duration_minutes': nextDuration,
    };

    final changed = before.keys.any((key) => before[key] != after[key]);
    if (!changed) {
      return const ToolHandlerOutput.error(
        code: 'no_changes',
        message: 'No task fields changed compared to the current task.',
      );
    }

    final warnings = <String>[];
    if (task.recurrenceSeriesId != null) {
      warnings.add(
        'This task belongs to a recurring series; only this single occurrence will be updated.',
      );
    }
    if (nextScheduled != null &&
        nextDeadline != null &&
        nextScheduled.compareTo(nextDeadline) > 0) {
      warnings.add(
        'Scheduled date ($nextScheduled) is after deadline ($nextDeadline).',
      );
    }

    final item = draftBuilder.add(
      kind: ChangeKind.updateTask,
      title: task.title,
      targetId: task.id,
      targetType: 'task',
      targetUpdatedAt: task.updatedAt.toUtc().toIso8601String(),
      before: before,
      after: after,
      warnings: warnings,
    );

    return ToolHandlerOutput.ok({
      'status': 'drafted',
      'draft_item_id': item.id,
      'applied': false,
      if (warnings.isNotEmpty) 'warnings': warnings,
    });
  },
);

RegisteredTool _buildDraftSetTaskCompleteTool(
  AiReadDataSource dataSource,
  ChangeDraftBuilder draftBuilder,
) => RegisteredTool(
  permission: ToolPermission.draft,
  definition: const ToolDefinition(
    name: 'draft_set_task_complete',
    description: 'Drafts marking an existing task as completed or reopening it. Always shown as a dedicated confirmation item; does NOT apply immediately.',
    parametersSchema: {
      'type': 'object',
      'required': ['task_id', 'completed'],
      'properties': {
        'task_id': {'type': 'string', 'minLength': 1, 'maxLength': 128},
        'completed': {'type': 'boolean'},
      },
      'additionalProperties': false,
    },
  ),
  handler: (args, ctx) async {
    final lookup = _resolveTaskById(dataSource, args['task_id'] as String);
    if (lookup.error != null) return lookup.error!;
    final task = lookup.task!;
    final completed = args['completed'] as bool;
    final alreadyCompleted = task.status == TaskStatus.completed;
    if (alreadyCompleted == completed) {
      return const ToolHandlerOutput.error(
        code: 'no_changes',
        message: 'Task is already in the requested completion state.',
      );
    }

    final item = draftBuilder.add(
      kind: ChangeKind.setTaskComplete,
      title: task.title,
      targetId: task.id,
      targetType: 'task',
      targetUpdatedAt: task.updatedAt.toUtc().toIso8601String(),
      before: {'completed': alreadyCompleted, 'status': task.status.name},
      after: {
        'completed': completed,
        'status': completed
            ? TaskStatus.completed.name
            : TaskStatus.notStarted.name,
      },
    );

    return ToolHandlerOutput.ok({
      'status': 'drafted',
      'draft_item_id': item.id,
      'applied': false,
    });
  },
);

RegisteredTool _buildDraftMoveToTrashTool(
  AiReadDataSource dataSource,
  ChangeDraftBuilder draftBuilder,
) => RegisteredTool(
  permission: ToolPermission.highRiskDraft,
  definition: const ToolDefinition(
    name: 'draft_move_to_trash',
    description: 'Drafts moving a single task or single (non-recurring) calendar event to Trash. High-risk action requiring explicit secondary confirmation; recoverable from Trash within 30 days.',
    parametersSchema: {
      'type': 'object',
      'required': ['target_type', 'target_id'],
      'properties': {
        'target_type': {
          'type': 'string',
          'enum': ['task', 'event'],
        },
        'target_id': {'type': 'string', 'minLength': 1, 'maxLength': 128},
      },
      'additionalProperties': false,
    },
  ),
  handler: (args, ctx) async {
    final targetType = args['target_type'] as String;
    final targetId = args['target_id'] as String;

    if (targetType == 'task') {
      final lookup = _resolveTaskById(dataSource, targetId);
      if (lookup.error != null) return lookup.error!;
      final task = lookup.task!;
      final warnings = <String>[
        'Task will be moved to Trash (recoverable for 30 days).',
      ];
      if (task.recurrenceSeriesId != null) {
        warnings.add(
          'Only this recurring task instance will be moved to Trash.',
        );
      }
      final item = draftBuilder.add(
        kind: ChangeKind.moveToTrash,
        title: task.title,
        targetId: task.id,
        targetType: 'task',
        targetUpdatedAt: task.updatedAt.toUtc().toIso8601String(),
        before: {
          'title': task.title,
          'scheduled_date': task.scheduledDate,
          'deadline_date': task.deadlineDate,
          'status': task.status.name,
        },
        after: const {'trashed': true},
        warnings: warnings,
        highRisk: true,
      );
      return ToolHandlerOutput.ok({
        'status': 'drafted',
        'draft_item_id': item.id,
        'applied': false,
        'high_risk': true,
      });
    }

    // Event lookup across a wide occurrence window around now.
    final nowLocal = ctx.now.toLocal();
    final from = localDate(nowLocal.subtract(const Duration(days: 60)));
    final through = localDate(nowLocal.add(const Duration(days: 180)));
    final occurrences = await dataSource.eventOccurrences(from, through);
    FixedEvent? found;
    for (final event in occurrences) {
      if (event.id == targetId && !event.cancelled) {
        found = event;
        break;
      }
    }
    if (found == null) {
      return ToolHandlerOutput.error(
        code: 'not_found',
        message: 'Event "$targetId" was not found.',
      );
    }
    if (found.repeat != null || found.nominalDate != null) {
      return const ToolHandlerOutput.error(
        code: 'recurring_event_unsupported',
        message: 'Deleting a recurring event series is not supported by AI in v1. Please delete it manually from Calendar.',
      );
    }

    final item = draftBuilder.add(
      kind: ChangeKind.moveToTrash,
      title: found.title,
      targetId: found.id,
      targetType: 'event',
      targetUpdatedAt: found.updatedAt.toUtc().toIso8601String(),
      before: {
        'title': found.title,
        'starts_at': ToolResultCodec.formatLocalDateTimeWithOffset(
          found.startsAt,
        ),
        'ends_at': ToolResultCodec.formatLocalDateTimeWithOffset(found.endsAt),
      },
      after: const {'trashed': true},
      warnings: const [
        'Event will be moved to Trash (recoverable for 30 days).',
      ],
      highRisk: true,
    );
    return ToolHandlerOutput.ok({
      'status': 'drafted',
      'draft_item_id': item.id,
      'applied': false,
      'high_risk': true,
    });
  },
);

ToolHandlerOutput? _validateCategoryProject(
  AiReadDataSource dataSource,
  String? categoryId,
  String? projectId,
) {
  if (categoryId != null &&
      !dataSource.categories.any((c) => c.id == categoryId)) {
    return ToolHandlerOutput.error(
      code: 'invalid_category',
      message:
          'Category "$categoryId" does not exist. Call list_projects_categories first.',
    );
  }
  if (projectId != null) {
    Project? project;
    for (final p in dataSource.projects) {
      if (p.id == projectId) {
        project = p;
        break;
      }
    }
    if (project == null) {
      return ToolHandlerOutput.error(
        code: 'invalid_project',
        message:
            'Project "$projectId" does not exist. Call list_projects_categories first.',
      );
    }
    if (categoryId != null && project.categoryId != categoryId) {
      return const ToolHandlerOutput.error(
        code: 'project_category_mismatch',
        message: 'Selected project does not belong to the given category_id.',
      );
    }
  }
  return null;
}

({LifeTask? task, ToolHandlerOutput? error}) _resolveTaskById(
  AiReadDataSource dataSource,
  String rawId,
) {
  for (final task in dataSource.tasks) {
    if (task.id == rawId) return (task: task, error: null);
  }
  // If model accidentally passed a title instead of UUID, report candidates clearly.
  final lower = rawId.trim().toLowerCase();
  final titleMatches = dataSource.tasks
      .where((t) => t.title.toLowerCase() == lower)
      .toList();
  if (titleMatches.length > 1) {
    final summary = titleMatches
        .map(
          (t) =>
              '${t.id} (scheduled=${t.scheduledDate ?? 'none'}, deadline=${t.deadlineDate ?? 'none'})',
        )
        .join('; ');
    return (
      task: null,
      error: ToolHandlerOutput.error(
        code: 'ambiguous_target',
        message:
            'Multiple tasks match "$rawId". Ask the user or pass an exact UUID: $summary',
      ),
    );
  }
  return (
    task: null,
    error: ToolHandlerOutput.error(
      code: 'not_found',
      message:
          'Task "$rawId" was not found. Use the exact UUID returned by list_tasks.',
    ),
  );
}
