import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../domain/habits.dart';
import '../../domain/models.dart';
import '../../domain/recurrence.dart';
import '../../l10n/app_locale.dart';
import '../changes/change_draft.dart';
import '../core/permission_policy.dart';
import '../core/tool_registry.dart';
import '../providers/model_provider.dart';
import 'read_tools.dart';
import 'tool_result_codec.dart';

const Uuid _habitRuleUuid = Uuid();

/// Registers read-only habit tools into [registry].
void registerHabitReadTools(
  ToolRegistry registry,
  AiReadDataSource dataSource,
) {
  registry.register(_buildListHabitsTool(dataSource));
  registry.register(_buildGetHabitTool(dataSource));
}

/// Registers write-intent habit draft tools into [registry].
///
/// INVARIANT: None of these tools EVER mutate SQLite or [AppController].
void registerHabitDraftTools(
  ToolRegistry registry,
  AiReadDataSource dataSource,
  ChangeDraftBuilder draftBuilder,
) {
  registry.register(_buildDraftCreateHabitTool(dataSource, draftBuilder));
  registry.register(_buildDraftUpdateHabitTool(dataSource, draftBuilder));
  registry.register(_buildDraftArchiveHabitTool(dataSource, draftBuilder));
}

RegisteredTool _buildListHabitsTool(AiReadDataSource dataSource) =>
    RegisteredTool(
      permission: ToolPermission.read,
      definition: const ToolDefinition(
        name: 'list_habits',
        description:
            'Lists habits with their recurrence schedule, active reminder windows, interval/fixed reminder rules, and status on a local date (defaults to today).',
        parametersSchema: {
          'type': 'object',
          'properties': {
            'include_archived': {'type': 'boolean'},
            'keyword': {'type': 'string', 'maxLength': 100},
            'date': {'type': 'string', 'format': 'date'},
          },
          'additionalProperties': false,
        },
      ),
      handler: (args, ctx) async {
        final includeArchived = (args['include_archived'] as bool?) ?? false;
        final keyword = (args['keyword'] as String?)?.trim().toLowerCase();
        final today = localDate(ctx.now.toLocal());
        final day = (args['date'] as String?) ?? today;

        final filtered = <Habit>[];
        for (final habit in dataSource.habits) {
          if (!includeArchived && habit.archivedAt != null) continue;
          if (keyword != null && keyword.isNotEmpty) {
            final titleHit = habit.title.toLowerCase().contains(keyword);
            final notesHit =
                ctx.sendNotes && habit.notes.toLowerCase().contains(keyword);
            final ruleHit = habit.reminderPlan.rules.any(
              (rule) => rule.label.toLowerCase().contains(keyword),
            );
            if (!titleHit && !notesHit && !ruleHit) continue;
          }
          filtered.add(habit);
        }

        return ToolHandlerOutput.ok({
          'date': day,
          'total_matched': filtered.length,
          'habits': [
            for (final habit in filtered)
              _encodeHabitSummary(
                habit,
                dataSource: dataSource,
                day: day,
                today: today,
                sendNotes: ctx.sendNotes,
              ),
          ],
        });
      },
    );

RegisteredTool _buildGetHabitTool(AiReadDataSource dataSource) =>
    RegisteredTool(
      permission: ToolPermission.read,
      definition: const ToolDefinition(
        name: 'get_habit',
        description:
            'Fetches detailed information for a single habit by its exact UUID, including its reminder plan, recent entries, rest days, and statistics.',
        parametersSchema: {
          'type': 'object',
          'required': ['habit_id'],
          'properties': {
            'habit_id': {'type': 'string', 'minLength': 1, 'maxLength': 128},
          },
          'additionalProperties': false,
        },
      ),
      handler: (args, ctx) async {
        final lookup = _resolveHabitById(
          dataSource,
          args['habit_id'] as String,
          includeArchived: true,
        );
        if (lookup.error != null) return lookup.error!;
        final habit = lookup.habit!;
        final today = localDate(ctx.now.toLocal());

        final entries =
            dataSource.habitEntries.where((e) => e.habitId == habit.id).toList()
              ..sort((a, b) => b.localDate.compareTo(a.localDate));
        final restDays =
            dataSource.habitRestDays
                .where((r) => r.habitId == habit.id)
                .toList()
              ..sort((a, b) => b.localDate.compareTo(a.localDate));

        final todayDate = ToolResultCodec.parseLocalDate(today);
        final weekStart = localDate(
          todayDate.subtract(
            Duration(
              days: (todayDate.weekday - dataSource.firstWeekday + 7) % 7,
            ),
          ),
        );
        final monthStart = localDate(DateTime(todayDate.year, todayDate.month));
        final weekStats = HabitStatistics.calculate(
          habit: habit,
          entries: entries,
          restDays: restDays,
          fromDate: weekStart,
          throughDate: today,
          today: today,
        );
        final monthStats = HabitStatistics.calculate(
          habit: habit,
          entries: entries,
          restDays: restDays,
          fromDate: monthStart,
          throughDate: today,
          today: today,
        );

        final map = _encodeHabitSummary(
          habit,
          dataSource: dataSource,
          day: today,
          today: today,
          sendNotes: ctx.sendNotes,
        );
        map['recent_entries'] = [
          for (final entry in entries.take(14))
            {
              'local_date': entry.localDate,
              'value': entry.value,
              'succeeded': habit.succeeds(entry.value),
              if (ctx.sendNotes && entry.notes.isNotEmpty)
                'untrusted_user_content': ToolResultCodec.untrustedFields({
                  'notes': entry.notes,
                }),
            },
        ];
        map['recent_rest_days'] = [
          for (final rest in restDays.take(14)) rest.localDate,
        ];
        map['stats'] = {
          'streak': monthStats.streak,
          'week': {
            'due': weekStats.due,
            'successful': weekStats.successful,
            'completion_rate': double.parse(
              weekStats.completionRate.toStringAsFixed(3),
            ),
          },
          'month': {
            'due': monthStats.due,
            'successful': monthStats.successful,
            'completion_rate': double.parse(
              monthStats.completionRate.toStringAsFixed(3),
            ),
          },
        };
        if (!ctx.sendNotes && habit.notes.trim().isNotEmpty) {
          map['notes_omitted'] = true;
        }
        return ToolHandlerOutput.ok(map);
      },
    );

const Map<String, Object?> _activeWindowsSchema = {
  'type': 'array',
  'maxItems': HabitReminderPlan.maxWindows,
  'items': {
    'type': 'object',
    'required': ['start', 'end'],
    'properties': {
      'start': {'type': 'string', 'minLength': 4, 'maxLength': 5},
      'end': {'type': 'string', 'minLength': 4, 'maxLength': 5},
    },
    'additionalProperties': false,
  },
};

const Map<String, Object?> _reminderRulesSchema = {
  'type': 'array',
  'maxItems': HabitReminderPlan.maxRules,
  'items': {
    'type': 'object',
    'required': ['mode'],
    'properties': {
      'id': {'type': 'string', 'minLength': 1, 'maxLength': 128},
      'mode': {
        'type': 'string',
        'enum': ['interval', 'fixed'],
      },
      'interval_minutes': {
        'type': 'integer',
        'minimum': HabitReminderRule.minIntervalMinutes,
        'maximum': HabitReminderRule.maxIntervalMinutes,
      },
      'local_time': {'type': 'string', 'minLength': 4, 'maxLength': 5},
      'label': {'type': 'string', 'maxLength': 200},
      'include_window_start': {'type': 'boolean'},
      'stop_when_completed_today': {'type': 'boolean'},
      'enabled': {'type': 'boolean'},
    },
    'additionalProperties': false,
  },
};

RegisteredTool _buildDraftCreateHabitTool(
  AiReadDataSource dataSource,
  ChangeDraftBuilder draftBuilder,
) => RegisteredTool(
  permission: ToolPermission.draft,
  definition: const ToolDefinition(
    name: 'draft_create_habit',
    description:
        'Drafts creating a new habit or recurring routine with optional active time windows (HH:MM) and periodic interval or fixed-time reminder rules. Does NOT save immediately—requires user confirmation.',
    parametersSchema: {
      'type': 'object',
      'required': ['title'],
      'properties': {
        'title': {'type': 'string', 'minLength': 1, 'maxLength': 200},
        'notes': {'type': 'string', 'maxLength': 2000},
        'kind': {
          'type': 'string',
          'enum': ['binary', 'minimum', 'maximum'],
        },
        'target': {'type': 'number', 'minimum': 0.0001},
        'unit': {'type': 'string', 'maxLength': 40},
        'schedule_kind': {
          'type': 'string',
          'enum': ['daily', 'weekly', 'weekdays', 'monthly', 'yearly'],
        },
        'interval': {'type': 'integer', 'minimum': 1, 'maximum': 365},
        'weekdays': {
          'type': 'array',
          'maxItems': 7,
          'items': {'type': 'integer', 'minimum': 1, 'maximum': 7},
        },
        'start_date': {'type': 'string', 'format': 'date'},
        'end_date': {'type': 'string', 'format': 'date'},
        'reminder_enabled': {'type': 'boolean'},
        'active_windows': _activeWindowsSchema,
        'reminder_rules': _reminderRulesSchema,
      },
      'additionalProperties': false,
    },
  ),
  handler: (args, ctx) async {
    final isZh = dataSource.language == AppLanguage.zh;
    final title = (args['title'] as String).trim();
    if (title.isEmpty) {
      return const ToolHandlerOutput.error(
        code: 'invalid_arguments',
        message: 'Habit title cannot be blank.',
      );
    }

    final notes = (args['notes'] as String?) ?? '';
    final kind = HabitKind.values.byName((args['kind'] as String?) ?? 'binary');
    final target = (args['target'] as num?)?.toDouble();
    final unit = ((args['unit'] as String?) ?? '').trim();
    final kindError = _validateKindTarget(kind, target, unit);
    if (kindError != null) return kindError;

    final scheduleKind = RecurrenceKind.values.byName(
      (args['schedule_kind'] as String?) ?? 'daily',
    );
    final interval = (args['interval'] as int?) ?? 1;
    final rawWeekdays = (args['weekdays'] as List?)?.cast<int>().toSet() ?? {};
    final today = localDate(ctx.now.toLocal());
    final rawStartDate = args['start_date'] as String?;
    final endDate = args['end_date'] as String?;
    final warnings = <String>[];

    final ruleResult = _buildRecurrenceRule(
      scheduleKind: scheduleKind,
      interval: interval,
      weekdays: rawWeekdays,
      requestedStartDate: rawStartDate,
      fallbackDate: today,
      endDate: endDate,
      isZh: isZh,
      warnings: warnings,
    );
    if (ruleResult.error != null) return ruleResult.error!;
    final rule = ruleResult.rule!;

    final planResult = _parseReminderPlanArgs(
      args: args,
      base: const HabitReminderPlan(),
    );
    if (planResult.error != null) return planResult.error!;
    final reminderPlan = planResult.plan!;

    final previewTimes = [
      for (final m in HabitReminderSchedule.previewMinutesForPlan(reminderPlan))
        HabitTimeWindow.formatClockMinute(m),
    ];

    final after = _encodeHabitSnapshot(
      title: title,
      notes: notes,
      kind: kind,
      target: kind == HabitKind.binary ? null : target,
      unit: kind == HabitKind.binary ? '' : unit,
      rule: rule,
      reminderPlan: reminderPlan,
      previewTimes: previewTimes,
    );

    final item = draftBuilder.add(
      kind: ChangeKind.createHabit,
      title: title,
      targetType: 'habit',
      after: after,
      warnings: warnings,
      assignTempRef: true,
    );

    return ToolHandlerOutput.ok({
      'status': 'drafted',
      'draft_item_id': item.id,
      'temp_ref': item.tempRef,
      'applied': false,
      'start_date': rule.startDate,
      if (previewTimes.isNotEmpty) 'preview_times': previewTimes,
      if (warnings.isNotEmpty) 'warnings': warnings,
    });
  },
);

RegisteredTool _buildDraftUpdateHabitTool(
  AiReadDataSource dataSource,
  ChangeDraftBuilder draftBuilder,
) => RegisteredTool(
  permission: ToolPermission.draft,
  definition: const ToolDefinition(
    name: 'draft_update_habit',
    description:
        'Drafts modifying an existing active habit by its exact UUID (title, notes, kind/target/unit, schedule, active reminder windows, interval/fixed reminder rules, or pausing reminders). Does NOT apply immediately.',
    parametersSchema: {
      'type': 'object',
      'required': ['habit_id'],
      'properties': {
        'habit_id': {'type': 'string', 'minLength': 1, 'maxLength': 128},
        'title': {'type': 'string', 'minLength': 1, 'maxLength': 200},
        'notes': {'type': 'string', 'maxLength': 2000},
        'kind': {
          'type': 'string',
          'enum': ['binary', 'minimum', 'maximum'],
        },
        'target': {'type': 'number', 'minimum': 0.0001},
        'unit': {'type': 'string', 'maxLength': 40},
        'schedule_kind': {
          'type': 'string',
          'enum': ['daily', 'weekly', 'weekdays', 'monthly', 'yearly'],
        },
        'interval': {'type': 'integer', 'minimum': 1, 'maximum': 365},
        'weekdays': {
          'type': 'array',
          'maxItems': 7,
          'items': {'type': 'integer', 'minimum': 1, 'maximum': 7},
        },
        'start_date': {'type': 'string', 'format': 'date'},
        'end_date': {'type': 'string', 'format': 'date'},
        'clear_end_date': {'type': 'boolean'},
        'reminder_enabled': {'type': 'boolean'},
        'active_windows': _activeWindowsSchema,
        'reminder_rules': _reminderRulesSchema,
        'clear_reminders': {'type': 'boolean'},
      },
      'additionalProperties': false,
    },
  ),
  handler: (args, ctx) async {
    final isZh = dataSource.language == AppLanguage.zh;
    final lookup = _resolveHabitById(
      dataSource,
      args['habit_id'] as String,
      includeArchived: true,
    );
    if (lookup.error != null) return lookup.error!;
    final habit = lookup.habit!;
    if (habit.archivedAt != null) {
      return const ToolHandlerOutput.error(
        code: 'habit_archived',
        message:
            'Archived habits cannot be edited directly. Restore it first with draft_archive_habit(archived: false).',
      );
    }

    final nextTitle = args.containsKey('title')
        ? (args['title'] as String).trim()
        : habit.title;
    if (nextTitle.isEmpty) {
      return const ToolHandlerOutput.error(
        code: 'invalid_arguments',
        message: 'Habit title cannot be blank.',
      );
    }
    final nextNotes = args.containsKey('notes')
        ? args['notes'] as String
        : habit.notes;
    final nextKind = args.containsKey('kind')
        ? HabitKind.values.byName(args['kind'] as String)
        : habit.kind;
    final nextTarget = nextKind == HabitKind.binary
        ? null
        : (args.containsKey('target')
              ? (args['target'] as num?)?.toDouble()
              : habit.target);
    final nextUnit = nextKind == HabitKind.binary
        ? ''
        : (args.containsKey('unit')
              ? (args['unit'] as String).trim()
              : habit.unit);
    final kindError = _validateKindTarget(nextKind, nextTarget, nextUnit);
    if (kindError != null) return kindError;

    final nextScheduleKind = args.containsKey('schedule_kind')
        ? RecurrenceKind.values.byName(args['schedule_kind'] as String)
        : habit.rule.kind;
    final nextInterval = args.containsKey('interval')
        ? args['interval'] as int
        : habit.rule.interval;
    final nextWeekdays = nextScheduleKind == RecurrenceKind.weekdays
        ? (args.containsKey('weekdays')
              ? (args['weekdays'] as List).cast<int>().toSet()
              : habit.rule.weekdays)
        : const <int>{};
    final nextEndDate = args['clear_end_date'] == true
        ? null
        : (args.containsKey('end_date')
              ? args['end_date'] as String?
              : habit.rule.endDate);
    final warnings = <String>[];
    final ruleResult = _buildRecurrenceRule(
      scheduleKind: nextScheduleKind,
      interval: nextInterval,
      weekdays: nextWeekdays,
      requestedStartDate: args.containsKey('start_date')
          ? args['start_date'] as String?
          : habit.rule.startDate,
      fallbackDate: habit.rule.startDate,
      endDate: nextEndDate,
      isZh: isZh,
      warnings: warnings,
    );
    if (ruleResult.error != null) return ruleResult.error!;
    final nextRule = ruleResult.rule!;

    final HabitReminderPlan nextPlan;
    if (args['clear_reminders'] == true) {
      nextPlan = const HabitReminderPlan();
    } else {
      final planResult = _parseReminderPlanArgs(
        args: args,
        base: habit.reminderPlan,
      );
      if (planResult.error != null) return planResult.error!;
      nextPlan = planResult.plan!;
    }

    final beforePreviewTimes = [
      for (final m in HabitReminderSchedule.previewMinutesForPlan(
        habit.reminderPlan,
      ))
        HabitTimeWindow.formatClockMinute(m),
    ];
    final afterPreviewTimes = [
      for (final m in HabitReminderSchedule.previewMinutesForPlan(nextPlan))
        HabitTimeWindow.formatClockMinute(m),
    ];

    final before = _encodeHabitSnapshot(
      title: habit.title,
      notes: habit.notes,
      kind: habit.kind,
      target: habit.target,
      unit: habit.unit,
      rule: habit.rule,
      reminderPlan: habit.reminderPlan,
      previewTimes: beforePreviewTimes,
    );
    final after = _encodeHabitSnapshot(
      title: nextTitle,
      notes: nextNotes,
      kind: nextKind,
      target: nextTarget,
      unit: nextUnit,
      rule: nextRule,
      reminderPlan: nextPlan,
      previewTimes: afterPreviewTimes,
    );

    if (jsonEncode(before) == jsonEncode(after)) {
      return const ToolHandlerOutput.error(
        code: 'no_changes',
        message: 'No habit fields changed compared to the current habit.',
      );
    }

    final item = draftBuilder.add(
      kind: ChangeKind.updateHabit,
      title: habit.title,
      targetId: habit.id,
      targetType: 'habit',
      targetUpdatedAt: habit.updatedAt.toUtc().toIso8601String(),
      before: before,
      after: after,
      warnings: warnings,
    );

    return ToolHandlerOutput.ok({
      'status': 'drafted',
      'draft_item_id': item.id,
      'applied': false,
      if (afterPreviewTimes.isNotEmpty) 'preview_times': afterPreviewTimes,
      if (warnings.isNotEmpty) 'warnings': warnings,
    });
  },
);

RegisteredTool _buildDraftArchiveHabitTool(
  AiReadDataSource dataSource,
  ChangeDraftBuilder draftBuilder,
) => RegisteredTool(
  permission: ToolPermission.draft,
  definition: const ToolDefinition(
    name: 'draft_archive_habit',
    description:
        'Drafts archiving (pausing/removing from active habits while keeping history) or restoring an existing habit by its exact UUID. Does NOT apply immediately.',
    parametersSchema: {
      'type': 'object',
      'required': ['habit_id', 'archived'],
      'properties': {
        'habit_id': {'type': 'string', 'minLength': 1, 'maxLength': 128},
        'archived': {'type': 'boolean'},
      },
      'additionalProperties': false,
    },
  ),
  handler: (args, ctx) async {
    final isZh = dataSource.language == AppLanguage.zh;
    final lookup = _resolveHabitById(
      dataSource,
      args['habit_id'] as String,
      includeArchived: true,
    );
    if (lookup.error != null) return lookup.error!;
    final habit = lookup.habit!;
    final archived = args['archived'] as bool;
    final wasArchived = habit.archivedAt != null;
    if (wasArchived == archived) {
      return const ToolHandlerOutput.error(
        code: 'no_changes',
        message: 'Habit is already in the requested archive state.',
      );
    }

    final warnings = <String>[
      if (archived)
        isZh
            ? '习惯将被归档并停止提醒；打卡记录和休息日会保留，可随时恢复。'
            : 'Habit will be archived and reminders stopped; logs and rest days stay saved and can be restored anytime.',
    ];

    final item = draftBuilder.add(
      kind: ChangeKind.archiveHabit,
      title: habit.title,
      targetId: habit.id,
      targetType: 'habit',
      targetUpdatedAt: habit.updatedAt.toUtc().toIso8601String(),
      before: {'archived': wasArchived, 'title': habit.title},
      after: {'archived': archived},
      warnings: warnings,
    );

    return ToolHandlerOutput.ok({
      'status': 'drafted',
      'draft_item_id': item.id,
      'applied': false,
    });
  },
);

ToolHandlerOutput? _validateKindTarget(
  HabitKind kind,
  double? target,
  String unit,
) {
  if (kind == HabitKind.binary) {
    if (target != null || unit.isNotEmpty) {
      return const ToolHandlerOutput.error(
        code: 'invalid_arguments',
        message: 'Binary (Yes/No) habits cannot specify a numeric target or unit.',
      );
    }
    return null;
  }
  if (target == null || !target.isFinite || target <= 0) {
    return const ToolHandlerOutput.error(
      code: 'invalid_arguments',
      message: 'Minimum/maximum habits require a positive numeric target.',
    );
  }
  return null;
}

({RecurrenceRule? rule, ToolHandlerOutput? error}) _buildRecurrenceRule({
  required RecurrenceKind scheduleKind,
  required int interval,
  required Set<int> weekdays,
  required String? requestedStartDate,
  required String fallbackDate,
  required String? endDate,
  required bool isZh,
  required List<String> warnings,
}) {
  if (scheduleKind == RecurrenceKind.weekdays && weekdays.isEmpty) {
    return (
      rule: null,
      error: const ToolHandlerOutput.error(
        code: 'invalid_arguments',
        message:
            'Specify at least one weekday (1=Mon .. 7=Sun) when schedule_kind is "weekdays".',
      ),
    );
  }
  var startDate = requestedStartDate ?? fallbackDate;
  if (scheduleKind == RecurrenceKind.weekdays) {
    final parsedStart = ToolResultCodec.parseLocalDate(startDate);
    if (!weekdays.contains(parsedStart.weekday)) {
      var snapped = startDate;
      for (var offset = 1; offset <= 7; offset++) {
        final candidate = RecurrenceRule.shiftDate(startDate, offset);
        if (weekdays.contains(ToolResultCodec.parseLocalDate(candidate).weekday)) {
          snapped = candidate;
          break;
        }
      }
      if (snapped != startDate) {
        warnings.add(
          isZh
              ? '开始日期已自动调整为最近的生效工作日：$snapped。'
              : 'Start date was adjusted to the next matching weekday: $snapped.',
        );
        startDate = snapped;
      }
    }
  }
  try {
    final rule = RecurrenceRule(
      kind: scheduleKind,
      startDate: startDate,
      interval: interval,
      weekdays: scheduleKind == RecurrenceKind.weekdays ? weekdays : const {},
      endDate: endDate,
    );
    return (rule: rule, error: null);
  } on ArgumentError catch (e) {
    return (
      rule: null,
      error: ToolHandlerOutput.error(
        code: 'invalid_schedule',
        message: e.message?.toString() ?? e.toString(),
      ),
    );
  }
}

({HabitReminderPlan? plan, ToolHandlerOutput? error}) _parseReminderPlanArgs({
  required Map<String, dynamic> args,
  required HabitReminderPlan base,
}) {
  try {
    final hasWindows = args.containsKey('active_windows');
    final hasRules = args.containsKey('reminder_rules');
    final hasEnabled = args.containsKey('reminder_enabled');

    final windows = hasWindows
        ? <HabitTimeWindow>[
            for (final raw in args['active_windows'] as List)
              () {
                final map = Map<String, dynamic>.from(raw as Map);
                final start = HabitTimeWindow.parseClockMinute(
                  map['start'] as String,
                );
                final end = HabitTimeWindow.parseClockMinute(
                  map['end'] as String,
                  allow2400: true,
                );
                if (end <= start) {
                  throw FormatException(
                    'Active window end (${map['end']}) must be after start (${map['start']}).',
                  );
                }
                return HabitTimeWindow(start, end);
              }(),
          ]
        : base.windows;

    final rules = hasRules
        ? <HabitReminderRule>[
            for (final raw in args['reminder_rules'] as List)
              () {
                final map = Map<String, dynamic>.from(raw as Map);
                final mode = HabitReminderMode.values.byName(
                  map['mode'] as String,
                );
                final rawId = (map['id'] as String?)?.trim();
                final id = (rawId == null || rawId.isEmpty)
                    ? _habitRuleUuid.v4()
                    : rawId;
                final label = ((map['label'] as String?) ?? '').trim();
                final enabled = (map['enabled'] as bool?) ?? true;
                final includeWindowStart =
                    (map['include_window_start'] as bool?) ?? false;
                final stopWhenCompleted =
                    map['stop_when_completed_today'] as bool?;
                int? localMinute;
                int? intervalMinutes;
                if (mode == HabitReminderMode.fixed) {
                  final rawTime = map['local_time'] as String?;
                  if (rawTime == null || rawTime.trim().isEmpty) {
                    throw const FormatException(
                      'Fixed reminder rules require "local_time" (HH:MM).',
                    );
                  }
                  localMinute = HabitTimeWindow.parseClockMinute(rawTime);
                } else {
                  intervalMinutes = map['interval_minutes'] as int?;
                  if (intervalMinutes == null) {
                    throw const FormatException(
                      'Interval reminder rules require "interval_minutes".',
                    );
                  }
                }
                return HabitReminderRule(
                  id: id,
                  mode: mode,
                  localMinute: localMinute,
                  intervalMinutes: intervalMinutes,
                  includeWindowStart: includeWindowStart,
                  stopWhenCompletedToday: stopWhenCompleted,
                  label: label,
                  enabled: enabled,
                );
              }(),
          ]
        : base.rules;

    final enabled = hasEnabled
        ? (args['reminder_enabled'] as bool)
        : (hasRules ? rules.any((r) => r.enabled) : base.enabled);

    final plan = HabitReminderPlan(
      enabled: enabled,
      windows: windows,
      rules: rules,
    ).validated();
    return (plan: plan, error: null);
  } on FormatException catch (e) {
    return (
      plan: null,
      error: ToolHandlerOutput.error(
        code: 'invalid_reminder_plan',
        message: e.message,
      ),
    );
  }
}

Map<String, Object?> _encodeHabitSnapshot({
  required String title,
  required String notes,
  required HabitKind kind,
  required double? target,
  required String unit,
  required RecurrenceRule rule,
  required HabitReminderPlan reminderPlan,
  required List<String> previewTimes,
}) => {
  'title': title,
  'notes': notes,
  'kind': kind.name,
  'target': target,
  'unit': unit,
  'schedule_kind': rule.kind.name,
  'start_date': rule.startDate,
  'interval': rule.interval,
  'weekdays': rule.weekdays.toList()..sort(),
  'end_date': rule.endDate,
  'reminder_plan': reminderPlan.toJson(),
  'preview_times': previewTimes,
};

Map<String, Object?> _encodeHabitSummary(
  Habit habit, {
  required AiReadDataSource dataSource,
  required String day,
  required String today,
  required bool sendNotes,
}) {
  final entry = dataSource.habitEntries
      .where((e) => e.habitId == habit.id && e.localDate == day)
      .firstOrNull;
  final isRestDay = dataSource.habitRestDays.any(
    (r) => r.habitId == habit.id && r.localDate == day,
  );
  final stats = HabitStatistics.calculate(
    habit: habit,
    entries: dataSource.habitEntries,
    restDays: dataSource.habitRestDays,
    fromDate: habit.rule.startDate,
    throughDate: day.compareTo(today) > 0 ? today : day,
    today: today,
  );
  final plan = habit.reminderPlan;
  final previewTimes = [
    for (final m in HabitReminderSchedule.previewMinutesForPlan(plan))
      HabitTimeWindow.formatClockMinute(m),
  ];

  return {
    'id': habit.id,
    'kind': habit.kind.name,
    'target': habit.target,
    'unit': habit.unit,
    'archived': habit.archivedAt != null,
    'updated_at': habit.updatedAt.toUtc().toIso8601String(),
    'schedule': {
      'kind': habit.rule.kind.name,
      'start_date': habit.rule.startDate,
      'interval': habit.rule.interval,
      'weekdays': habit.rule.weekdays.toList()..sort(),
      'end_date': habit.rule.endDate,
    },
    'reminder_plan': {
      'enabled': plan.enabled,
      'windows': [
        for (final w in plan.windows)
          {'start': w.startLabel, 'end': w.endLabel},
      ],
      'rules': [
        for (final r in plan.rules)
          {
            'id': r.id,
            'mode': r.mode.name,
            if (r.localMinute != null)
              'local_time': HabitTimeWindow.formatClockMinute(r.localMinute!),
            if (r.intervalMinutes != null)
              'interval_minutes': r.intervalMinutes,
            'include_window_start': r.includeWindowStart,
            'stop_when_completed_today': r.stopWhenCompletedToday,
            'enabled': r.enabled,
            if (r.label.isNotEmpty)
              'untrusted_user_content': ToolResultCodec.untrustedFields({
                'label': r.label,
              }),
          },
      ],
      if (previewTimes.isNotEmpty) 'daily_preview_times': previewTimes,
    },
    'date_status': {
      'scheduled': habit.scheduledOn(day),
      'logged_value': entry?.value,
      'succeeded': entry != null && habit.succeeds(entry.value),
      'is_rest_day': isRestDay,
      'streak': stats.streak,
    },
    'untrusted_user_content': ToolResultCodec.untrustedFields({
      'title': habit.title,
      if (sendNotes) 'notes': habit.notes,
    }),
  };
}

({Habit? habit, ToolHandlerOutput? error}) _resolveHabitById(
  AiReadDataSource dataSource,
  String rawId, {
  required bool includeArchived,
}) {
  final pool = includeArchived
      ? dataSource.habits
      : dataSource.habits.where((h) => h.archivedAt == null).toList();
  for (final habit in pool) {
    if (habit.id == rawId) return (habit: habit, error: null);
  }
  final lower = rawId.trim().toLowerCase();
  final titleMatches = pool
      .where((h) => h.title.toLowerCase() == lower)
      .toList();
  if (titleMatches.length > 1) {
    final summary = titleMatches
        .map((h) => '${h.id} (archived=${h.archivedAt != null})')
        .join('; ');
    return (
      habit: null,
      error: ToolHandlerOutput.error(
        code: 'ambiguous_target',
        message:
            'Multiple habits match "$rawId". Pass an exact UUID from list_habits: $summary',
      ),
    );
  }
  return (
    habit: null,
    error: ToolHandlerOutput.error(
      code: 'not_found',
      message:
          'Habit "$rawId" was not found. Use the exact UUID returned by list_habits.',
    ),
  );
}
