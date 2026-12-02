import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../ai/changes/change_draft.dart';
import '../../ai/tools/tool_result_codec.dart';
import '../../domain/habits.dart';
import '../../domain/recurrence.dart';
import '../../l10n/app_locale.dart';
import '../../theme/onetake_theme.dart';
import '../shared/liquid_glass.dart';

enum AiDraftUiStatus { pending, applying, applied, rejected, undone, failed }

/// Program-rendered preview & confirmation card for a [ChangeDraft].
///
/// Renders exact structured fields from [ChangeItem] (never model prose) and
/// binds confirmation to `(draft.id, selectedDraft.contentHash)`.
class AiChangePreview extends StatefulWidget {
  const AiChangePreview({
    super.key,
    required this.draft,
    required this.status,
    required this.onConfirm,
    required this.onReject,
    required this.onUndo,
    this.statusMessage,
    this.allowBackdropBlur = true,
  });

  final ChangeDraft draft;
  final AiDraftUiStatus status;
  final Future<void> Function(
    ChangeDraft selectedDraft, {
    required bool highRiskConfirmed,
  })
  onConfirm;
  final VoidCallback onReject;
  final Future<void> Function() onUndo;
  final String? statusMessage;
  final bool allowBackdropBlur;

  @override
  State<AiChangePreview> createState() => _AiChangePreviewState();
}

class _AiChangePreviewState extends State<AiChangePreview> {
  late Set<String> _selectedIds = {
    for (final item in widget.draft.items) item.id,
  };
  bool _animateSuccess = false;

  @override
  void didUpdateWidget(covariant AiChangePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sameDraft = oldWidget.draft.id == widget.draft.id;
    if (!sameDraft) {
      _selectedIds = {for (final item in widget.draft.items) item.id};
    }
    if (!sameDraft || oldWidget.status != widget.status) {
      _animateSuccess =
          sameDraft &&
          widget.status == AiDraftUiStatus.applied &&
          (oldWidget.status == AiDraftUiStatus.pending ||
              oldWidget.status == AiDraftUiStatus.applying);
    }
  }

  ChangeDraft get _selectedDraft => widget.draft.withSelectedIds(_selectedIds);

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final selected = _selectedDraft;
    final canEditSelection = widget.status == AiDraftUiStatus.pending;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final blurBackdrop = widget.allowBackdropBlur && !highContrast;
    final animateSuccess =
        _animateSuccess && !MediaQuery.disableAnimationsOf(context);
    final radius = BorderRadius.circular(16);
    final topTint = Color.lerp(ot.cardSurface, ot.ink, dark ? 0.15 : 0.025)!;

    final card = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: highContrast ? ot.ground : null,
        gradient: highContrast
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  topTint.withValues(alpha: dark ? 0.31 : 0.45),
                  ot.cardSurface.withValues(alpha: dark ? 0.32 : 0.51),
                ],
              ),
        borderRadius: radius,
        border: Border.all(
          color: widget.draft.hasHighRisk && canEditSelection
              ? ot.error.withValues(alpha: 0.45)
              : highContrast
              ? ot.hairlineStrong
              : ot.hairline.withValues(alpha: 0.80),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                widget.draft.hasHighRisk
                    ? Icons.warning_amber_rounded
                    : Icons.fact_check_outlined,
                size: 18,
                color: widget.draft.hasHighRisk ? ot.error : ot.accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr(
                    'Pending Change Draft (${widget.draft.items.length})',
                    '待确认的变更草案（${widget.draft.items.length} 项）',
                  ),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                    color: ot.ink,
                  ),
                ),
              ),
              _statusChip(ot),
            ],
          ),
          const SizedBox(height: 10),
          for (final item in widget.draft.items)
            _DraftItemTile(
              item: item,
              selected: _selectedIds.contains(item.id),
              enabled: canEditSelection,
              ot: ot,
              onToggle: (checked) {
                setState(() {
                  if (checked) {
                    _selectedIds.add(item.id);
                  } else {
                    _selectedIds.remove(item.id);
                  }
                });
              },
            ),
          if (widget.statusMessage?.isNotEmpty == true) ...[
            const SizedBox(height: 6),
            Text(
              widget.statusMessage!,
              style: TextStyle(
                fontSize: 12,
                color: widget.status == AiDraftUiStatus.failed
                    ? ot.error
                    : ot.mute,
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (widget.status == AiDraftUiStatus.pending)
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const ValueKey('ai-draft-reject-button'),
                  onPressed: widget.onReject,
                  child: Text(tr('Reject All', '全部拒绝')),
                ),
                LiquidGlassButton(
                  key: const ValueKey('ai-draft-confirm-button'),
                  tone: selected.hasHighRisk
                      ? LiquidGlassTone.danger
                      : LiquidGlassTone.clear,
                  onPressed: selected.isEmpty
                      ? null
                      : () => widget.onConfirm(
                          selected,
                          highRiskConfirmed: selected.hasHighRisk,
                        ),
                  icon: Icons.check_rounded,
                  label: selected.hasHighRisk
                      ? tr(
                          'Apply & Move to Trash (${selected.items.length})',
                          '确认执行并移入回收站（${selected.items.length}）',
                        )
                      : tr(
                          'Confirm & Apply (${selected.items.length})',
                          '确认执行（${selected.items.length}）',
                        ),
                ),
              ],
            )
          else if (widget.status == AiDraftUiStatus.applying)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: ot.accent,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  tr('Applying changes…', '正在执行变更…'),
                  style: TextStyle(fontSize: 12.5, color: ot.mute),
                ),
              ],
            )
          else if (widget.status == AiDraftUiStatus.applied)
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('ai-draft-undo-button'),
                  onPressed: widget.onUndo,
                  icon: const Icon(Icons.undo_rounded, size: 16),
                  label: Text(tr('Undo Changes', '撤销本次变更')),
                ),
                _DraftSuccessBadge(color: ot.success, animate: animateSuccess),
              ],
            ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: blurBackdrop
          ? ClipRRect(
              borderRadius: radius,
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: card,
              ),
            )
          : card,
    );
  }

  Widget _statusChip(OnetakeTheme ot) {
    final (label, color, bg) = switch (widget.status) {
      AiDraftUiStatus.pending => (
        tr('Not applied', '未生效'),
        ot.warning,
        ot.warning.withValues(alpha: 0.12),
      ),
      AiDraftUiStatus.applying => (
        tr('Applying', '执行中'),
        ot.accent,
        ot.accentSoft,
      ),
      AiDraftUiStatus.applied => (
        tr('Applied', '已执行'),
        ot.success,
        ot.success.withValues(alpha: 0.14),
      ),
      AiDraftUiStatus.rejected => (
        tr('Rejected', '已拒绝'),
        ot.mute,
        ot.cardSurface,
      ),
      AiDraftUiStatus.undone => (tr('Undone', '已撤销'), ot.mute, ot.cardSurface),
      AiDraftUiStatus.failed => (tr('Failed', '执行失败'), ot.error, ot.errorSoft),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _DraftSuccessBadge extends StatelessWidget {
  const _DraftSuccessBadge({required this.color, required this.animate});

  final Color color;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      key: const ValueKey('ai-draft-success-check'),
      tween: Tween(begin: animate ? 0 : 1, end: 1),
      duration: animate ? const Duration(milliseconds: 760) : Duration.zero,
      curve: Curves.easeInOutCubic,
      child: Text(
        tr('Execution successful', '执行成功'),
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
      builder: (context, value, label) {
        final progress = animate ? value : 1.0;
        final highlight = 1 - (2 * progress - 1).abs();
        return Container(
          key: const ValueKey('ai-draft-success-badge'),
          constraints: const BoxConstraints(minHeight: 38),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14 + 0.18 * highlight),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: color.withValues(alpha: 0.45 + 0.35 * highlight),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 20,
                child: CustomPaint(
                  painter: _DraftSuccessCheckPainter(
                    color: color,
                    progress: progress,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(child: label!),
            ],
          ),
        );
      },
    );
  }
}

class _DraftSuccessCheckPainter extends CustomPainter {
  const _DraftSuccessCheckPainter({
    required this.color,
    required this.progress,
  });

  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final check = Path()
      ..moveTo(size.width * 0.29, size.height * 0.50)
      ..lineTo(size.width * 0.44, size.height * 0.65)
      ..lineTo(size.width * 0.72, size.height * 0.37);
    final metric = check.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _DraftSuccessCheckPainter oldDelegate) =>
      color != oldDelegate.color || progress != oldDelegate.progress;
}

class _DraftItemTile extends StatelessWidget {
  const _DraftItemTile({
    required this.item,
    required this.selected,
    required this.enabled,
    required this.ot,
    required this.onToggle,
  });

  final ChangeItem item;
  final bool selected;
  final bool enabled;
  final OnetakeTheme ot;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final isZh = AppLocale.isZh;
    final (icon, kindLabel) = switch (item.kind) {
      ChangeKind.createTask => (
        Icons.add_task_outlined,
        tr('Create task', '新建任务'),
      ),
      ChangeKind.updateTask => (Icons.edit_outlined, tr('Update task', '修改任务')),
      ChangeKind.setTaskComplete => (
        Icons.task_alt_outlined,
        item.after['completed'] == true
            ? tr('Mark complete', '标记完成')
            : tr('Reopen task', '取消完成'),
      ),
      ChangeKind.createEvent => (
        Icons.event_outlined,
        tr('Create event', '新建日程'),
      ),
      ChangeKind.scheduleSession => (
        Icons.schedule_outlined,
        tr('Schedule work session', '安排工作时段'),
      ),
      ChangeKind.moveToTrash => (
        Icons.delete_outline,
        item.targetType == 'event'
            ? tr('Move event to Trash', '移入回收站（日程）')
            : tr('Move task to Trash', '移入回收站（任务）'),
      ),
      ChangeKind.createHabit => (
        Icons.event_repeat_outlined,
        tr('Create habit', '新建习惯'),
      ),
      ChangeKind.updateHabit => (
        Icons.edit_calendar_outlined,
        tr('Update habit', '修改习惯'),
      ),
      ChangeKind.archiveHabit => (
        item.after['archived'] == true
            ? Icons.archive_outlined
            : Icons.unarchive_outlined,
        item.after['archived'] == true
            ? tr('Archive habit', '归档习惯')
            : tr('Restore habit', '恢复习惯'),
      ),
    };

    final details = _buildDetails(item, isZh: isZh);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final tileSurface = Color.lerp(
      ot.cardSurface,
      ot.deepSurface,
      dark ? 0.50 : 0.34,
    )!;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
      decoration: BoxDecoration(
        color: highContrast
            ? tileSurface
            : tileSurface.withValues(alpha: dark ? 0.36 : 0.40),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: item.highRisk
              ? ot.error.withValues(alpha: 0.4)
              : highContrast
              ? ot.hairlineStrong
              : ot.hairline.withValues(alpha: 0.44),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(
            key: ValueKey('ai-draft-item-${item.id}'),
            value: selected,
            onChanged: enabled ? (v) => onToggle(v ?? false) : null,
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Icon(
                        icon,
                        size: 15,
                        color: item.highRisk ? ot.error : ot.accent,
                      ),
                      Text(
                        kindLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: item.highRisk ? ot.error : ot.accent,
                        ),
                      ),
                      if (item.highRisk)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: ot.errorSoft,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            tr('High risk', '高风险'),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: ot.error,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item.title,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                      color: ot.ink,
                    ),
                  ),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    for (final line in details)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          line,
                          style: ot.monoStyle.copyWith(
                            fontSize: 11.5,
                            color: ot.mute,
                          ),
                        ),
                      ),
                  ],
                  for (final warning in item.warnings)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '⚠ $warning',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: item.highRisk ? ot.error : ot.warning,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static List<String> _buildDetails(ChangeItem item, {required bool isZh}) {
    final lines = <String>[];
    String fmtDate(Object? raw) {
      if (raw is! String || raw.isEmpty) return isZh ? '无' : 'none';
      if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)) {
        final d = ToolResultCodec.parseLocalDate(raw);
        final wd = ToolResultCodec.weekdayName(d.weekday, zh: isZh);
        return '$raw ($wd)';
      }
      return raw;
    }

    switch (item.kind) {
      case ChangeKind.createTask:
        if (item.after['scheduled_date'] != null) {
          lines.add(
            '${tr('Scheduled', '计划日期')}: ${fmtDate(item.after['scheduled_date'])}',
          );
        }
        if (item.after['deadline_date'] != null) {
          lines.add(
            '${tr('Deadline', '截止日期')}: ${fmtDate(item.after['deadline_date'])}',
          );
        }
        final prio = item.after['priority'];
        if (prio is int && prio > 0) {
          lines.add('${tr('Priority', '优先级')}: P$prio');
        }
      case ChangeKind.scheduleSession:
      case ChangeKind.createEvent:
        lines.add('${tr('Start', '开始')}: ${item.after['starts_at']}');
        lines.add('${tr('End', '结束')}: ${item.after['ends_at']}');
        if (item.after['reminder_minutes'] != null) {
          lines.add(
            '${tr('Reminder', '提醒')}: ${item.after['reminder_minutes']} min',
          );
        }
      case ChangeKind.updateTask:
        void diff(String key, String label, {bool isDate = false}) {
          final b = item.before[key];
          final a = item.after[key];
          if (b != a) {
            final bStr = isDate ? fmtDate(b) : '${b ?? (isZh ? '无' : 'none')}';
            final aStr = isDate ? fmtDate(a) : '${a ?? (isZh ? '无' : 'none')}';
            lines.add('$label: $bStr → $aStr');
          }
        }
        diff('title', tr('Title', '标题'));
        diff('scheduled_date', tr('Scheduled', '计划日期'), isDate: true);
        diff('deadline_date', tr('Deadline', '截止日期'), isDate: true);
        diff('priority', tr('Priority', '优先级'));
        diff('notes', tr('Notes', '备注'));
        diff('planned_duration_minutes', tr('Duration (min)', '预计时长(分)'));
      case ChangeKind.setTaskComplete:
        final b = item.before['completed'] == true
            ? tr('Completed', '已完成')
            : tr('Open', '未完成');
        final a = item.after['completed'] == true
            ? tr('Completed', '已完成')
            : tr('Open', '未完成');
        lines.add('${tr('Status', '状态')}: $b → $a');
      case ChangeKind.moveToTrash:
        if (item.before['scheduled_date'] != null) {
          lines.add(
            '${tr('Scheduled', '计划日期')}: ${fmtDate(item.before['scheduled_date'])}',
          );
        }
        if (item.before['starts_at'] != null) {
          lines.add('${tr('Start', '开始')}: ${item.before['starts_at']}');
        }
        if (item.targetId != null) {
          lines.add('ID: ${item.targetId}');
        }
      case ChangeKind.createHabit:
        lines.addAll(_describeHabitSnapshot(item.after, isZh: isZh));
      case ChangeKind.updateHabit:
        lines.addAll(
          _describeHabitDiff(item.before, item.after, isZh: isZh),
        );
      case ChangeKind.archiveHabit:
        final b = item.before['archived'] == true
            ? tr('Archived', '已归档')
            : tr('Active', '进行中');
        final a = item.after['archived'] == true
            ? tr('Archived', '已归档')
            : tr('Active', '进行中');
        lines.add('${tr('Status', '状态')}: $b → $a');
    }
    return lines;
  }

  static String _formatHabitSchedule(
    Map<String, Object?> snap, {
    required bool isZh,
  }) {
    final kindRaw = snap['schedule_kind'] as String? ?? 'daily';
    final kind = RecurrenceKind.values.byName(kindRaw);
    final interval = (snap['interval'] as num?)?.toInt() ?? 1;
    final weekdays = [
      for (final d in (snap['weekdays'] as List? ?? const [])) (d as num).toInt(),
    ]..sort();
    final base = switch (kind) {
      RecurrenceKind.weekdays => weekdays.map(weekdayShortLabel).join(isZh ? '、' : ', '),
      _ => interval == 1
          ? recurrenceKindLabel(kind)
          : (isZh
                ? '每 $interval 个${recurrenceKindLabel(kind)}'
                : 'Every $interval (${recurrenceKindLabel(kind)})'),
    };
    final start = snap['start_date'] as String?;
    final end = snap['end_date'] as String?;
    final range = end != null
        ? (isZh ? '$start 起至 $end' : '$start to $end')
        : (start != null ? (isZh ? '$start 起' : 'from $start') : '');
    return range.isEmpty ? base : '$base · $range';
  }

  static HabitReminderPlan? _parsePlan(Map<String, Object?> snap) {
    final raw = snap['reminder_plan'];
    if (raw is! Map) return null;
    try {
      return HabitReminderPlan.fromJson(Map<String, dynamic>.from(raw));
    } catch (_) {
      return null;
    }
  }

  static String _formatReminderSummary(
    HabitReminderPlan? plan, {
    required bool isZh,
  }) {
    if (plan == null || !plan.enabled || plan.rules.isEmpty) {
      return isZh ? '未开启' : 'Off';
    }
    final activeRules = plan.rules.where((r) => r.enabled).toList();
    if (activeRules.isEmpty) return isZh ? '未开启' : 'Off';
    final parts = <String>[];
    for (final rule in activeRules) {
      final tag = rule.label.isNotEmpty ? '（${rule.label}）' : '';
      final enTag = rule.label.isNotEmpty ? ' (${rule.label})' : '';
      if (rule.mode == HabitReminderMode.interval) {
        parts.add(
          isZh
              ? '每 ${rule.intervalMinutes} 分钟$tag'
              : 'Every ${rule.intervalMinutes} min$enTag',
        );
      } else {
        final clock = HabitTimeWindow.formatClockMinute(rule.localMinute ?? 0);
        parts.add(isZh ? '固定 $clock$tag' : 'At $clock$enTag');
      }
    }
    return parts.join(isZh ? '；' : '; ');
  }

  static String _formatWindowsSummary(
    HabitReminderPlan? plan, {
    required bool isZh,
  }) {
    if (plan == null || plan.windows.isEmpty) return isZh ? '无' : 'None';
    return plan.windows.map((w) => w.rangeLabel).join(', ');
  }

  static List<String> _describeHabitSnapshot(
    Map<String, Object?> snap, {
    required bool isZh,
  }) {
    final lines = <String>[];
    final kind = snap['kind'] as String? ?? 'binary';
    if (kind != 'binary' && snap['target'] != null) {
      final unit = (snap['unit'] as String?) ?? '';
      final prefix = kind == 'minimum'
          ? tr('At least', '至少')
          : tr('At most', '至多');
      lines.add(
        '${tr('Target', '目标')}: $prefix ${snap['target']}${unit.isEmpty ? '' : ' $unit'}',
      );
    }
    lines.add(
      '${tr('Schedule', '重复周期')}: ${_formatHabitSchedule(snap, isZh: isZh)}',
    );
    final plan = _parsePlan(snap);
    if (plan != null && plan.windows.isNotEmpty) {
      lines.add(
        '${tr('Active windows', '生效时段')}: ${_formatWindowsSummary(plan, isZh: isZh)}',
      );
    }
    if (plan != null && (plan.enabled || plan.rules.isNotEmpty)) {
      lines.add(
        '${tr('Reminders', '提醒规则')}: ${_formatReminderSummary(plan, isZh: isZh)}',
      );
    }
    final preview = (snap['preview_times'] as List?)?.cast<String>() ?? const [];
    if (preview.isNotEmpty) {
      final shown = preview.length > 8
          ? '${preview.take(8).join(', ')} … (${preview.length})'
          : preview.join(', ');
      lines.add('${tr('Daily times', '每日提醒点')}: $shown');
    }
    return lines;
  }

  static List<String> _describeHabitDiff(
    Map<String, Object?> before,
    Map<String, Object?> after, {
    required bool isZh,
  }) {
    final lines = <String>[];
    if (before['title'] != after['title']) {
      lines.add('${tr('Title', '标题')}: ${before['title']} → ${after['title']}');
    }
    final bSched = _formatHabitSchedule(before, isZh: isZh);
    final aSched = _formatHabitSchedule(after, isZh: isZh);
    if (bSched != aSched) {
      lines.add('${tr('Schedule', '重复周期')}: $bSched → $aSched');
    }
    final bPlan = _parsePlan(before);
    final aPlan = _parsePlan(after);
    final bWin = _formatWindowsSummary(bPlan, isZh: isZh);
    final aWin = _formatWindowsSummary(aPlan, isZh: isZh);
    if (bWin != aWin) {
      lines.add('${tr('Active windows', '生效时段')}: $bWin → $aWin');
    }
    final bRem = _formatReminderSummary(bPlan, isZh: isZh);
    final aRem = _formatReminderSummary(aPlan, isZh: isZh);
    if (bRem != aRem) {
      lines.add('${tr('Reminders', '提醒规则')}: $bRem → $aRem');
    }
    final aPreview =
        (after['preview_times'] as List?)?.cast<String>() ?? const [];
    if (aPreview.isNotEmpty && bPlan != aPlan) {
      final shown = aPreview.length > 8
          ? '${aPreview.take(8).join(', ')} … (${aPreview.length})'
          : aPreview.join(', ');
      lines.add('${tr('Daily times', '每日提醒点')}: $shown');
    }
    if (before['notes'] != after['notes']) {
      lines.add(
        '${tr('Notes', '备注')}: ${before['notes'] ?? ''} → ${after['notes'] ?? ''}',
      );
    }
    return lines;
  }
}
