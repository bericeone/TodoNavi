import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../data/life_repository.dart';
import '../../domain/notifications.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../widget/native_widget_service.dart';
import '../shared/settings_section.dart';

class NotificationDialog extends ConsumerStatefulWidget {
  const NotificationDialog({super.key, this.service});

  final NativeWidgetService? service;

  @override
  ConsumerState<NotificationDialog> createState() => _NotificationDialogState();
}

class _NotificationDialogState extends ConsumerState<NotificationDialog> {
  late final companion = widget.service ?? NativeWidgetService();
  NotificationSettings settings = const NotificationSettings();
  bool loading = true;
  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final value = await ref
          .read(appControllerProvider)
          .repository
          .notificationSettings();
      if (mounted) {
        setState(() {
          settings = value;
          loading = false;
        });
      }
    } catch (failure) {
      if (mounted) {
        setState(() {
          error = failureMessage(
            failure,
            'Could not load notification settings.',
            '无法加载通知设置。',
          );
          loading = false;
        });
      }
    }
  }

  Future<void> _save() async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      if (settings.enabled) await companion.ensureRemindersRunning();
      await ref
          .read(appControllerProvider)
          .repository
          .saveNotificationSettings(settings);
      if (mounted) Navigator.pop(context);
    } catch (failure) {
      if (mounted) {
        setState(() {
          saving = false;
          error = failureMessage(
            failure,
            'Could not save notification settings.',
            '无法保存通知设置。',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final time = TimeOfDay(
      hour: settings.localMinute ~/ 60,
      minute: settings.localMinute % 60,
    );
    return AlertDialog(
      title: Text(tr('Notifications', '通知提醒')),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SettingsHelperText(
                    tr(
                      'Off by default. The Windows tray companion delivers reminders while it is running, even when the main window is closed.',
                      '默认关闭。Windows 托盘伴侣进程运行时可在后台发送提醒，即使主窗口已关闭也能收到。',
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Due task reminders', '到期任务提醒')),
                    subtitle: Text(
                      tr(
                        'Open tasks due today or overdue.',
                        '提醒今日到期或已逾期的未完成任务。',
                      ),
                    ),
                    value: settings.dueReminders,
                    onChanged: companion.supportsReminders && !saving
                        ? (value) => setState(
                            () => settings = NotificationSettings(
                              dueReminders: value,
                              dailySummary: settings.dailySummary,
                              localMinute: settings.localMinute,
                            ),
                          )
                        : null,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Daily summary', '每日摘要')),
                    subtitle: Text(
                      tr('Counts of planned and due tasks.', '汇总今日计划与到期任务数量。'),
                    ),
                    value: settings.dailySummary,
                    onChanged: companion.supportsReminders && !saving
                        ? (value) => setState(
                            () => settings = NotificationSettings(
                              dueReminders: settings.dueReminders,
                              dailySummary: value,
                              localMinute: settings.localMinute,
                            ),
                          )
                        : null,
                  ),
                  TextButton.icon(
                    onPressed: companion.supportsReminders && !saving
                        ? () async {
                            final picked = await showTimePicker(
                              context: context,
                              initialTime: time,
                            );
                            if (picked != null && mounted) {
                              setState(
                                () => settings = NotificationSettings(
                                  dueReminders: settings.dueReminders,
                                  dailySummary: settings.dailySummary,
                                  localMinute: picked.hour * 60 + picked.minute,
                                ),
                              );
                            }
                          }
                        : null,
                    icon: const Icon(Icons.schedule_outlined),
                    label: Text(
                      tr(
                        'Local delivery time: ${time.format(context)}',
                        '本地推送时间：${time.format(context)}',
                      ),
                    ),
                  ),
                  SettingsHelperText(
                    tr(
                      'Each type is sent at most once per local day, within an hour of the selected time. Windows notification settings may affect visibility.',
                      '每种提醒在每个本地自然日最多发送一次（在所选时间后一小时内推送）。系统通知是否显示可能受 Windows 通知设置影响。',
                    ),
                  ),
                  if (!companion.supportsReminders)
                    Text(
                      tr(
                        'The packaged Windows tray companion is unavailable.',
                        '打包的 Windows 托盘伴侣程序不可用。',
                      ),
                    ),
                  if (Platform.isMacOS && !companion.supportsReminders)
                    SettingsHelperText(
                      tr(
                        'macOS floating windows do not deliver background system notifications yet.',
                        'macOS 悬浮窗暂不提供系统后台通知。',
                      ),
                    ),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: Text(tr('Cancel', '取消')),
        ),
        FilledButton(
          onPressed:
              loading ||
                  saving ||
                  (!companion.supportsReminders && settings.enabled)
              ? null
              : _save,
          child: Text(tr('Save', '保存')),
        ),
      ],
    );
  }
}
