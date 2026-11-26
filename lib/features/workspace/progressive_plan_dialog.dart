import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/models.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';

class ProgressivePlanDialog extends ConsumerStatefulWidget {
  const ProgressivePlanDialog({super.key, required this.task});
  final LifeTask task;

  @override
  ConsumerState<ProgressivePlanDialog> createState() =>
      _ProgressivePlanDialogState();
}

class _ProgressivePlanDialogState extends ConsumerState<ProgressivePlanDialog> {
  final steps = TextEditingController();
  bool repeatAtEnd = false;
  List<String> savedSteps = [];
  bool loading = true;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final plan = await ref
        .read(appControllerProvider)
        .progressivePlan(widget.task.id);
    if (!mounted) return;
    steps.text = plan?.steps.join('\n') ?? '';
    savedSteps = plan?.steps ?? [];
    setState(() {
      repeatAtEnd = plan?.repeatAtEnd ?? false;
      loading = false;
    });
  }

  @override
  void dispose() {
    steps.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final lines = steps.text
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Add at least one activity.', '请至少添加一项活动。'))),
      );
      return;
    }
    setState(() => saving = true);
    try {
      await ref
          .read(appControllerProvider)
          .configureProgressivePlan(
            widget.task.id,
            lines,
            repeatAtEnd: repeatAtEnd,
          );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(failureMessage(error, 'Could not save plan.', '无法保存计划。')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final assignment = ref
        .watch(appControllerProvider)
        .progressiveAssignments[widget.task.id];
    final stepTitle = assignment?.title ?? tr('Plan finished', '计划已完成');
    return AlertDialog(
      title: Text(tr('Recurring task plan', '渐进计划')),
      content: SizedBox(
        width: 520,
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(
                        'One activity per line. Order the lines to match successive scheduled occurrences. Changes update future untouched occurrences; past assignments stay as recorded.',
                        '每行填写一项活动，按计划日期的先后顺序排列。修改后将更新未来尚未处理的任务实例，历史分配记录保持不变。',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: steps,
                      minLines: 5,
                      maxLines: 12,
                      decoration: InputDecoration(
                        labelText: tr('Ordered activities', '按顺序排列的活动'),
                        hintText: tr(
                          'Watch lessons 1–10\nRevise lessons 1–10',
                          '观看第 1–10 课\n复习第 1–10 课',
                        ),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        tr('Repeat after final activity', '最后一项活动后从头循环'),
                      ),
                      subtitle: Text(
                        tr(
                          'When off, later occurrences show that the plan has finished. Add more activities to continue.',
                          '关闭时，后续任务将显示计划已完成，可添加更多活动继续进行。',
                        ),
                      ),
                      value: repeatAtEnd,
                      onChanged: (value) => setState(() => repeatAtEnd = value),
                    ),
                    if (assignment != null) ...[
                      const Divider(),
                      Text(
                        tr(
                          'This occurrence: $stepTitle',
                          '本次安排：$stepTitle',
                        ),
                      ),
                      if (assignment.manual)
                        Text(tr('Manually assigned', '已手动指定')),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final choices = savedSteps;
                          final selected = await showDialog<int>(
                            context: context,
                            builder: (context) => SimpleDialog(
                              title: Text(
                                tr('Assign this occurrence', '为本次任务指定步骤'),
                              ),
                              children: [
                                for (var i = 0; i < choices.length; i++)
                                  SimpleDialogOption(
                                    onPressed: () => Navigator.pop(context, i),
                                    child: Text('${i + 1}. ${choices[i]}'),
                                  ),
                              ],
                            ),
                          );
                          if (selected == null || !context.mounted) return;
                          try {
                            await ref
                                .read(appControllerProvider)
                                .reassignProgressiveStep(
                                  widget.task.id,
                                  selected,
                                );
                          } catch (error) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(
                                context,
                              ).showSnackBar(SnackBar(content: Text(failureMessage(error, 'Could not update the plan step.', '无法更新计划步骤。'))));
                            }
                          }
                        },
                        icon: const Icon(Icons.edit_calendar_outlined),
                        label: Text(
                          tr(
                            'Assign a step to this occurrence',
                            '为本次任务指定步骤',
                          ),
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          tr('Carry this activity forward', '顺延当前活动到下一次'),
                        ),
                        subtitle: Text(
                          tr(
                            'The next scheduled occurrence repeats this step. Use for unfinished or skipped work.',
                            '下一次计划任务将重复此步骤，适用于未完成或跳过的内容。',
                          ),
                        ),
                        value: assignment.carryForward,
                        onChanged: (value) async {
                          try {
                            await ref
                                .read(appControllerProvider)
                                .setProgressiveCarry(widget.task.id, value);
                          } catch (error) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(
                                context,
                              ).showSnackBar(SnackBar(content: Text(failureMessage(error, 'Could not update the plan step.', '无法更新计划步骤。'))));
                            }
                          }
                        },
                      ),
                    ],
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Close', '关闭')),
        ),
        FilledButton(
          onPressed: loading || saving ? null : _save,
          child: Text(tr('Save plan', '保存计划')),
        ),
      ],
    );
  }
}
