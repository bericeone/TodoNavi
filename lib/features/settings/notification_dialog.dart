import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_controller.dart';
import '../../app/reminder_coordinator.dart';
import '../../data/life_repository.dart';
import '../../domain/notifications.dart';
import '../../domain/reminders.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../shared/settings_section.dart';
import '../widget/native_widget_service.dart';

class NotificationDialog extends ConsumerStatefulWidget {
  const NotificationDialog({super.key, this.service});

  final NativeWidgetService? service;

  @override
  ConsumerState<NotificationDialog> createState() => _NotificationDialogState();
}

class _NotificationDialogState extends ConsumerState<NotificationDialog> {
  late final companion = widget.service ?? NativeWidgetService();
  NotificationSettings settings = const NotificationSettings();
  ReminderPreferences reminderPrefs = const ReminderPreferences();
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
      final coordinator = ref.read(reminderCoordinatorProvider);
      if (mounted) {
        setState(() {
          settings = value;
          reminderPrefs =
              coordinator?.preferences ?? const ReminderPreferences();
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
      if (settings.enabled && companion.supportsReminders) {
        await companion.ensureRemindersRunning();
      }
      await ref
          .read(appControllerProvider)
          .repository
          .saveNotificationSettings(settings);
      final coordinator = ref.read(reminderCoordinatorProvider);
      if (coordinator != null) {
        await coordinator.updatePreferences(reminderPrefs);
        await coordinator.reloadNotificationSettings();
        unawaited(coordinator.checkNow());
      }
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

  void _previewNaviReminder() {
    final coordinator = ref.read(reminderCoordinatorProvider);
    if (coordinator == null) return;
    Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
    Future<void>.delayed(const Duration(milliseconds: 140), () {
      coordinator.triggerPreviewReminder();
    });
  }

  @override
  Widget build(BuildContext context) {
    final coordinator = ref.watch(reminderCoordinatorProvider);
    final time = TimeOfDay(
      hour: settings.localMinute ~/ 60,
      minute: settings.localMinute % 60,
    );
    return AlertDialog(
      title: Text(tr('Notifications', '通知提醒')),
      scrollable: true,
      content: SizedBox(
        width: 450,
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SettingsHelperText(
                    tr(
                      'Off by default. Delivered in-app by Navi while running, and by the Windows tray companion even when the main window is closed.',
                      '默认关闭。主窗口运行时由 Navi 在应用内提醒；Windows 托盘伴侣进程运行时，即使主窗口关闭也能收到提醒。',
                    ),
                  ),
                  const SizedBox(height: 8),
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
                    onChanged: !saving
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
                    onChanged: !saving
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
                    onPressed: !saving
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
                      'Each type is sent at most once per local day, within an hour of the selected time. Windows notification settings may affect tray visibility.',
                      '每种提醒在每个本地自然日最多发送一次（在所选时间后一小时内推送）。系统托盘通知是否显示可能受 Windows 通知设置影响。',
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Divider(height: 1),
                  ),
                  Text(
                    tr('Navi flyout reminders', 'Navi 飞出提醒'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  SettingsHelperText(
                    tr(
                      'When a task, event, session, or habit reminder hits while TodoNavi is running, Navi flies out on screen with interactive Snooze / Done actions.',
                      '当任务、日程、工作时段或习惯提醒到点时，Navi 会从界面中飞出并展示可交互的完成/稍后提醒卡片。',
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Enable Navi flyout', '开启 Navi 飞出提醒')),
                    subtitle: Text(
                      tr(
                        'Show animated Navi reminders inside TodoNavi.',
                        '在 TodoNavi 中展示 Navi 飞出提醒与快捷操作。',
                      ),
                    ),
                    value: reminderPrefs.naviFlyoutEnabled,
                    onChanged: !saving
                        ? (value) => setState(
                            () => reminderPrefs = reminderPrefs.copyWith(
                              naviFlyoutEnabled: value,
                            ),
                          )
                        : null,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Reminder sound cue', '提醒提示音')),
                    subtitle: Text(
                      tr(
                        'Play Navi fly-in and voice cue when reminders arrive.',
                        '提醒到达时播放 Navi 飞入与提示音效。',
                      ),
                    ),
                    value: reminderPrefs.playSound,
                    onChanged: !saving && reminderPrefs.naviFlyoutEnabled
                        ? (value) => setState(
                            () => reminderPrefs = reminderPrefs.copyWith(
                              playSound: value,
                            ),
                          )
                        : null,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      tr('Wake window when in background', '后台时自动唤醒主窗口'),
                    ),
                    subtitle: Text(
                      tr(
                        'Off: flashes the taskbar icon gently. On: restores and surfaces TodoNavi when a reminder arrives.',
                        '关闭时仅在后台闪烁任务栏图标；开启后提醒到达时将自动还原并前置主窗口。',
                      ),
                    ),
                    value: reminderPrefs.wakeWindowWhenBackground,
                    onChanged: !saving && reminderPrefs.naviFlyoutEnabled
                        ? (value) => setState(
                            () => reminderPrefs = reminderPrefs.copyWith(
                              wakeWindowWhenBackground: value,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          key: ValueKey(
                            'snooze-${reminderPrefs.defaultSnoozeMinutes}',
                          ),
                          initialValue:
                              ReminderPreferences.supportedSnoozeOptions
                                      .contains(
                                        reminderPrefs.defaultSnoozeMinutes,
                                      )
                                  ? reminderPrefs.defaultSnoozeMinutes
                                  : 10,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: tr('Default snooze', '默认稍后提醒'),
                          ),
                          items: [
                            for (final minutes
                                in ReminderPreferences.supportedSnoozeOptions)
                              DropdownMenuItem<int>(
                                value: minutes,
                                child: Text(
                                  minutes == 60
                                      ? tr('1 hour', '1 小时')
                                      : tr('$minutes min', '$minutes 分钟'),
                                ),
                              ),
                          ],
                          onChanged: !saving && reminderPrefs.naviFlyoutEnabled
                              ? (value) {
                                  if (value != null) {
                                    setState(
                                      () => reminderPrefs = reminderPrefs
                                          .copyWith(
                                            defaultSnoozeMinutes: value,
                                          ),
                                    );
                                  }
                                }
                              : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<ReminderFlyoutCorner>(
                          key: ValueKey(
                            'corner-${reminderPrefs.flyoutCorner.name}',
                          ),
                          initialValue: reminderPrefs.flyoutCorner,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: tr('Flyout position', '飞出位置'),
                          ),
                          items: [
                            DropdownMenuItem(
                              value: ReminderFlyoutCorner.topRight,
                              child: Text(tr('Top right', '右上角')),
                            ),
                            DropdownMenuItem(
                              value: ReminderFlyoutCorner.bottomRight,
                              child: Text(tr('Bottom right', '右下角')),
                            ),
                          ],
                          onChanged: !saving && reminderPrefs.naviFlyoutEnabled
                              ? (value) {
                                  if (value != null) {
                                    setState(
                                      () => reminderPrefs = reminderPrefs
                                          .copyWith(flyoutCorner: value),
                                    );
                                  }
                                }
                              : null,
                        ),
                      ),
                    ],
                  ),
                  if (!companion.supportsReminders && !Platform.isMacOS) ...[
                    const SizedBox(height: 6),
                    Text(
                      tr(
                        'The packaged Windows tray companion is unavailable.',
                        '打包的 Windows 托盘伴侣程序不可用。',
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (Platform.isMacOS && !companion.supportsReminders) ...[
                    const SizedBox(height: 6),
                    SettingsHelperText(
                      tr(
                        'macOS floating windows do not deliver background system notifications after quitting yet; in-app Navi reminders still work while TodoNavi is running.',
                        'macOS 悬浮窗暂不提供退出应用后的系统后台通知；应用运行时仍可接收 Navi 应用内飞出提醒。',
                      ),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
      ),
      actions: [
        if (coordinator != null)
          TextButton.icon(
            onPressed: loading || saving ? null : _previewNaviReminder,
            icon: const Icon(Icons.auto_awesome_rounded, size: 17),
            label: Text(tr('Test Navi Reminder', '试飞 Navi 提醒')),
          ),
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: Text(tr('Cancel', '取消')),
        ),
        FilledButton(
          onPressed: loading || saving ? null : _save,
          child: Text(tr('Save', '保存')),
        ),
      ],
    );
  }
}
