import 'package:flutter/material.dart';

import '../../domain/notifications.dart';
import '../../l10n/app_locale.dart';
import '../shared/anchored_select_field.dart';

class TaskNotificationField extends StatelessWidget {
  const TaskNotificationField({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final TaskNotification value;
  final ValueChanged<TaskNotification> onChanged;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AnchoredSelectField<String>(
        isExpanded: true,
        key: ValueKey('notification-${value.mode}'),
        initialValue: value.mode,
        decoration: InputDecoration(
          labelText: tr('Notifications', '提醒通知'),
        ),
        items: [
          DropdownMenuItem(value: 'off', child: Text(tr('Off', '关闭'))),
          DropdownMenuItem(
            value: 'custom',
            child: Text(tr('Custom date and time', '自定义日期和时间')),
          ),
          DropdownMenuItem(
            value: 'session',
            child: Text(
              tr(
                'At/before next scheduled session',
                '下次计划工作时段开始时/之前',
              ),
            ),
          ),
        ],
        onChanged: (mode) {
          if (mode != null) {
            onChanged(
              TaskNotification(
                mode: mode,
                at: value.at,
                minutesBefore: value.minutesBefore,
              ),
            );
          }
        },
      ),
      if (value.mode == 'custom')
        TextButton.icon(
          icon: const Icon(Icons.schedule),
          label: Text(
            value.at == null
                ? tr('Choose notification date and time', '选择提醒日期和时间')
                : value.at!.toLocal().toString().substring(0, 16),
          ),
          onPressed: () async {
            final initial = value.at?.toLocal() ?? DateTime.now();
            final day = await showDatePicker(
              context: context,
              initialDate: initial,
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
            );
            if (day == null || !context.mounted) return;
            final time = await showTimePicker(
              context: context,
              initialTime: TimeOfDay.fromDateTime(initial),
            );
            if (time != null) {
              onChanged(
                TaskNotification(
                  mode: 'custom',
                  at: DateTime(
                    day.year,
                    day.month,
                    day.day,
                    time.hour,
                    time.minute,
                  ).toUtc(),
                ),
              );
            }
          },
        ),
      if (value.mode == 'session')
        AnchoredSelectField<int>(
          key: ValueKey('notification-offset-${value.minutesBefore}'),
          initialValue: value.minutesBefore,
          decoration: InputDecoration(labelText: tr('Notify', '提醒时机')),
          items: [
            for (final n in {0, 5, 15, 30, 60, 1440, value.minutesBefore})
              DropdownMenuItem(
                value: n,
                child: Text(
                  n == 0
                      ? tr('At session start', '工作时段开始时')
                      : tr('$n minutes before', '提前 $n 分钟'),
                ),
              ),
          ],
          onChanged: (n) {
            if (n != null) {
              onChanged(TaskNotification(mode: 'session', minutesBefore: n));
            }
          },
        ),
      if (value.enabled)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            tr(
              'Off unless explicitly enabled. Relative timing uses the next upcoming work session; a planned day or deadline has no time. Recurring task reminders apply to this occurrence only. Navi delivers in-app reminders while TodoNavi is running; the tray companion covers closed-window delivery.',
              '默认关闭，需手动开启。相对提醒时间基于下一个待开始的工作时段（计划日期和截止日期不含具体时刻）。循环任务的提醒仅对当前单次生效。TodoNavi 运行时由 Navi 直接飞出提醒；主窗口关闭后的后台推送需要配套托盘组件。',
            ),
          ),
        ),
    ],
  );
}
