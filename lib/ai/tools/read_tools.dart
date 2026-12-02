import '../../app/app_controller.dart';
import '../../data/life_repository.dart';
import '../../domain/habits.dart';
import '../../domain/models.dart';
import '../../domain/scheduling_engine.dart';
import '../../domain/task_composition.dart';
import '../../l10n/app_locale.dart';
import '../core/permission_policy.dart';
import '../core/tool_registry.dart';
import '../providers/model_provider.dart';
import 'habit_tools.dart';
import 'tool_result_codec.dart';

/// Strictly read-only data boundary exposed to AI read tools.
///
/// By construction, this interface contains ZERO mutation methods, guaranteeing
/// that read-only tools cannot call any write path on [AppController] or
/// [LifeRepository].
abstract class AiReadDataSource {
  List<LifeTask> get tasks;
  List<Category> get categories;
  List<Project> get projects;
  List<WorkSession> get sessions;
  List<TaskChecklistItem> get checklistItems;
  Map<String, String> get taskParents;
  List<TaskDependency> get dependencies;
  List<Habit> get habits;
  List<HabitEntry> get habitEntries;
  List<HabitRestDay> get habitRestDays;
  AvailabilityPlan get availability;
  int get firstWeekday;
  AppLanguage get language;

  /// Expands recurring and single fixed events for local date range `[from, through]`.
  Future<List<FixedEvent>> eventOccurrences(String from, String through);
}

/// Production [AiReadDataSource] backed by [AppController] read-only getters
/// and upstream recurrence expansion (`repository.eventOccurrences`).
class AppControllerReadDataSource implements AiReadDataSource {
  const AppControllerReadDataSource(this._controller);

  final AppController _controller;

  @override
  List<LifeTask> get tasks => _controller.tasks;

  @override
  List<Category> get categories => _controller.categories;

  @override
  List<Project> get projects => _controller.projects;

  @override
  List<WorkSession> get sessions => _controller.sessions;

  @override
  List<TaskChecklistItem> get checklistItems => _controller.checklistItems;

  @override
  Map<String, String> get taskParents => _controller.taskParents;

  @override
  List<TaskDependency> get dependencies => _controller.dependencies;

  @override
  List<Habit> get habits => _controller.habits;

  @override
  List<HabitEntry> get habitEntries => _controller.habitEntries;

  @override
  List<HabitRestDay> get habitRestDays => _controller.habitRestDays;

  @override
  AvailabilityPlan get availability => _controller.availability;

  @override
  int get firstWeekday => _controller.firstWeekday;

  @override
  AppLanguage get language => _controller.language;

  @override
  Future<List<FixedEvent>> eventOccurrences(String from, String through) =>
      _controller.repository.eventOccurrences(from, through);
}

/// Registers Phase 1 read-only tools into [registry].
void registerReadTools(ToolRegistry registry, AiReadDataSource dataSource) {
  registry.register(_buildGetCurrentContextTool(dataSource));
  registry.register(_buildListTasksTool(dataSource));
  registry.register(_buildGetTaskTool(dataSource));
  registry.register(_buildListCalendarTool(dataSource));
  registry.register(_buildListProjectsCategoriesTool(dataSource));
  registry.register(_buildGetAvailabilityTool(dataSource));
  registry.register(_buildFindFreeSlotsTool(dataSource));
  registerHabitReadTools(registry, dataSource);
}

RegisteredTool _buildFindFreeSlotsTool(
  AiReadDataSource dataSource,
) => RegisteredTool(
  permission: ToolPermission.read,
  definition: const ToolDefinition(
    name: 'find_free_slots',
    description: 'Finds upcoming free time within configured availability, excluding fixed events and booked work sessions. Supply local dates and the desired block length. Returns up to six non-overlapping choices.',
    parametersSchema: {
      'type': 'object',
      'required': ['from', 'through', 'duration_minutes'],
      'properties': {
        'from': {'type': 'string', 'format': 'date'},
        'through': {'type': 'string', 'format': 'date'},
        'duration_minutes': {'type': 'integer', 'minimum': 1, 'maximum': 1440},
      },
      'additionalProperties': false,
    },
  ),
  handler: (args, ctx) async {
    final from = args['from'] as String;
    final through = args['through'] as String;
    final startDay = ToolResultCodec.parseLocalDate(from);
    final endDay = ToolResultCodec.parseLocalDate(through);
    if (endDay.isBefore(startDay) ||
        endDay.isAfter(
          DateTime(startDay.year, startDay.month, startDay.day + 30),
        )) {
      return const ToolHandlerOutput.error(
        code: 'invalid_date_range',
        message: 'Choose an ordered calendar range of at most 31 days.',
      );
    }
    final availability = dataSource.availability;
    if (availability.isEmpty) {
      return const ToolHandlerOutput.ok({
        'status': 'availability_not_configured',
        'slots': [],
      });
    }
    final now = ctx.now.toLocal();
    final effectiveFrom = now.isAfter(startDay)
        ? _ceilToFiveMinutes(now)
        : startDay;
    final slots = const SchedulingEngine().findFreeSlots(
      availability: availability,
      events: await dataSource.eventOccurrences(from, through),
      sessions: dataSource.sessions,
      from: effectiveFrom,
      through: endDay,
      duration: Duration(minutes: args['duration_minutes'] as int),
      limit: 6,
    );
    return ToolHandlerOutput.ok({
      'status': slots.isEmpty ? 'no_free_slots' : 'available',
      'slots': [
        for (final slot in slots)
          {
            'starts_at': ToolResultCodec.formatLocalDateTimeWithOffset(
              slot.start,
            ),
            'ends_at': ToolResultCodec.formatLocalDateTimeWithOffset(slot.end),
          },
      ],
    });
  },
);

DateTime _ceilToFiveMinutes(DateTime dt) {
  final truncated = DateTime(dt.year, dt.month, dt.day, dt.hour, dt.minute);
  final hasSubMinute =
      dt.second != 0 || dt.millisecond != 0 || dt.microsecond != 0;
  final remainder = truncated.minute % 5;
  if (remainder == 0 && !hasSubMinute) return truncated;
  final addMinutes = remainder == 0 ? 5 : 5 - remainder;
  return truncated.add(Duration(minutes: addMinutes));
}

RegisteredTool _buildGetCurrentContextTool(AiReadDataSource dataSource) =>
    RegisteredTool(
      permission: ToolPermission.read,
      definition: const ToolDefinition(
        name: 'get_current_context',
        description: 'Returns current local date/time, timezone offset, weekday, week start day, locale, and whether availability is configured.',
        parametersSchema: {
          'type': 'object',
          'properties': <String, Object?>{},
          'additionalProperties': false,
        },
      ),
      handler: (args, ctx) async {
        final localNow = ctx.now.isUtc ? ctx.now.toLocal() : ctx.now;
        final isZh = dataSource.language == AppLanguage.zh;
        return ToolHandlerOutput.ok({
          'now_local': ToolResultCodec.formatLocalDateTimeWithOffset(localNow),
          'today_date': localDate(localNow),
          'weekday': ToolResultCodec.weekdayName(localNow.weekday, zh: isZh),
          'weekday_number': localNow.weekday,
          'timezone': localNow.timeZoneName,
          'utc_offset': ToolResultCodec.formatUtcOffset(
            localNow.timeZoneOffset,
          ),
          'week_start': ToolResultCodec.weekdayName(
            dataSource.firstWeekday,
            zh: isZh,
          ),
          'week_start_number': dataSource.firstWeekday,
          'locale': isZh ? 'zh-CN' : 'en-US',
          'availability_configured': !dataSource.availability.isEmpty,
        });
      },
    );

RegisteredTool _buildListTasksTool(AiReadDataSource dataSource) =>
    RegisteredTool(
      permission: ToolPermission.read,
      definition: const ToolDefinition(
        name: 'list_tasks',
        description: 'Lists tasks filtered by scheduled/deadline date range, status, priority, project, category, or keyword. Returns compact fields with pagination.',
        parametersSchema: {
          'type': 'object',
          'properties': {
            'scheduled_from': {'type': 'string', 'format': 'date'},
            'scheduled_through': {'type': 'string', 'format': 'date'},
            'deadline_from': {'type': 'string', 'format': 'date'},
            'deadline_through': {'type': 'string', 'format': 'date'},
            'status': {
              'type': 'string',
              'enum': [
                'open',
                'all',
                'notStarted',
                'inProgress',
                'waiting',
                'onHold',
                'completed',
                'cancelled',
              ],
            },
            'priority': {'type': 'integer', 'minimum': 0, 'maximum': 3},
            'project_id': {'type': 'string', 'maxLength': 128},
            'category_id': {'type': 'string', 'maxLength': 128},
            'keyword': {'type': 'string', 'maxLength': 100},
            'include_unscheduled': {'type': 'boolean'},
            'limit': {'type': 'integer', 'minimum': 1, 'maximum': 50},
            'cursor': {'type': 'string', 'maxLength': 32},
          },
          'additionalProperties': false,
        },
      ),
      handler: (args, ctx) async {
        final scheduledFrom = args['scheduled_from'] as String?;
        final scheduledThrough = args['scheduled_through'] as String?;
        final deadlineFrom = args['deadline_from'] as String?;
        final deadlineThrough = args['deadline_through'] as String?;
        final statusFilter = (args['status'] as String?) ?? 'open';
        final priority = args['priority'] as int?;
        final projectId = args['project_id'] as String?;
        final categoryId = args['category_id'] as String?;
        final keyword = (args['keyword'] as String?)?.trim().toLowerCase();
        final includeUnscheduled =
            (args['include_unscheduled'] as bool?) ??
            (scheduledFrom == null && scheduledThrough == null);
        final limit = ((args['limit'] as int?) ?? 25).clamp(1, 50);
        final offset = int.tryParse((args['cursor'] as String?) ?? '') ?? 0;
        if (offset < 0) {
          return const ToolHandlerOutput.error(
            code: 'invalid_cursor',
            message: 'Cursor must be a non-negative integer string.',
          );
        }

        final filtered = <LifeTask>[];
        for (final task in dataSource.tasks) {
          if (!_matchesStatus(task.status, statusFilter)) continue;
          if (priority != null && task.priority != priority) continue;
          if (projectId != null && task.projectId != projectId) continue;
          if (categoryId != null && task.categoryId != categoryId) continue;

          if (scheduledFrom != null || scheduledThrough != null) {
            final sd = task.scheduledDate;
            if (sd == null) {
              if (!includeUnscheduled) continue;
            } else {
              if (scheduledFrom != null && sd.compareTo(scheduledFrom) < 0) {
                continue;
              }
              if (scheduledThrough != null &&
                  sd.compareTo(scheduledThrough) > 0) {
                continue;
              }
            }
          }

          if (deadlineFrom != null || deadlineThrough != null) {
            final dd = task.deadlineDate;
            if (dd == null) continue;
            if (deadlineFrom != null && dd.compareTo(deadlineFrom) < 0) {
              continue;
            }
            if (deadlineThrough != null && dd.compareTo(deadlineThrough) > 0) {
              continue;
            }
          }

          if (keyword != null && keyword.isNotEmpty) {
            final titleHit = task.title.toLowerCase().contains(keyword);
            final notesHit =
                ctx.sendNotes && task.notes.toLowerCase().contains(keyword);
            if (!titleHit && !notesHit) continue;
          }

          filtered.add(task);
        }

        // Deterministic sort: scheduledDate asc (null last), priority desc, title asc.
        filtered.sort((a, b) {
          final da = a.scheduledDate;
          final db = b.scheduledDate;
          if (da != db) {
            if (da == null) return 1;
            if (db == null) return -1;
            final cmp = da.compareTo(db);
            if (cmp != 0) return cmp;
          }
          final prio = b.priority.compareTo(a.priority);
          if (prio != 0) return prio;
          return a.title.compareTo(b.title);
        });

        final total = filtered.length;
        final page = offset >= total
            ? const <LifeTask>[]
            : filtered.skip(offset).take(limit).toList();
        final hasMore = offset + page.length < total;
        final nextCursor = hasMore ? '${offset + page.length}' : null;

        return ToolHandlerOutput.ok(
          {
            'total_matched': total,
            'tasks': [
              for (final task in page)
                _encodeTaskSummary(task, sendNotes: ctx.sendNotes),
            ],
          },
          truncated: hasMore,
          nextCursor: nextCursor,
        );
      },
    );

RegisteredTool _buildGetTaskTool(AiReadDataSource dataSource) => RegisteredTool(
  permission: ToolPermission.read,
  definition: const ToolDefinition(
    name: 'get_task',
    description: 'Fetches detailed information for a single task by its stable UUID, including checklist items, parent task, and prerequisite IDs.',
    parametersSchema: {
      'type': 'object',
      'required': ['task_id'],
      'properties': {
        'task_id': {'type': 'string', 'minLength': 1, 'maxLength': 128},
      },
      'additionalProperties': false,
    },
  ),
  handler: (args, ctx) async {
    final taskId = args['task_id'] as String;
    LifeTask? found;
    for (final task in dataSource.tasks) {
      if (task.id == taskId) {
        found = task;
        break;
      }
    }
    if (found == null) {
      return ToolHandlerOutput.error(
        code: 'not_found',
        message: 'Task "$taskId" was not found.',
      );
    }

    final checklist =
        dataSource.checklistItems
            .where((item) => item.taskId == taskId)
            .toList()
          ..sort((a, b) => a.position.compareTo(b.position));
    final prerequisites = dataSource.dependencies
        .where((dep) => dep.taskId == taskId)
        .map((dep) => dep.prerequisiteId)
        .toList();
    final parentId = dataSource.taskParents[taskId];

    final map = _encodeTaskSummary(found, sendNotes: ctx.sendNotes);
    map['parent_task_id'] = parentId;
    map['prerequisite_ids'] = prerequisites;
    map['checklist'] = [
      for (final item in checklist)
        {
          'id': item.id,
          'done': item.done,
          'untrusted_user_content': ToolResultCodec.untrustedFields({
            'title': item.title,
          }),
        },
    ];
    if (!ctx.sendNotes && found.notes.trim().isNotEmpty) {
      map['notes_omitted'] = true;
    }

    return ToolHandlerOutput.ok(map);
  },
);

RegisteredTool _buildListCalendarTool(
  AiReadDataSource dataSource,
) => RegisteredTool(
  permission: ToolPermission.read,
  definition: const ToolDefinition(
    name: 'list_calendar',
    description: 'Lists fixed calendar events (including recurring occurrences), scheduled work sessions, and tasks with scheduled_date inside a local date range [from, through] (max 62 days).',
    parametersSchema: {
      'type': 'object',
      'required': ['from', 'through'],
      'properties': {
        'from': {'type': 'string', 'format': 'date'},
        'through': {'type': 'string', 'format': 'date'},
      },
      'additionalProperties': false,
    },
  ),
  handler: (args, ctx) async {
    final from = args['from'] as String;
    final through = args['through'] as String;
    final fromDate = ToolResultCodec.parseLocalDate(from);
    final throughDate = ToolResultCodec.parseLocalDate(through);
    if (throughDate.isBefore(fromDate)) {
      return const ToolHandlerOutput.error(
        code: 'invalid_date_range',
        message: '"through" must be on or after "from".',
      );
    }
    if (throughDate.difference(fromDate).inDays > 62) {
      return const ToolHandlerOutput.error(
        code: 'range_too_large',
        message: 'Calendar range cannot exceed 62 days per query.',
      );
    }

    final occurrences = await dataSource.eventOccurrences(from, through);
    final activeEvents = occurrences.where((e) => !e.cancelled).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));

    final rangeStartLocal = fromDate;
    final rangeEndExclusiveLocal = throughDate.add(const Duration(days: 1));
    final matchingSessions = dataSource.sessions.where((session) {
      final startLocal = session.startsAt.toLocal();
      final endLocal = session.endsAt.toLocal();
      return endLocal.isAfter(rangeStartLocal) &&
          startLocal.isBefore(rangeEndExclusiveLocal);
    }).toList()..sort((a, b) => a.startsAt.compareTo(b.startsAt));

    final scheduledTasks =
        dataSource.tasks.where((task) {
          final sd = task.scheduledDate;
          return sd != null &&
              sd.compareTo(from) >= 0 &&
              sd.compareTo(through) <= 0;
        }).toList()..sort((a, b) {
          final cmp = a.scheduledDate!.compareTo(b.scheduledDate!);
          return cmp != 0 ? cmp : b.priority.compareTo(a.priority);
        });

    final taskTitlesById = {
      for (final task in dataSource.tasks) task.id: task.title,
    };

    return ToolHandlerOutput.ok({
      'from': from,
      'through': through,
      'events': [
        for (final event in activeEvents)
          {
            'id': event.id,
            'starts_at': ToolResultCodec.formatLocalDateTimeWithOffset(
              event.startsAt,
            ),
            'ends_at': ToolResultCodec.formatLocalDateTimeWithOffset(
              event.endsAt,
            ),
            'all_day': event.allDay,
            'category_id': event.categoryId,
            'reminder_minutes': event.reminderMinutes,
            'is_recurring': event.repeat != null || event.nominalDate != null,
            if (event.nominalDate != null) 'nominal_date': event.nominalDate,
            'untrusted_user_content': ToolResultCodec.untrustedFields({
              'title': event.title,
              'location': event.location,
              if (ctx.sendNotes) 'notes': event.notes,
            }),
          },
      ],
      'sessions': [
        for (final session in matchingSessions)
          {
            'id': session.id,
            'task_id': session.taskId,
            'starts_at': ToolResultCodec.formatLocalDateTimeWithOffset(
              session.startsAt,
            ),
            'ends_at': ToolResultCodec.formatLocalDateTimeWithOffset(
              session.endsAt,
            ),
            'outcome': session.outcome.name,
            'untrusted_user_content': ToolResultCodec.untrustedFields({
              'task_title': taskTitlesById[session.taskId],
            }),
          },
      ],
      'scheduled_tasks': [
        for (final task in scheduledTasks)
          _encodeTaskSummary(task, sendNotes: ctx.sendNotes),
      ],
    });
  },
);

RegisteredTool _buildListProjectsCategoriesTool(AiReadDataSource dataSource) =>
    RegisteredTool(
      permission: ToolPermission.read,
      definition: const ToolDefinition(
        name: 'list_projects_categories',
        description: 'Lists all existing categories and projects with their stable UUIDs and names.',
        parametersSchema: {
          'type': 'object',
          'properties': <String, Object?>{},
          'additionalProperties': false,
        },
      ),
      handler: (args, ctx) async => ToolHandlerOutput.ok({
        'categories': [
          for (final category in dataSource.categories)
            {
              'id': category.id,
              'untrusted_user_content': ToolResultCodec.untrustedFields({
                'name': category.name,
              }),
            },
        ],
        'projects': [
          for (final project in dataSource.projects)
            {
              'id': project.id,
              'category_id': project.categoryId,
              'untrusted_user_content': ToolResultCodec.untrustedFields({
                'name': project.name,
              }),
            },
        ],
      }),
    );

RegisteredTool _buildGetAvailabilityTool(AiReadDataSource dataSource) =>
    RegisteredTool(
      permission: ToolPermission.read,
      definition: const ToolDefinition(
        name: 'get_availability',
        description: 'Returns the user-configured weekly availability windows and date exceptions, or availability_not_configured if unset.',
        parametersSchema: {
          'type': 'object',
          'properties': <String, Object?>{},
          'additionalProperties': false,
        },
      ),
      handler: (args, ctx) async {
        final plan = dataSource.availability;
        if (plan.isEmpty) {
          return const ToolHandlerOutput.ok({
            'status': 'availability_not_configured',
          });
        }
        final isZh = dataSource.language == AppLanguage.zh;
        final weekly = <Map<String, Object?>>[];
        for (var weekday = 1; weekday <= 7; weekday++) {
          final windows = plan.weekly[weekday] ?? const <AvailabilityWindow>[];
          if (windows.isEmpty) continue;
          weekly.add({
            'weekday_number': weekday,
            'weekday': ToolResultCodec.weekdayName(weekday, zh: isZh),
            'windows': [
              for (final w in windows)
                {
                  'start': ToolResultCodec.formatMinuteOfDay(w.startMinute),
                  'end': ToolResultCodec.formatMinuteOfDay(w.endMinute),
                },
            ],
          });
        }
        final exceptions = <String, Object?>{};
        for (final entry in plan.exceptions.entries) {
          exceptions[entry.key] = [
            for (final w in entry.value)
              {
                'start': ToolResultCodec.formatMinuteOfDay(w.startMinute),
                'end': ToolResultCodec.formatMinuteOfDay(w.endMinute),
              },
          ];
        }
        return ToolHandlerOutput.ok({
          'status': 'configured',
          'weekly': weekly,
          if (exceptions.isNotEmpty) 'exceptions': exceptions,
        });
      },
    );

bool _matchesStatus(TaskStatus status, String filter) => switch (filter) {
  'all' => true,
  'open' => status != TaskStatus.completed && status != TaskStatus.cancelled,
  _ => status.name == filter,
};

Map<String, Object?> _encodeTaskSummary(
  LifeTask task, {
  required bool sendNotes,
}) => {
  'id': task.id,
  'status': task.status.name,
  'priority': task.priority,
  'scheduled_date': task.scheduledDate,
  'deadline_date': task.deadlineDate,
  'category_id': task.categoryId,
  'project_id': task.projectId,
  'planned_duration_minutes': task.plannedDurationMinutes,
  'remaining_work_minutes': task.remainingWorkMinutes,
  'scheduling_locked': task.schedulingLocked,
  'is_recurring': task.recurrenceSeriesId != null,
  'updated_at': task.updatedAt.toUtc().toIso8601String(),
  'untrusted_user_content': ToolResultCodec.untrustedFields({
    'title': task.title,
    if (sendNotes) 'notes': task.notes,
  }),
};
