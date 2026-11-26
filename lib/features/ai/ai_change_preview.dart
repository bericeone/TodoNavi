import 'package:flutter/material.dart';

import '../../ai/changes/change_draft.dart';
import '../../ai/tools/tool_result_codec.dart';
import '../../l10n/app_locale.dart';
import '../../theme/onetake_theme.dart';
import '../shared/onetake_controls.dart';
import '../shared/onetake_motion.dart';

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

  @override
  State<AiChangePreview> createState() => _AiChangePreviewState();
}

class _AiChangePreviewState extends State<AiChangePreview> {
  late Set<String> _selectedIds = {
    for (final item in widget.draft.items) item.id,
  };

  @override
  void didUpdateWidget(covariant AiChangePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draft.id != widget.draft.id) {
      _selectedIds = {for (final item in widget.draft.items) item.id};
    }
  }

  ChangeDraft get _selectedDraft => widget.draft.withSelectedIds(_selectedIds);

  Future<void> _handleConfirm() async {
    final selected = _selectedDraft;
    if (selected.isEmpty) return;
    var highRiskConfirmed = !selected.hasHighRisk;
    if (selected.hasHighRisk) {
      final highRiskItems = selected.items.where((i) => i.highRisk).toList();
      final approved = await showOnetakeDialog<bool>(
        context: context,
        builder: (dialogContext) {
          final ot = OnetakeTheme.of(dialogContext);
          return AlertDialog(
            title: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: ot.error, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('Confirm Move to Trash?', '确认移入回收站？'),
                    style: TextStyle(color: ot.error),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(
                      'The following high-risk items will be moved to Trash (recoverable for 30 days):',
                      '以下高风险项将被移入回收站（30 天内可从回收站恢复）：',
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final item in highRiskItems)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline, size: 16, color: ot.error),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              item.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(tr('Cancel', '取消')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: ot.error),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(tr('Confirm Move to Trash', '确认移入回收站')),
              ),
            ],
          );
        },
      );
      if (approved != true || !mounted) return;
      highRiskConfirmed = true;
    }
    await widget.onConfirm(selected, highRiskConfirmed: highRiskConfirmed);
  }

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    final selected = _selectedDraft;
    final canEditSelection = widget.status == AiDraftUiStatus.pending;

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: ot.ground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: widget.draft.hasHighRisk && canEditSelection
              ? ot.error.withValues(alpha: 0.45)
              : ot.hairline,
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
          if (widget.statusMessage != null &&
              widget.statusMessage!.isNotEmpty) ...[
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
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const ValueKey('ai-draft-reject-button'),
                  onPressed: widget.onReject,
                  child: Text(tr('Reject All', '全部拒绝')),
                ),
                OnetakePressScale(
                  child: FilledButton.icon(
                    key: const ValueKey('ai-draft-confirm-button'),
                    style: selected.hasHighRisk
                        ? FilledButton.styleFrom(backgroundColor: ot.error)
                        : null,
                    onPressed: selected.isEmpty ? null : _handleConfirm,
                    icon: const Icon(Icons.check_rounded, size: 17),
                    label: Text(
                      tr(
                        'Confirm & Apply (${selected.items.length})',
                        '确认执行（${selected.items.length}）',
                      ),
                    ),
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
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('ai-draft-undo-button'),
                  onPressed: widget.onUndo,
                  icon: const Icon(Icons.undo_rounded, size: 16),
                  label: Text(tr('Undo Changes', '撤销本次变更')),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _statusChip(OnetakeTheme ot) {
    final (label, color, bg) = switch (widget.status) {
      AiDraftUiStatus.pending => (
        tr('Not applied', '未生效'),
        ot.accent,
        ot.accentSoft,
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
      ChangeKind.moveToTrash => (
        Icons.delete_outline,
        item.targetType == 'event'
            ? tr('Move event to Trash', '移入回收站（日程）')
            : tr('Move task to Trash', '移入回收站（任务）'),
      ),
    };

    final details = _buildDetails(item, isZh: isZh);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
      decoration: BoxDecoration(
        color: ot.cardSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: item.highRisk ? ot.error.withValues(alpha: 0.4) : ot.hairline,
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
    }
    return lines;
  }
}
