import 'package:life_manager/features/shared/anchored_select_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../app/privacy_manager.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../shared/settings_section.dart';

final privacyManagerProvider = ChangeNotifierProvider<PrivacyManager>((ref) {
  throw StateError('PrivacyManager must be provided by the application');
});

class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  final pin = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    pin.dispose();
    super.dispose();
  }

  Future<void> unlock() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final manager = ref.read(privacyManagerProvider);
      final success = await manager.unlock(pin.text);
      if (!mounted) return;
      if (!success) {
        final delay = manager.retryDelay;
        setState(
          () => error = delay == null
              ? tr('Incorrect PIN.', 'PIN 码不正确。')
              : tr(
                  'Too many attempts. Try again in ${delay.inSeconds + 1} seconds.',
                  '尝试次数过多，请在 ${delay.inSeconds + 1} 秒后重试。',
                ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = tr(
            'Unlock failed. Check privacy settings and try again.',
            '解锁失败，请检查隐私设置后重试。',
          ),
        );
      }
    } finally {
      pin.clear();
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, size: 42),
              const SizedBox(height: 16),
              Text(
                tr('TodoNavi is locked', 'TodoNavi 已锁定'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: pin,
                autofocus: true,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 12,
                decoration: InputDecoration(labelText: tr('PIN', 'PIN 码')),
                onSubmitted: (_) => unlock(),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: busy ? null : unlock,
                child: Text(tr('Unlock', '解锁')),
              ),
              const SizedBox(height: 16),
              SettingsHelperText(
                tr(
                  'Forgot your PIN? Close Todorbit, then use Settings > Data profile to locate privacy-settings.json and rename that file. This resets only app lock; your database remains intact. App lock protects the UI, not files accessible through your Windows account.',
                  '忘记 PIN 码？请关闭 Todorbit，前往“设置 > 数据配置与存储位置”找到 privacy-settings.json 并重命名该文件。此操作仅重置应用锁，数据库内容完好无损。应用锁仅保护界面访问，不会加密您 Windows 账户下可直接访问的本地文件。',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class PrivacyDialog extends ConsumerStatefulWidget {
  const PrivacyDialog({super.key});

  @override
  ConsumerState<PrivacyDialog> createState() => _PrivacyDialogState();
}

class _PrivacyDialogState extends ConsumerState<PrivacyDialog> {
  final currentPin = TextEditingController();
  final newPin = TextEditingController();
  final confirmPin = TextEditingController();
  bool busy = false;
  String? message;

  @override
  void dispose() {
    currentPin.dispose();
    newPin.dispose();
    confirmPin.dispose();
    super.dispose();
  }

  Future<void> run(Future<String> Function(PrivacyManager) action) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final result = await action(ref.read(privacyManagerProvider));
      if (mounted) setState(() => message = result);
    } catch (error) {
      if (mounted) {
        setState(() => message = switch (error) {
          StateError(message: 'App lock is already enabled') =>
            tr('App lock is already enabled.', '应用锁已启用。'),
          ArgumentError(message: 'Use a 6 to 12 digit PIN') =>
            tr('Use a 6 to 12 digit PIN.', '请输入 6 至 12 位数字 PIN。'),
          _ => failureMessage(error, 'Could not update privacy settings.', '无法更新隐私设置。'),
        });
      }
    } finally {
      currentPin.clear();
      newPin.clear();
      confirmPin.clear();
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = ref.watch(privacyManagerProvider);
    final settings = manager.settings;
    return AlertDialog(
      title: Text(tr('Privacy and app lock', '隐私与应用锁')),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SettingsHelperText(
                tr(
                  'App lock hides Todorbit content in the app and native widget. It does not encrypt the SQLite database or protect files from someone with access to your Windows account.',
                  '应用锁可在主程序与桌面原生小组件中隐藏 Todorbit 内容，但不会加密 SQLite 数据库，也无法防止拥有当前 Windows 账户访问权限的人读取文件。',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                settings.enabled
                    ? tr('App lock enabled', '应用锁已开启')
                    : tr('App lock disabled', '应用锁未开启'),
              ),
              const SizedBox(height: 12),
              if (settings.enabled) ...[
                TextField(
                  controller: currentPin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: tr('Current PIN', '当前 PIN 码'),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: newPin,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 12,
                decoration: InputDecoration(
                  labelText: settings.enabled
                      ? tr('New PIN', '新 PIN 码')
                      : tr('Set PIN (6–12 digits)', '设置 PIN 码（6–12 位数字）'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: confirmPin,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 12,
                decoration: InputDecoration(
                  labelText: tr('Confirm new PIN', '确认新 PIN 码'),
                ),
              ),
              const SizedBox(height: 8),
              if (!settings.enabled)
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => run((manager) async {
                          if (newPin.text != confirmPin.text) {
                            return tr('PINs do not match.', '两次输入的 PIN 码不一致。');
                          }
                          await manager.setup(newPin.text);
                          return tr('App lock enabled.', '应用锁已开启。');
                        }),
                  child: Text(tr('Enable app lock', '开启应用锁')),
                ),
              if (settings.enabled) ...[
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () => run((manager) async {
                              if (newPin.text != confirmPin.text) {
                                return tr(
                                  'PINs do not match.',
                                  '两次输入的 PIN 码不一致。',
                                );
                              }
                              return await manager.changePin(
                                    currentPin.text,
                                    newPin.text,
                                  )
                                  ? tr('PIN changed.', 'PIN 码已修改。')
                                  : tr('Incorrect PIN.', 'PIN 码不正确。');
                            }),
                      child: Text(tr('Change PIN', '修改 PIN 码')),
                    ),
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => run((manager) async {
                              return await manager.remove(currentPin.text)
                                  ? tr('App lock disabled.', '应用锁已关闭。')
                                  : tr('Incorrect PIN.', 'PIN 码不正确。');
                            }),
                      child: Text(tr('Remove app lock', '移除应用锁')),
                    ),
                  ],
                ),
                SwitchListTile(
                  title: Text(tr('Lock on every launch', '每次启动时锁定')),
                  value: settings.lockOnLaunch,
                  onChanged: busy
                      ? null
                      : (value) => run((manager) async {
                          await manager.updateSettings(
                            settings.copyWith(lockOnLaunch: value),
                          );
                          return tr('Saved.', '已保存。');
                        }),
                ),
                SwitchListTile(
                  title: Text(
                    tr('Lock when the app loses focus', '应用失去焦点时锁定'),
                  ),
                  subtitle: Text(
                    tr(
                      'Locks on return after a Flutter lifecycle interruption.',
                      '应用切换至后台或生命周期中断返回时自动锁定。',
                    ),
                  ),
                  value: settings.lockOnInactive,
                  onChanged: busy
                      ? null
                      : (value) => run((manager) async {
                          await manager.updateSettings(
                            settings.copyWith(lockOnInactive: value),
                          );
                          return tr('Saved.', '已保存。');
                        }),
                ),
                AnchoredSelectField<int>(
                  initialValue: settings.inactivityMinutes,
                  decoration: InputDecoration(
                    labelText: tr('Lock after inactivity', '无操作自动锁定'),
                  ),
                  items: const [1, 5, 15, 30, 60]
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(tr('$value minutes', '$value 分钟')),
                        ),
                      )
                      .toList(),
                  onChanged: busy
                      ? null
                      : (value) {
                          if (value != null) {
                            run((manager) async {
                              await manager.updateSettings(
                                settings.copyWith(inactivityMinutes: value),
                              );
                              return tr('Saved.', '已保存。');
                            });
                          }
                        },
                ),
                SwitchListTile(
                  title: Text(
                    tr('Suppress notifications while locked', '锁定时隐藏通知提醒'),
                  ),
                  subtitle: Text(
                    tr(
                      'When off, locked notifications contain only a generic message.',
                      '关闭此项时，锁定状态下的通知仅显示通用提示内容，不泄露具体任务。',
                    ),
                  ),
                  value: settings.hideNotifications,
                  onChanged: busy
                      ? null
                      : (value) => run((manager) async {
                          await manager.updateSettings(
                            settings.copyWith(hideNotifications: value),
                          );
                          return tr('Saved.', '已保存。');
                        }),
                ),
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () {
                          Navigator.pop(context);
                          manager.lock();
                        },
                  icon: const Icon(Icons.lock_outline),
                  label: Text(tr('Lock now', '立即锁定')),
                ),
              ],
              if (message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(message!),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: Text(tr('Close', '关闭')),
        ),
      ],
    );
  }
}
