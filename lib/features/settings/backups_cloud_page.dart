import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../app/app_controller.dart';
import '../../data/app_database.dart';
import '../../data/cloud/cloud_backup_service.dart';
import '../../data/cloud/cloud_storage_provider.dart';
import '../../data/cloud/google_drive_auth.dart';
import '../../data/cloud/google_drive_provider.dart';
import '../../l10n/app_locale.dart';
import '../shared/date_labels.dart';
import 'backup_dialog.dart';
import 'settings_transfer.dart';
import 'settings_transfer_dialog.dart';
import 'windows_settings_file_dialog.dart';
import '../shared/settings_section.dart';

class BackupsCloudPage extends ConsumerStatefulWidget {
  const BackupsCloudPage({super.key, this.auth, this.service});
  final GoogleDriveAuth? auth;
  final CloudBackupService? service;
  @override
  ConsumerState<BackupsCloudPage> createState() => _BackupsCloudPageState();
}

class _BackupsCloudPageState extends ConsumerState<BackupsCloudPage> {
  http.Client? client;
  GoogleDriveAuth? auth;
  CloudBackupService? service;
  List<CloudObject> objects = [];
  bool busy = false, signingIn = false;
  bool historyLoaded = false;
  String? error, message;
  String stage = '';
  double? progress;
  final cloudProgress = ValueNotifier<({String stage, double? fraction})>((
    stage: tr('Preparing encrypted settings backup', '正在准备加密设置备份'),
    fraction: null,
  ));

  @override
  void initState() {
    super.initState();
    final local = ref.read(appControllerProvider).backupService;
    if (local == null) return;
    client = widget.auth == null ? http.Client() : null;
    auth =
        widget.auth ??
        GoogleDriveAuth(
          client: client!,
          store: SecureCloudTokenStore(local.databaseFile.absolute.path),
          configurationStore: kDebugMode
              ? SecureCloudTokenStore(
                  local.databaseFile.absolute.path,
                  purpose: 'oauth-client',
                )
              : null,
          flow: LoopbackGoogleAuthorization(),
          clientId: GoogleDriveAuth.configuredClientId,
          clientSecret: GoogleDriveAuth.configuredClientSecret,
          enabled: GoogleDriveAuth.publicConnectionEnabled,
        );
    service =
        widget.service ??
        CloudBackupService(
          local: local,
          provider: GoogleDriveProvider(auth!, client!),
          appVersion: 'Unknown',
        );
    unawaited(
      _run(() async {
        if (widget.service == null && (Platform.isWindows || Platform.isMacOS)) {
          final version = await const MethodChannel('life_manager/window_theme')
              .invokeMethod<String>('getVersion');
          service = CloudBackupService(
            local: local,
            provider: service!.provider,
            appVersion: version ?? 'Unknown',
          );
        }
        await auth!.load();
        if (auth!.account != null) await _list();
      }),
    );
  }

  @override
  void dispose() {
    auth?.flow.cancel();
    client?.close();
    cloudProgress.dispose();
    super.dispose();
  }

  void _progress(String value, int done, int total) {
    if (!mounted) return;
    final label = tr(value, switch (value) {
      'Creating verified SQLite snapshot' => '正在创建并校验 SQLite 快照',
      'Encrypting with your recovery passphrase' => '正在使用恢复口令加密',
      'Decrypting and validating backup' => '正在解密并校验备份',
      'Uploading encrypted backup' => '正在上传加密备份',
      'Verifying stored backup' => '正在校验已存储的备份',
      'Verifying remote content' => '正在校验远程内容',
      'Downloading encrypted backup' => '正在下载加密备份',
      _ => '正在处理…',
    });
    final fraction = total > 0 ? done / total : null;
    cloudProgress.value = (stage: label, fraction: fraction);
    setState(() {
      stage = label;
      progress = fraction;
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      message = null;
      stage = tr('Working', '正在处理…');
      progress = null;
    });
    try {
      await action();
    } catch (failure) {
      if (mounted) {
        setState(
          () => error = switch (failure) {
            CloudFailure() => tr(
              failure.message,
              failure.chineseMessage ?? '云备份操作未能完成，请重试。',
            ),
            SocketException() || http.ClientException() => tr(
              'Network unavailable. Local backups remain available. Try again when connected.',
              '网络不可用。本地备份仍可使用，请在连接网络后重试。',
            ),
            TimeoutException() => tr(
              'The request timed out. Try again; previous backups are unchanged.',
              '请求超时，请重试；之前的备份不受影响。',
            ),
            _ => tr(
              'The operation could not finish. Check the connection, local storage, and Google configuration, then try again.',
              '操作未能完成。请检查网络连接、本地存储空间及 Google 配置后重试。',
            ),
          },
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          signingIn = false;
        });
      }
    }
  }

  Future<void> _list() async {
    final loaded = await service!.provider.list();
    if (mounted) {
      setState(() {
        objects = loaded;
        historyLoaded = true;
      });
    }
  }

  Future<void> _connect() => _run(() async {
    setState(() {
      signingIn = true;
      stage = tr(
        'Waiting for Google sign-in in your browser',
        '正在等待浏览器中完成 Google 登录…',
      );
    });
    await auth!.connect();
    if (mounted) {
      setState(() {
        objects = [];
        historyLoaded = false;
        message = tr(
          'Google Drive connected. Browse cloud backups to load history.',
          '已连接 Google Drive。浏览云端备份即可加载历史记录。',
        );
      });
    }
  });

  Future<bool> _confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(text)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel', '取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  Future<String?> _passphrase({required bool create}) async {
    final input = TextEditingController();
    final repeat = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(
            create
                ? tr('Protect this cloud backup', '加密保护此云端备份')
                : tr('Unlock this cloud backup', '解锁此云端备份'),
          ),
          content: SizedBox(
            width: 430,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(
                      'Use your own recovery passphrase. TodoNavi does not save it or upload it. Losing it makes this backup unrecoverable.',
                      '请使用您自己的恢复口令。TodoNavi 不会保存或上传该口令；一旦遗失，此备份将无法恢复。',
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: input,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    maxLength: 1024,
                    decoration: InputDecoration(
                      labelText: tr(
                        'Recovery passphrase (at least 12 characters)',
                        '恢复口令（至少 12 个字符）',
                      ),
                    ),
                    onChanged: (_) => update(() {}),
                  ),
                  if (create) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: repeat,
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      maxLength: 1024,
                      decoration: InputDecoration(
                        labelText: tr('Confirm recovery passphrase', '确认恢复口令'),
                      ),
                      onChanged: (_) => update(() {}),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel', '取消')),
            ),
            FilledButton(
              onPressed:
                  input.text.length >= 12 &&
                      (!create || input.text == repeat.text)
                  ? () => Navigator.pop(context, input.text)
                  : null,
              child: Text(
                create
                    ? tr('Encrypt and upload', '加密并上传')
                    : tr('Download and unlock', '下载并解锁'),
              ),
            ),
          ],
        ),
      ),
    );
    // Controllers belong to the route until its closing transition finishes.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    input.dispose();
    repeat.dispose();
    return result;
  }

  Future<void> _upload(CloudBackupKind kind, String settings) async {
    final passphrase = await _passphrase(create: true);
    if (passphrase == null || !mounted) return;
    await _run(() async {
      await service!.backUp(
        kind: kind,
        settings: settings,
        passphrase: passphrase,
        progress: _progress,
      );
      if (mounted) {
        setState(
          () => message = tr(
            'Encrypted backup uploaded and remote content verified.',
            '加密备份已上传并通过远端内容校验。',
          ),
        );
      }
      await _list();
    });
  }

  Future<void> _settingsUpload() async {
    await showDialog<void>(
      context: context,
      builder: (_) => SettingsTransferDialog(
        cloudProgress: cloudProgress,
        uploadSettings: (settings) async {
          // Keep the category dialog open on upload failures/cancellation.
          final passphrase = await _passphrase(create: true);
          if (passphrase == null || !mounted) {
            throw const CloudFailure('Backup canceled.', '备份已取消。');
          }
          Object? failure;
          await _run(() async {
            try {
              await service!.backUp(
                kind: CloudBackupKind.settings,
                settings: settings,
                passphrase: passphrase,
                progress: _progress,
              );
              if (mounted) {
                setState(
                  () => message = tr(
                    'Settings backup uploaded and remote content verified.',
                    '设置备份已上传并通过远端内容校验。',
                  ),
                );
              }
              await _list();
            } catch (error) {
              failure = error;
              rethrow;
            }
          });
          if (failure != null) {
            throw const CloudFailure(
              'Settings backup failed. Close this dialog to review the error.',
              '设置备份失败。请关闭此对话框以查看错误详情。',
            );
          }
        },
      ),
    );
  }

  Future<void> _restore(CloudObject object) async {
    final passphrase = await _passphrase(create: false);
    if (passphrase == null || !mounted) return;
    await _run(() async {
      final preview = await service!.preview(object, passphrase, _progress);
      final settings = SettingsTransfer.decode(
        preview.manifest['settings'] as String,
      );
      if (!mounted) return;
      if (object.kind == CloudBackupKind.settings) {
        await showDialog<void>(
          context: context,
          builder: (_) => SettingsTransferDialog(initialTransfer: settings),
        );
      } else {
        final approved = await _confirm(
          tr('Replace this local profile?', '替换当前本地数据配置？'),
          tr(
            'Backup: ${_date(object.createdAt)} • TodoNavi ${preview.manifest['appVersion']}\n'
                'Source profile: ${preview.manifest['profileId']}\n'
                'Target profile: ${service!.local.databaseFile.parent.path}\n\n'
                '${backupSummaryLabel(preview.summary)}\n\n'
                'This replaces all database records and the included personalization after you close and reopen TodoNavi. It does not merge tasks. '
                'A verified local Before Restore database backup is created first. '
                'Current personalization is saved separately as JSON. Credentials and privacy controls stay on this device. '
                'Linked external files are not bundled and may need relinking. '
                'Settings to replace: ${settings.categories.keys.map((item) => item.label).join(', ')}.',
            '备份时间：${_date(object.createdAt)} • TodoNavi ${preview.manifest['appVersion']}\n'
                '来源配置：${preview.manifest['profileId']}\n'
                '目标配置：${service!.local.databaseFile.parent.path}\n\n'
                '${backupSummaryLabel(preview.summary)}\n\n'
                '关闭并重新打开 TodoNavi 后，此操作将替换所有数据库记录及所含个性化设置，不会合并任务。'
                '系统会先自动创建一份经过校验的“恢复前”本地数据库备份，并将当前个性化设置另存为 JSON 文件。'
                '登录凭据与隐私控制仍保留在本机。外部关联文件未打包在内，恢复后可能需要重新关联。'
                '将替换的设置项：${settings.categories.keys.map((item) => item.label).join('、')}。',
          ),
          tr('Confirm replacement', '确认替换'),
        );
        if (!approved || !mounted) return;
        final recovery = SettingsTransfer.fromController(
          ref.read(appControllerProvider),
        );
        final recoveryFile = File(
          '${preview.snapshot!.file.path}.before-settings.json',
        );
        await recovery.exportTo(recoveryFile, recovery.categories.keys.toSet());
        await service!.scheduleRestore(preview);
        if (mounted) {
          setState(
            () => message = tr(
              'Restore scheduled, not yet applied. Close TodoNavi and its widget, then reopen. Review Local Backups for the actual restore result or to cancel.',
              '恢复已排期，尚未生效。请关闭 TodoNavi 及其桌面小组件后重新打开。可在“本地备份”中查看恢复结果或取消恢复。',
            ),
          );
        }
      }
    });
  }

  Future<void> _browse(CloudBackupKind kind) => _run(() async {
    await _list();
    if (!mounted) return;
    final selected = await showDialog<CloudObject>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          kind == CloudBackupKind.full
              ? tr('Restore from Google Drive', '从 Google Drive 恢复')
              : tr('Restore settings from Google Drive', '从 Google Drive 恢复设置'),
        ),
        content: SizedBox(
          width: 480,
          height: 300,
          child: ListView(
            children: [
              if (!objects.any((item) => item.kind == kind))
                Text(
                  tr('No backups of this kind in this account.', '当前账号下没有此类型的备份。'),
                ),
              for (final item in objects.where((item) => item.kind == kind))
                ListTile(
                  title: Text(_date(item.createdAt)),
                  subtitle: Text(_details(item)),
                  enabled: _compatible(item),
                  onTap: () => Navigator.pop(context, item),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel', '取消')),
          ),
        ],
      ),
    );
    if (selected != null && mounted) {
      // End this operation before starting the download/preview operation.
      setState(() => busy = false);
      await _restore(selected);
    }
  });

  bool _compatible(CloudObject item) =>
      item.kind != null &&
      item.properties['formatVersion'] == '1' &&
      item.properties['encryption'] == 'aes256gcm-v1' &&
      (item.kind == CloudBackupKind.settings ||
          ((int.tryParse(item.properties['schema'] ?? '') ?? -1) >= 1 &&
              (int.tryParse(item.properties['schema'] ?? '') ?? 9999) <=
                  AppDatabase.currentSchemaVersion));

  String _date(DateTime value) => localDateTimeLabel(context, value);
  String _kindLabel(CloudBackupKind? kind) => switch (kind) {
    CloudBackupKind.full => tr('full', '完整备份'),
    CloudBackupKind.settings => tr('settings', '设置备份'),
    null => tr('Unknown', '未知'),
  };
  String _details(CloudObject item) =>
      '${_kindLabel(item.kind)} • TodoNavi ${item.properties['appVersion']} • '
      '${(item.bytes / 1024).toStringAsFixed(1)} KiB • '
      '${item.properties['verified'] == 'true' ? tr('Verified upload', '已校验上传') : tr('Unverified upload', '未校验上传')} • '
      '${_compatible(item) ? tr('Compatible', '兼容') : tr('Unsupported format/schema', '不支持的格式或数据库版本')}';

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 10),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(appControllerProvider);
    final connected = auth?.account != null;
    final configured = auth?.canConnect == true;
    final ready = connected && !busy;
    final full =
        objects
            .where(
              (item) =>
                  item.kind == CloudBackupKind.full &&
                  item.properties['verified'] == 'true',
            )
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(tr('Local Backups', '本地备份')),
        if (controller.backupService case final local?)
          SettingsSection(
            title: tr('Local backup actions & history', '本地备份操作与历史记录'),
            description: tr(
              'Create, import, export, restore, and recovery',
              '创建、导入、导出、恢复与容灾备份',
            ),
            contentPadding: EdgeInsets.zero,
            children: [
              BackupDialog(
                key: ValueKey(message),
                service: local,
                automaticError: controller.backupError,
                embedded: true,
              ),
            ],
          )
        else
          Text(
            tr(
              'Local backup service is unavailable in this session.',
              '当前会话中无法使用本地备份服务。',
            ),
          ),
        SettingsSection(
          title: tr('Local backup retention', '本地备份保留策略'),
          children: [
            SettingsHelperText(
              tr(
                'Automatic backups run locally once a day on launch; the latest 14 automatic snapshots are retained. Manual and recovery backups are retained.',
                '每次启动时每天最多自动执行一次本地备份，保留最近 14 份自动快照；手动备份与恢复前备份会一直保留。',
              ),
            ),
          ],
        ),
        _heading('Google Drive'),
        Text(
          connected
              ? 'Google Drive • ${auth!.account!.label}'
              : tr('Google Drive is disconnected.', '尚未连接 Google Drive。'),
        ),
        if (auth?.needsReconnect == true)
          Text(tr('Session needs reconnecting.', '登录会话已过期，需要重新连接。')),
        if (!configured)
          Text(
            tr(
              'Google Drive connection is unavailable in this build while public access is being prepared. Local backups and settings JSON transfer remain available. No Google Cloud setup is needed by users.',
              '当前版本暂未开放 Google Drive 连接（公共访问准备中）。本地备份与设置 JSON 导入导出仍可正常使用，用户无需自行配置 Google Cloud。',
            ),
          ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: busy || !configured ? null : _connect,
              child: Text(
                connected
                    ? tr('Reconnect Google Drive', '重新连接 Google Drive')
                    : tr('Connect Google Drive', '连接 Google Drive'),
              ),
            ),
            if (signingIn)
              TextButton(
                onPressed: () => auth!.flow.cancel(),
                child: Text(tr('Cancel sign-in', '取消登录')),
              ),
            if (connected || auth?.needsReconnect == true)
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () async {
                        if (await _confirm(
                              tr('Disconnect Google Drive?', '断开 Google Drive 连接？'),
                              tr(
                                'Remove this profile’s saved Google credentials from this device. Cloud backups remain in Google Drive. To revoke the app grant too, use your Google Account connections page.',
                                '将从本机移除当前配置保存的 Google 登录凭据，云端已有备份仍会保留在 Google Drive 中。如需同时撤销应用授权，请前往您的 Google 账号第三方连接页面操作。',
                              ),
                              tr('Disconnect', '断开连接'),
                            ) &&
                            mounted) {
                          await _run(() async {
                            await auth!.disconnect();
                            if (mounted) setState(() => objects = []);
                          });
                        }
                      },
                child: Text(tr('Disconnect', '断开连接')),
              ),
            if (!connected && auth?.configurationStore != null)
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => _run(() async {
                        final file = await const WindowsSettingsFileDialog()
                            .chooseImport();
                        if (file == null) return;
                        if (await file.length() > 16 * 1024) {
                          throw const CloudFailure(
                            'Desktop OAuth configuration exceeds 16 KiB.',
                            '桌面端 OAuth 配置文件超过 16 KiB。',
                          );
                        }
                        await auth!.importClientConfiguration(
                          await file.readAsString(),
                        );
                        if (mounted) {
                          setState(
                            () => message = tr(
                              'Desktop OAuth configuration saved securely on this device. Connect Google Drive to continue.',
                              '桌面端 OAuth 配置已安全保存在本机。请连接 Google Drive 继续。',
                            ),
                          );
                        }
                      }),
                child: Text(
                  tr('Import Google Desktop configuration', '导入 Google 桌面端配置'),
                ),
              ),
            if (!connected && auth?.hasClientConfiguration == true)
              TextButton(
                onPressed: busy
                    ? null
                    : () => _run(() async {
                        await auth!.removeClientConfiguration();
                        if (mounted) setState(() {});
                      }),
                child: Text(
                  tr('Remove OAuth configuration', '移除 OAuth 配置'),
                ),
              ),
          ],
        ),
        _heading(tr('Cloud Backups', '云端备份')),
        Text(
          tr(
            'Encrypted snapshots on demand. Backups do not sync or merge devices.',
            '按需创建端到端加密快照。云端备份不会在多设备间自动同步或合并数据。',
          ),
        ),
        const SizedBox(height: 10),
        Text(
          !connected
              ? tr('Connect to view cloud backup history.', '连接账号后即可查看云端备份历史。')
              : full.isEmpty
              ? historyLoaded
                    ? tr(
                        'No verified full backups in this account.',
                        '当前账号下暂无已校验的完整备份。',
                      )
                    : tr(
                        'Refresh history to check the last successful full backup.',
                        '刷新备份历史以查看最近一次成功的完整备份。',
                      )
              : tr(
                  'Last successful full backup: ${_date(full.first.createdAt)}',
                  '最近一次成功的完整备份：${_date(full.first.createdAt)}',
                ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: ready
                  ? () => _upload(
                      CloudBackupKind.full,
                      SettingsTransfer.fromController(controller)
                          .encode(SettingsCategory.values.toSet()),
                    )
                  : null,
              child: Text(tr('Back Up Now', '立即备份')),
            ),
            OutlinedButton(
              onPressed: ready ? () => _browse(CloudBackupKind.full) : null,
              child: Text(tr('Restore from Google Drive', '从 Google Drive 恢复')),
            ),
            TextButton(
              onPressed: ready ? () => _run(_list) : null,
              child: Text(tr('Refresh cloud backups', '刷新云端备份')),
            ),
          ],
        ),
        if (busy) ...[
          const SizedBox(height: 12),
          Text(stage),
          LinearProgressIndicator(value: progress),
          if (progress != null) Text('${(progress! * 100).round()}%'),
        ],
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              tr('Last error: $error', '最近错误：$error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (message != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SelectableText(message!),
          ),
        for (final object in objects)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_date(object.createdAt)),
                  Text(_details(object)),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: ready && _compatible(object)
                            ? () => _restore(object)
                            : null,
                        child: Text(
                          tr('Download & review restore', '下载并预览恢复'),
                        ),
                      ),
                      TextButton(
                        onPressed: ready
                            ? () async {
                                if (await _confirm(
                                      tr('Delete this cloud backup?', '删除此云端备份？'),
                                      tr(
                                        '${_date(object.createdAt)}\n${_details(object)}\n\nThis permanently deletes this snapshot from Google Drive. Keep another recoverable backup before deleting.',
                                        '${_date(object.createdAt)}\n${_details(object)}\n\n此操作将从 Google Drive 永久删除该快照。删除前请确保保留了其他可恢复的备份。',
                                      ),
                                      tr('Delete backup', '删除备份'),
                                    ) &&
                                    mounted) {
                                  await _run(() async {
                                    await service!.provider.delete(object);
                                    await _list();
                                  });
                                }
                              }
                            : null,
                        child: Text(tr('Delete', '删除')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        SettingsSection(
          title: tr('How cloud backups work', '云端备份说明'),
          children: [
            SettingsHelperText(
              tr(
                'Includes every SQLite table and portable personalization. External linked files, PINs, credentials, per-widget customization, window position/startup and device-local controls are excluded. '
                    'Backups stay in your Google account’s hidden app storage. Google receives encrypted contents and backup metadata. TodoNavi reads account identity to show the connected account. '
                    'Delete snapshots before disconnecting; disconnect keeps cloud files. Full backups are limited to a 50 MiB database.',
                '包含全部 SQLite 数据表与可迁移的个性化设置；不包含外部关联文件、PIN 码、登录凭据、单个小组件独立外观、窗口位置/开机启动及本机专属控制项。'
                    '备份保存在您 Google 账号的隐藏应用存储空间中，Google 仅接收加密内容与备份元数据，TodoNavi 仅读取账号身份用于展示当前连接账号。'
                    '断开连接会保留云端文件，如需清理请先删除快照。完整备份支持最大 50 MiB 的数据库。',
              ),
            ),
          ],
        ),
        Text(
          tr(
            'Keep your recovery passphrase separately: it cannot be recovered.',
            '请妥善单独保管您的恢复口令，遗失后无法找回。',
          ),
        ),
        _heading(tr('Settings & Preferences Backup', '设置与偏好备份')),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: ready ? _settingsUpload : null,
              child: Text(
                tr('Back Up Settings to Google Drive', '备份设置到 Google Drive'),
              ),
            ),
            OutlinedButton(
              onPressed: ready ? () => _browse(CloudBackupKind.settings) : null,
              child: Text(
                tr('Restore Settings from Google Drive', '从 Google Drive 恢复设置'),
              ),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => showDialog<void>(
                      context: context,
                      builder: (_) => const SettingsTransferDialog(),
                    ),
              child: Text(
                tr('Import / Export Settings JSON', '导入 / 导出设置 JSON'),
              ),
            ),
          ],
        ),
        SettingsSection(
          title: tr('About settings backups', '关于设置备份'),
          children: [
            SettingsHelperText(
              tr(
                'Select appearance and themes (including shared widget theme colors), hotkey presets, calendar, sidebar order and task display. Per-widget customization stays on this device. Restore selected categories without changing tasks or events. Named hotkey presets can merge.',
                '可选择备份外观与主题（含共享小组件主题配色）、快捷键预设、日历、侧边栏顺序及任务显示偏好。单个小组件的独立设置保留在本机。恢复所选分类不会影响任务或日程数据，自定义快捷键预设支持合并。',
              ),
            ),
          ],
        ),
      ],
    );
  }
}
