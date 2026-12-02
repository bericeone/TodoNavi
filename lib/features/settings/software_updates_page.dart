import 'package:life_manager/features/shared/anchored_select_field.dart';

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../shared/download_size.dart';

import 'package:path/path.dart' as path;

import '../../data/profile_paths.dart';
import '../../data/software_update_service.dart';
import '../../data/update_helper_launcher.dart';
import '../../app/app_controller.dart';
import '../../l10n/app_locale.dart';
import '../shared/date_labels.dart';
import '../../l10n/failure_message.dart';
import '../widget/native_widget_service.dart';

enum UpdateStatus {
  idle,
  checking,
  current,
  available,
  downloading,
  ready,
  offline,
  failed,
}

class SoftwareUpdatesPage extends ConsumerStatefulWidget {
  const SoftwareUpdatesPage({
    super.key,
    required this.nativeWidget,
    this.preferenceStore,
    this.updateService,
  });
  final NativeWidgetService nativeWidget;
  final UpdatePreferenceStore? preferenceStore;
  final SoftwareUpdateService? updateService;

  @override
  ConsumerState<SoftwareUpdatesPage> createState() =>
      _SoftwareUpdatesPageState();
}

class _SoftwareUpdatesPageState extends ConsumerState<SoftwareUpdatesPage> {
  late final SoftwareUpdateService _service =
      widget.updateService ?? SoftwareUpdateService();
  late final UpdatePreferenceStore _store;
  UpdatePreferences _preferences = const UpdatePreferences();
  UpdateRelease? _release;
  UpdateStatus _status = UpdateStatus.idle;
  String? _error;
  String _version = 'Loading…';
  File? _package;
  int _received = 0;
  bool _portable = false;
  bool _installing = false;
  bool _detailsExpanded = false;

  bool get _updatesEnabled =>
      !SoftwareUpdateService.forkUpdatesDisabled || widget.updateService != null;

  @override
  void initState() {
    super.initState();
    if (_updatesEnabled) {
      _store = widget.preferenceStore ?? UpdatePreferenceStore.forActiveProfile();
    }
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      final version = (Platform.isWindows || Platform.isMacOS)
          ? await const MethodChannel('life_manager/window_theme')
                .invokeMethod<String>('getVersion')
          : null;
      if (!_updatesEnabled) {
        if (mounted) setState(() => _version = version ?? 'Unknown');
        return;
      }
      final preferences = await _store.load();
      final portable = File(
        path.join(
          File(Platform.resolvedExecutable).parent.path,
          ProfilePaths.portableMarkerName,
        ),
      ).existsSync();
      if (!mounted) return;
      final previousFailure = widget.preferenceStore == null
          ? await _lastInstallFailure()
          : null;
      if (!mounted) return;
      setState(() {
        _version = version ?? 'Unknown';
        _preferences = preferences;
        _portable = portable;
        if (previousFailure != null) {
          _status = UpdateStatus.failed;
          _error = previousFailure;
        }
      });
      if (preferences.automaticChecks && previousFailure == null) {
        await _check();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = UpdateStatus.failed;
          _error = failureMessage(error, 'Could not load update settings.', '无法加载更新设置。');
        });
      }
    }
  }

  Future<String?> _lastInstallFailure() async {
    final root = Directory(
      path.join(ProfilePaths.activeDirectory().path, 'updates'),
    );
    if (!await root.exists()) return null;
    final results = <File>[];
    await for (final child in root.list()) {
      if (child is Directory) {
        final result = File(path.join(child.path, 'last-install-result.txt'));
        if (await result.exists()) results.add(result);
      }
    }
    if (results.isEmpty) return null;
    results.sort(
      (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
    );
    final message = await results.first.readAsString();
    if (!message.startsWith('Update failed:')) return null;
    debugPrint(message.trim());
    return tr('The last update could not be installed.', '上一次更新安装失败。');
  }

  Future<void> _save(UpdatePreferences value) async {
    try {
      await _store.save(value);
      if (mounted) setState(() => _preferences = value);
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = UpdateStatus.failed;
          _error = failureMessage(
            error,
            'Could not save update settings.',
            '无法保存更新设置。',
          );
        });
      }
    }
  }

  Future<void> _check() async {
    if (!_updatesEnabled ||
        _status == UpdateStatus.checking ||
        _status == UpdateStatus.downloading ||
        _version == 'Loading…') {
      return;
    }
    setState(() {
      _status = UpdateStatus.checking;
      _error = null;
      _release = null;
      _package = null;
      _detailsExpanded = false;
    });
    try {
      final result = await _service.check(
        currentVersion: _version,
        channel: _preferences.channel,
        portable: _portable,
      );
      final updated = _preferences.copyWith(
        lastChecked: DateTime.now().toUtc(),
      );
      await _store.save(updated);
      if (!mounted) return;
      setState(() {
        _preferences = updated;
        _release = result;
        _status = result == null
            ? UpdateStatus.current
            : UpdateStatus.available;
      });
    } on SocketException catch (error) {
      if (mounted) {
        setState(() {
          _status = UpdateStatus.offline;
          _error = failureMessage(error, 'No internet connection.', '无网络连接。');
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = UpdateStatus.failed;
          _error = failureMessage(error, 'Could not check for updates.', '无法检查更新。');
        });
      }
    }
  }

  Future<void> _download() async {
    final release = _release;
    if (release == null) return;
    setState(() {
      _status = UpdateStatus.downloading;
      _received = 0;
      _error = null;
    });
    try {
      final folder = Directory(
        path.join(ProfilePaths.activeDirectory().path, 'updates', release.tag),
      );
      final package = await _service.download(
        release,
        folder,
        onProgress: (received, _) {
          if (mounted) setState(() => _received = received);
        },
      );
      if (mounted) {
        setState(() {
          _package = package;
          _status = UpdateStatus.ready;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = UpdateStatus.failed;
          _error = failureMessage(error, 'Could not download the update.', '无法下载更新。');
        });
      }
    }
  }

  Future<void> _install() async {
    if (_installing) return;
    final package = _package;
    final release = _release;
    if (package == null || release == null) return;
    setState(() => _installing = true);
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Install TodoNavi ${release.tag}?', '安装 TodoNavi ${release.tag}？')),
        content: Text(
          tr(
            'The package matches the SHA-256 digest published by GitHub, but '
                'TodoNavi releases are currently unsigned. A checksum does not prove '
                'publisher identity. The app and widget will close, then TodoNavi '
                'will restart. Keep your backup before continuing.',
            '安装包已通过 GitHub 发布的 SHA-256 校验，但当前 TodoNavi 发布版本暂未进行数字签名（校验和无法证明发布者身份）。继续安装将关闭主程序与桌面小组件，并在更新完成后重启 TodoNavi。建议在继续前保留数据备份。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Install unsigned update', '安装未签名更新')),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) {
      if (mounted) setState(() => _installing = false);
      return;
    }
    try {
      // Installation is delegated to a separate process after verification.
      if (widget.nativeWidget.isAvailable) {
        await widget.nativeWidget.close();
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await _launchInstaller(package);
    } catch (error) {
      if (mounted) {
        setState(() {
          _installing = false;
          _status = UpdateStatus.failed;
          _error = failureMessage(error, 'Could not start update.', '无法启动更新程序。');
        });
      }
    }
  }

  Future<void> _launchInstaller(File package) async {
    if (!Platform.isWindows) {
      throw UserFacingStateError(tr('Windows updates only', '仅支持 Windows 更新'));
    }
    final release = _release!;
    if ((await package.length()) != release.size ||
        (await sha256.bind(package.openRead()).first).toString() !=
            release.sha256Digest) {
      throw UserFacingStateError(
        tr(
          'Downloaded package changed after verification',
          '已下载的安装包在校验后被修改',
        ),
      );
    }
    final target = File(Platform.resolvedExecutable).parent;
    String stage = '';
    if (_portable) {
      final parent = target.parent;
      final nonce = DateTime.now().microsecondsSinceEpoch;
      final container = Directory(
        path.join(parent.path, '.todonavi-extract-$nonce'),
      );
      await container.create();
      try {
        final isZh = AppLocale.isZh;
        await Isolate.run(
          () => _extractPortable(package.path, container.path, isZh),
        );
        final extracted = Directory(
          path.join(container.path, _portableArchiveDirectory),
        );
        if (!await File(path.join(extracted.path, 'TodoNavi.exe')).exists() ||
            !await File(path.join(extracted.path, 'TodoNaviWidget.exe'))
                .exists() ||
            !await File(path.join(extracted.path, 'PORTABLE-MODE')).exists() ||
            !await File(path.join(extracted.path, 'flutter_windows.dll'))
                .exists() ||
            !await File(path.join(extracted.path, 'sqlite3.dll')).exists()) {
          throw UserFacingStateError(
            tr(
              'Portable archive lacks required application files',
              '便携版压缩包缺少必要的应用文件',
            ),
          );
        }
        stage = path.join(parent.path, '.todonavi-stage-$nonce');
        await extracted.rename(stage);
      } finally {
        if (await container.exists()) await container.delete(recursive: true);
      }
    } else if (path.extension(package.path).toLowerCase() != '.exe') {
      throw UserFacingStateError(tr('Unexpected installer package', '非预期的安装包格式'));
    }
    final script = File(path.join(package.parent.path, 'update-helper.ps1'));
    final bundled = await rootBundle.loadString('tools/update-helper.ps1');
    await script.writeAsString(bundled, flush: true);
    final ready = File(path.join(package.parent.path, 'helper-ready.txt'));
    final result = File(
      path.join(package.parent.path, 'last-install-result.txt'),
    );
    await startUpdateHelper(
      script: script,
      readyFile: ready,
      resultFile: result,
      arguments: [
        '-Mode',
        _portable ? 'portable' : 'installed',
        '-Package',
        package.path,
        '-Target',
        target.path,
        '-Digest',
        release.sha256Digest,
        '-Size',
        '${release.size}',
        '-ParentPid',
        '$pid',
        '-ReadyFile',
        ready.path,
        '-ExpectedVersion',
        release.tag.startsWith('v') ? release.tag.substring(1) : release.tag,
        '-ShowErrors',
        if (_portable) ...['-Stage', stage],
      ],
    );
    try {
      await ref.read(appControllerProvider).repository.db.close();
    } finally {
      // Once the helper is running, this process must release bundle files.
      exit(0);
    }
  }

  @override
  void dispose() {
    if (_updatesEnabled) _service.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final release = _release;
    final total = release?.size ?? 0;
    final statusText = switch (_status) {
      UpdateStatus.idle => tr('Ready to check', '准备检查'),
      UpdateStatus.checking => tr(
        'Checking GitHub Releases…',
        '正在检查 GitHub Releases…',
      ),
      UpdateStatus.current => tr('Up to date', '已是最新版本'),
      UpdateStatus.available => tr('Update available', '有可用更新'),
      UpdateStatus.downloading => tr('Downloading update…', '正在下载更新…'),
      UpdateStatus.ready => tr('Ready to install', '准备就绪，可以安装'),
      UpdateStatus.offline => tr('Offline', '离线'),
      UpdateStatus.failed => tr('Update failed', '更新失败'),
    };
    final versionText = _version == 'Loading…'
        ? tr('Loading…', '加载中…')
        : _version == 'Unknown'
        ? tr('Unknown', '未知')
        : _version;
    final installedVersion = ListTile(
      title: Text(tr('Installed version', '当前安装版本')),
      subtitle: Text(versionText),
    );
    if (!_updatesEnabled) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          installedVersion,
          ListTile(
            title: Text(tr('Status', '状态')),
            subtitle: Text(
              tr(
                'Software updates are disabled for this build.',
                '此版本已禁用软件更新。',
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        installedVersion,
        ListTile(
          title: Text(tr('Status', '状态')),
          subtitle: Text(statusText),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SelectableText(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (release != null) ...[
          ListTile(
            title: Text(tr('Available update', '可用更新')),
            subtitle: Text('TodoNavi ${release.tag}'),
          ),
          if (_status == UpdateStatus.downloading)
            LinearProgressIndicator(
              value: total <= 0 ? null : (_received / total).clamp(0.0, 1.0),
            ),
          if (_status == UpdateStatus.downloading)
            Text(formatDownloadSize(_received, total: total)),
        ],
        ListTile(
          title: Text(tr('Last checked', '上次检查时间')),
          subtitle: Text(
            _preferences.lastChecked == null
                ? tr('Never', '从未')
                : localDateTimeLabel(context, _preferences.lastChecked!),
          ),
        ),
        SwitchListTile(
          title: Text(tr('Automatically check for updates', '自动检查更新')),
          subtitle: Text(
            tr(
              'Checks when you open Software Updates; downloads require your approval.',
              '打开“软件更新”页面时自动检查；下载更新需经您确认。',
            ),
          ),
          value: _preferences.automaticChecks,
          onChanged: (value) =>
              _save(_preferences.copyWith(automaticChecks: value)),
        ),
        const SizedBox(height: 12),
        AnchoredSelectField<UpdateChannel>(
          initialValue: _preferences.channel,
          externalLabel: tr('Update channel', '更新通道'),
          decoration: const InputDecoration(),
          items: [
            DropdownMenuItem(
              value: UpdateChannel.stable,
              child: Text(tr('Stable', '稳定版')),
            ),
            DropdownMenuItem(
              value: UpdateChannel.prerelease,
              child: Text(tr('Pre-release', '预发布版')),
            ),
          ],
          onChanged: (value) async {
            if (value == null) return;
            await _save(_preferences.copyWith(channel: value));
            if (mounted) {
              setState(() {
                _status = UpdateStatus.idle;
                _release = null;
                _package = null;
              });
            }
          },
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed:
                _status == UpdateStatus.checking ||
                    _status == UpdateStatus.downloading
                ? null
                : _check,
            icon: const Icon(Icons.refresh),
            label: Text(tr('Check for Updates', '检查更新')),
          ),
        ),
        if (release != null) ...[
          const SizedBox(height: 8),
          if (_status == UpdateStatus.available ||
              _status == UpdateStatus.failed)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: _download,
                child: Text(
                  _status == UpdateStatus.failed
                      ? tr('Retry download', '重试下载')
                      : tr('Download update', '下载更新'),
                ),
              ),
            ),
          if (_status == UpdateStatus.ready)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: _installing ? null : _install,
                child: Text(
                  _installing
                      ? tr('Preparing update…', '正在准备更新…')
                      : tr('Update and Restart', '更新并重启'),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Semantics(
            expanded: _detailsExpanded,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              title: Text(tr('Details', '更新详情')),
              trailing: Icon(
                _detailsExpanded ? Icons.expand_less : Icons.expand_more,
              ),
              onTap: () => setState(() => _detailsExpanded = !_detailsExpanded),
            ),
          ),
          if (_detailsExpanded)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: MarkdownBody(
                    data: release.notes.isEmpty
                        ? tr('No release notes provided.', '暂无版本更新说明。')
                        : release.notes,
                    selectable: true,
                    imageBuilder: (uri, title, alt) => const SizedBox.shrink(),
                    onTapLink: (_, href, title) async {
                      final uri = href == null ? null : Uri.tryParse(href);
                      if (uri != null &&
                          uri.scheme == 'https' &&
                          uri.host.isNotEmpty &&
                          uri.userInfo.isEmpty &&
                          uri.toString().length <= 2048) {
                        await const MethodChannel('life_manager/file_dialog')
                            .invokeMethod<void>('openResource', uri.toString());
                      }
                    },
                    styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context))
                        .copyWith(
                          a: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            decoration: TextDecoration.underline,
                          ),
                          p: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(height: 1.45),
                        ),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

const _portableArchiveDirectory = 'TodoNavi';

void _extractPortable(String archivePath, String containerPath, bool isZh) {
  final input = InputFileStream(archivePath);
  try {
    final archive = ZipDecoder().decodeStream(input, verify: true);
    final names = <String>{};
    var total = 0;
    for (final file in archive) {
      final name = file.name.replaceAll('\\', '/');
      if (!name.startsWith('$_portableArchiveDirectory/') ||
          name.contains('..') ||
          name.contains(':') ||
          file.isSymbolicLink ||
          !names.add(name.toLowerCase())) {
        throw FormatException(
          isZh
              ? '便携版压缩包包含不安全或重复的条目'
              : 'Unsafe or duplicate portable archive entry',
        );
      }
      total += file.size;
      if (total > 1024 * 1024 * 1024) {
        throw FormatException(
          isZh
              ? '便携版压缩包解压后体积超出允许上限'
              : 'Portable archive expands beyond the allowed size',
        );
      }
      if (RegExp(
        r'\.(sqlite|db)(-wal|-shm)?$|\.log$|\.pem$|\.key$',
        caseSensitive: false,
      ).hasMatch(name)) {
        throw FormatException(
          isZh ? '便携版压缩包中包含私有数据文件' : 'Portable archive contains private data',
        );
      }
    }
    extractArchiveToDiskSync(
      archive,
      containerPath,
      maxSize: 1024 * 1024 * 1024,
    );
  } finally {
    input.closeSync();
  }
}
