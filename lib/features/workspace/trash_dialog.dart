import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../domain/trash.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';

class ArchiveTrashDialog extends ConsumerStatefulWidget {
  const ArchiveTrashDialog({super.key});

  @override
  ConsumerState<ArchiveTrashDialog> createState() => _ArchiveTrashDialogState();
}

String _trashKindZh(TrashKind kind) => switch (kind.name) {
  'task' => '任务',
  'project' => '项目',
  'category' => '分类',
  'series' => '循环系列',
  'event' => '日程',
  'session' => '工作时段',
  'habit' => '习惯',
  'goal' => '目标',
  _ => kind.name,
};

class _ArchiveTrashDialogState extends ConsumerState<ArchiveTrashDialog> {
  bool busy = false;
  String? error;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (failure) {
      if (mounted) setState(() => error = failureMessage(failure, 'Could not update archived or deleted items.', '无法更新已归档或已删除的内容。'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> _confirmPurge(TrashItem item) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr('Permanently delete?', '永久删除？')),
            content: Text(
              tr(
                'Permanently delete ${item.name}? This cannot be undone. Linked records can block deletion. The 30 day retention period does not trigger automatic removal.',
                '确定永久删除“${item.name}”吗？此操作无法撤销。若存在关联记录可能会阻止删除。30 天保留期结束后也不会自动清除。',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Cancel', '取消')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('Permanently delete', '永久删除')),
              ),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    return Dialog(
      child: SizedBox(
        width: 690,
        height: 590,
        child: DefaultTabController(
          length: 2,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 12, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('Archive and Trash', '归档与回收站'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Close', '关闭'),
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              TabBar(
                tabs: [
                  Tab(text: tr('Archive', '归档')),
                  Tab(text: tr('Trash', '回收站')),
                ],
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              Expanded(
                child: TabBarView(
                  children: [
                    controller.archivedTasks.isEmpty &&
                            controller.archivedSeries.isEmpty
                        ? Center(child: Text(tr('Archive is empty', '归档为空')))
                        : ListView(
                            children: [
                              for (final series in controller.archivedSeries)
                                ListTile(
                                  leading: const Icon(Icons.repeat_outlined),
                                  title: Text(series.title),
                                  subtitle: Text(
                                    tr(
                                      'Entire series - ${series.occurrences} occurrences',
                                      '整个系列 - 共 ${series.occurrences} 次任务',
                                    ),
                                  ),
                                  trailing: OutlinedButton(
                                    onPressed: busy
                                        ? null
                                        : () => _run(
                                            () => controller
                                                .restoreArchivedSeries(series),
                                          ),
                                    child: Text(tr('Restore', '恢复')),
                                  ),
                                ),
                              for (final task in controller.archivedTasks)
                                ListTile(
                                  leading: const Icon(Icons.archive_outlined),
                                  title: Text(task.title),
                                  subtitle: Text(
                                    task.recurrenceSeriesId == null
                                        ? tr(
                                            task.status.name,
                                            taskStatusLabel(task.status),
                                          )
                                        : tr(
                                            'Occurrence - ${task.status.name}',
                                            '单次任务 - ${taskStatusLabel(task.status)}',
                                          ),
                                  ),
                                  trailing: OutlinedButton(
                                    onPressed: busy
                                        ? null
                                        : () => _run(
                                            () => controller
                                                .restoreArchivedTask(task),
                                          ),
                                    child: Text(tr('Restore', '恢复')),
                                  ),
                                ),
                            ],
                          ),
                    controller.trashItems.isEmpty
                        ? Center(child: Text(tr('Trash is empty', '回收站为空')))
                        : ListView.builder(
                            itemCount: controller.trashItems.length,
                            itemBuilder: (context, index) {
                              final item = controller.trashItems[index];
                              final hasChildren =
                                  item.kind == TrashKind.project ||
                                  item.kind == TrashKind.category ||
                                  item.kind == TrashKind.series;
                              final kindZh = _trashKindZh(item.kind);
                              final deletedAt = item.deletedAt
                                  .toLocal()
                                  .toString()
                                  .split('.')
                                  .first;
                              final retainDate = item.retentionEndsAt
                                  .toLocal()
                                  .toString()
                                  .split(' ')
                                  .first;
                              final childrenEn = hasChildren
                                  ? ' - ${item.affectedTasks} task${item.affectedTasks == 1 ? '' : 's'} in this ${item.kind.name}'
                                  : '';
                              final childrenZh = hasChildren
                                  ? ' - 此$kindZh包含 ${item.affectedTasks} 项任务'
                                  : '';
                              return ListTile(
                                leading: const Icon(Icons.delete_outline),
                                title: Text(item.name),
                                subtitle: Text(
                                  tr(
                                    '${item.kind.name} - Deleted $deletedAt$childrenEn - Retain until at least $retainDate',
                                    '$kindZh - 删除于 $deletedAt$childrenZh - 至少保留至 $retainDate',
                                  ),
                                ),
                                isThreeLine: true,
                                trailing: Wrap(
                                  spacing: 4,
                                  children: [
                                    TextButton(
                                      onPressed: busy
                                          ? null
                                          : () => _run(
                                              () => controller.restoreTrashItem(
                                                item,
                                              ),
                                            ),
                                      child: Text(tr('Restore', '恢复')),
                                    ),
                                    IconButton(
                                      tooltip: tr('Permanently delete', '永久删除'),
                                      onPressed: busy
                                          ? null
                                          : () async {
                                              if (await _confirmPurge(item)) {
                                                await _run(
                                                  () => controller
                                                      .permanentlyDelete(item),
                                                );
                                              }
                                            },
                                      icon: const Icon(
                                        Icons.delete_forever_outlined,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
