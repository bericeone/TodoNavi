import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../shared/sidebar_items.dart';
import '../../domain/settings_history.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../shared/settings_history_scope.dart';

class SidebarOrderDialog extends ConsumerStatefulWidget {
  const SidebarOrderDialog({super.key});

  @override
  ConsumerState<SidebarOrderDialog> createState() => _SidebarOrderDialogState();
}

class _SidebarOrderDialogState extends ConsumerState<SidebarOrderDialog> {
  late List<WorkspaceView> order;
  final history = SettingsHistory<List<WorkspaceView>>(
    equal: (a, b) =>
        a.length == b.length &&
        List.generate(a.length, (i) => a[i] == b[i]).every((v) => v),
  );
  bool busy = false;
  void travel(bool redo) {
    if (busy) return;
    _save(redo ? history.redo(order) : history.undo(order), record: false);
  }

  @override
  void initState() {
    super.initState();
    order = List.of(ref.read(appControllerProvider).sidebarOrder);
  }

  Future<void> _save(List<WorkspaceView> next, {bool record = true}) async {
    if (busy) return;
    busy = true;
    final previous = List<WorkspaceView>.of(order);
    try {
      await ref.read(appControllerProvider).setSidebarOrder(next);
      if (record) history.record(previous, List.unmodifiable(next));
      if (mounted) setState(() => order = next);
    } catch (error) {
      history.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failureMessage(
                error,
                'Could not save sidebar order.',
                '无法保存侧边栏顺序。',
              ),
            ),
          ),
        );
      }
    } finally {
      busy = false;
    }
  }

  void _move(int from, int to) {
    final next = List<WorkspaceView>.of(order);
    final item = next.removeAt(from);
    next.insert(to, item);
    _save(next);
  }

  @override
  Widget build(BuildContext context) => SettingsHistoryScope(
    undo: () => travel(false),
    redo: () => travel(true),
    child: Dialog(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 460,
          maxHeight: MediaQuery.sizeOf(context).height - 48,
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('Sidebar order', '侧边栏顺序'),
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
              Text(
                tr(
                  'Drag a row, or use the arrow buttons to move it.',
                  '拖拽行或使用上下箭头按钮调整顺序。',
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ReorderableListView.builder(
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  itemCount: order.length,
                  onReorderItem: _move,
                  itemBuilder: (context, index) {
                    final view = order[index];
                    return ListTile(
                      key: ValueKey(view),
                      dense: true,
                      leading: Icon(sidebarIcon(view)),
                      title: Text(sidebarName(view)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: tr(
                              'Move ${sidebarName(view)} up',
                              '上移“${sidebarName(view)}”',
                            ),
                            onPressed: index == 0
                                ? null
                                : () => _move(index, index - 1),
                            icon: const Icon(Icons.keyboard_arrow_up),
                          ),
                          IconButton(
                            tooltip: tr(
                              'Move ${sidebarName(view)} down',
                              '下移“${sidebarName(view)}”',
                            ),
                            onPressed: index == order.length - 1
                                ? null
                                : () => _move(index, index + 1),
                            icon: const Icon(Icons.keyboard_arrow_down),
                          ),
                          ReorderableDragStartListener(
                            index: index,
                            child: Icon(
                              Icons.drag_handle,
                              semanticLabel: tr('Drag to reorder', '拖拽调整顺序'),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () =>
                      _save(List.of(AppController.defaultSidebarOrder)),
                  child: Text(tr('Reset to default', '恢复默认顺序')),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
