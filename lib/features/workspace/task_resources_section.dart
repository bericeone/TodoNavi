import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;

import '../../data/app_database.dart';
import '../../data/life_repository.dart';
import '../../domain/task_resources.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import '../shared/liquid_glass_menu.dart';
import 'windows_resource_dialog.dart';

class TaskResourcesSection extends StatefulWidget {
  const TaskResourcesSection({
    super.key,
    required this.taskId,
    required this.repository,
    this.dialog = const WindowsResourceDialog(),
  });

  final String taskId;
  final LifeRepository repository;
  final WindowsResourceDialog dialog;

  @override
  State<TaskResourcesSection> createState() => _TaskResourcesSectionState();
}

class _TaskResourcesSectionState extends State<TaskResourcesSection> {
  static const _dropChannel = MethodChannel('life_manager/file_drop');
  final _dropArea = GlobalKey();
  bool dropAvailable = false;
  bool dropHover = false;
  List<TaskResource>? resources;
  final availability = <String, bool>{};
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
    if (Platform.isWindows) {
      _dropChannel.setMethodCallHandler(_handleDropEvent);
      _dropChannel
          .invokeMethod<bool>('available')
          .then((available) {
            if (mounted) setState(() => dropAvailable = available == true);
          })
          .catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    if (Platform.isWindows) _dropChannel.setMethodCallHandler(null);
    super.dispose();
  }

  bool _insideDropArea(dynamic arguments) {
    if (arguments is! Map) return false;
    final x = arguments['x'];
    final y = arguments['y'];
    final render = _dropArea.currentContext?.findRenderObject();
    if (x is! num || y is! num || render is! RenderBox) return false;
    final local = render.globalToLocal(Offset(x.toDouble(), y.toDouble()));
    return local.dx >= 0 &&
        local.dy >= 0 &&
        local.dx < render.size.width &&
        local.dy < render.size.height;
  }

  Future<void> _handleDropEvent(MethodCall call) async {
    if (!mounted) return;
    if (call.method == 'leave') {
      if (dropHover) setState(() => dropHover = false);
      return;
    }
    final inside = _insideDropArea(call.arguments);
    if (call.method == 'hover') {
      if (inside != dropHover) setState(() => dropHover = inside);
      return;
    }
    if (dropHover) setState(() => dropHover = false);
    if (call.method != 'drop' || !inside || busy) return;
    final arguments = call.arguments;
    final raw = arguments is Map ? arguments['files'] : null;
    if (raw is! List) return;
    final paths = raw.whereType<String>().toList();
    if (paths.isEmpty) return;
    await _acceptDrop(paths);
  }

  Future<void> _acceptDrop(List<String> paths) async {
    final unique = <String, String>{};
    for (final entered in paths) {
      final absolute = path.normalize(path.absolute(entered));
      unique[absolute.toLowerCase()] = absolute;
    }
    try {
      for (final file in unique.values) {
        if (await FileSystemEntity.type(file, followLinks: false) !=
            FileSystemEntityType.file) {
          throw UserFacingStateError(
            tr(
              'Dropped file is missing, inaccessible, or unsupported: $file',
              '拖入的文件缺失、无法访问或不受支持：$file',
            ),
          );
        }
      }
    } catch (failure) {
      if (mounted) setState(() => error = failureMessage(failure, 'Could not link the dropped files.', '无法关联拖入的文件。'));
      return;
    }
    if (!mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          tr(
            'Add ${unique.length} file${unique.length == 1 ? '' : 's'}?',
            '添加 ${unique.length} 个文件？',
          ),
        ),
        content: Text(
          tr(
            'Attach stores portable copies in the task database. Link keeps files at their original location on this computer.',
            '“添加附件副本”会将文件副本存入任务数据库以便迁移；“链接原文件”则保留文件在当前电脑的原位置。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel', '取消')),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(context, 'link'),
            child: Text(tr('Link originals', '链接原文件')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'attach'),
            child: Text(tr('Attach copies', '添加附件副本')),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    await _run(() async {
      final existingLinks = (resources ?? const <TaskResource>[])
          .where((item) => item.kind == TaskResourceKind.externalFile)
          .map(
            (item) => path.normalize(path.absolute(item.target!)).toLowerCase(),
          )
          .toSet();
      for (final file in unique.values) {
        if (choice == 'link') {
          if (existingLinks.contains(file.toLowerCase())) continue;
          await widget.repository.addExternalResource(
            widget.taskId,
            TaskResourceKind.externalFile,
            file,
          );
        } else {
          await widget.repository.attachManagedFile(widget.taskId, File(file));
        }
      }
    });
  }

  Future<void> _reload() async {
    try {
      final loaded = await widget.repository.taskResources(widget.taskId);
      final states = <String, bool>{};
      for (final resource in loaded) {
        if (resource.kind == TaskResourceKind.externalFile ||
            resource.kind == TaskResourceKind.externalFolder) {
          try {
            states[resource.id] =
                await FileSystemEntity.type(
                  resource.target!,
                  followLinks: false,
                ) ==
                (resource.kind == TaskResourceKind.externalFile
                    ? FileSystemEntityType.file
                    : FileSystemEntityType.directory);
          } on FileSystemException {
            states[resource.id] = false;
          }
        }
      }
      if (mounted) {
        setState(() {
          resources = loaded;
          availability
            ..clear()
            ..addAll(states);
        });
      }
    } catch (failure) {
      if (mounted) setState(() => error = failureMessage(failure, 'Could not load the task resources.', '无法加载任务资源。'));
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
      await _reload();
    } catch (failure) {
      if (mounted) setState(() => error = failureMessage(failure, 'Could not update the task resource.', '无法更新任务资源。'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String?> _textDialog(
    String title,
    String initial,
    String label,
  ) async {
    var value = initial;
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          onChanged: (text) => value = text,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, value),
            child: Text(tr('Save', '保存')),
          ),
        ],
      ),
    );
  }

  Future<void> _addUrl() async {
    final entered = await _textDialog(
      tr('Add URL', '添加链接'),
      '',
      tr('Website or application link', '网页或应用链接'),
    );
    if (entered == null) return;
    await _run(() async {
      await widget.repository.addExternalResource(
        widget.taskId,
        TaskResourceKind.url,
        entered,
      );
    });
  }

  Future<void> _open(TaskResource resource) async {
    await _run(() async {
      if (resource.kind == TaskResourceKind.managed) {
        final extension = path
            .extension(resource.originalName ?? '')
            .toLowerCase();
        if (extension.isNotEmpty &&
            !RegExp(r'^\.[a-z0-9]{1,10}$').hasMatch(extension)) {
          throw UserFacingStateError(
            tr('Attachment type cannot be opened here', '无法在此打开该附件类型'),
          );
        }
        if (_unsafeExtension(extension)) {
          throw UserFacingStateError(
            tr(
              'Executable or shortcut attachments cannot be opened here',
              '出于安全限制，无法在此打开可执行文件或快捷方式附件',
            ),
          );
        }
        final bytes = await widget.repository.managedAttachmentBytes(resource);
        final cache = Directory(
          path.join(
            (await AppDatabase.defaultFile()).parent.path,
            'attachment-cache',
          ),
        );
        await cache.create(recursive: true);
        final target = File(path.join(cache.path, '${resource.id}$extension'));
        final temporary = File('${target.path}.tmp');
        try {
          await temporary.writeAsBytes(bytes, flush: true);
          if (await target.exists()) await target.delete();
          await temporary.rename(target.path);
        } catch (_) {
          if (await temporary.exists()) await temporary.delete();
          rethrow;
        }
        await widget.dialog.open(target.path);
        return;
      }
      final target = resource.target!;
      if (resource.kind == TaskResourceKind.url) {
        final scheme = Uri.parse(target).scheme.toLowerCase();
        if (scheme != 'http' && scheme != 'https') {
          final approved = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(tr('Open application link?', '打开应用链接？')),
              content: Text(target),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(tr('Cancel', '取消')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(tr('Open link', '打开链接')),
                ),
              ],
            ),
          );
          if (approved != true) return;
        }
      } else {
        final kind = await FileSystemEntity.type(target, followLinks: false);
        final expected = resource.kind == TaskResourceKind.externalFile
            ? FileSystemEntityType.file
            : FileSystemEntityType.directory;
        if (kind != expected) {
          throw UserFacingStateError(tr('External resource is unavailable', '外部资源不可用'));
        }
        if (resource.kind == TaskResourceKind.externalFile &&
            _unsafeExtension(path.extension(target).toLowerCase())) {
          throw UserFacingStateError(
            tr(
              'Executable or shortcut files cannot be opened here',
              '出于安全限制，无法在此打开可执行文件或快捷方式',
            ),
          );
        }
      }
      await widget.dialog.open(target);
    });
  }

  Future<void> _remove(TaskResource resource) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Remove task resource?', '移除任务资源？')),
        content: Text(
          resource.kind == TaskResourceKind.managed
              ? tr(
                  'The stored copy of ${resource.label} will be removed from this task.',
                  '将从此任务中移除“${resource.label}”的已存储副本。',
                )
              : tr(
                  'The link to ${resource.label} will be removed. The external file or folder will not be changed.',
                  '将移除指向“${resource.label}”的链接，外部文件或文件夹本身不会被修改。',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Remove', '移除')),
          ),
        ],
      ),
    );
    if (approved == true) {
      await _run(() => widget.repository.removeTaskResource(resource));
    }
  }

  @override
  Widget build(BuildContext context) => Container(
    key: _dropArea,
    decoration: BoxDecoration(
      border: Border.all(
        color: dropHover
            ? Theme.of(context).colorScheme.primary
            : Colors.transparent,
        width: 2,
      ),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Resources', '关联资源'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (dropAvailable && dropHover)
          Text(
            tr('Release to add files', '松开以添加文件'),
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            IconButton.outlined(
              tooltip: tr('Attach a copy of a file', '添加文件副本作为附件'),
              onPressed: busy
                  ? null
                  : () => _run(() async {
                      final file = await widget.dialog.chooseFile();
                      if (file != null) {
                        await widget.repository.attachManagedFile(
                          widget.taskId,
                          file,
                        );
                      }
                    }),
              icon: const Icon(Icons.attach_file, size: 18),
            ),
            IconButton.outlined(
              tooltip: tr('Link an existing file', '链接现有文件'),
              onPressed: busy
                  ? null
                  : () => _run(() async {
                      final file = await widget.dialog.chooseFile();
                      if (file != null) {
                        await widget.repository.addExternalResource(
                          widget.taskId,
                          TaskResourceKind.externalFile,
                          file.path,
                        );
                      }
                    }),
              icon: const Icon(Icons.insert_drive_file_outlined, size: 18),
            ),
            IconButton.outlined(
              tooltip: tr('Link an existing folder', '链接现有文件夹'),
              onPressed: busy
                  ? null
                  : () => _run(() async {
                      final folder = await widget.dialog.chooseFolder();
                      if (folder != null) {
                        await widget.repository.addExternalResource(
                          widget.taskId,
                          TaskResourceKind.externalFolder,
                          folder.path,
                        );
                      }
                    }),
              icon: const Icon(Icons.folder_outlined, size: 18),
            ),
            IconButton.outlined(
              tooltip: tr('Add a URL', '添加链接 (URL)'),
              onPressed: busy ? null : _addUrl,
              icon: const Icon(Icons.link, size: 18),
            ),
          ],
        ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (resources == null) const LinearProgressIndicator(),
        for (final resource in resources ?? <TaskResource>[])
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(resource.label),
            subtitle: Text(
              '${_kindLabel(resource.kind)} · ${_resourceStatus(resource)}'
              '${resource.byteSize == null
                  ? ''
                  : resource.kind == TaskResourceKind.managed
                  ? tr(' · ${resource.byteSize} bytes', ' · ${resource.byteSize} 字节')
                  : tr(' · ${resource.byteSize} bytes when linked', ' · 链接时 ${resource.byteSize} 字节')}',
            ),
            trailing: LiquidGlassMenuButton<String>(
              tooltip: tr(
                'Resource actions for ${resource.label}',
                '“${resource.label}”的资源操作',
              ),
              bareIcon: true,
              iconButtonSize: 32,
              preferRightAlign: true,
              enabled: !busy,
              onSelected: (action) async {
                if (action == 'open') await _open(resource);
                if (action == 'remove') await _remove(resource);
                if (action == 'rename') {
                  final label = await _textDialog(
                    tr('Rename resource', '重命名资源'),
                    resource.label,
                    tr('Label', '显示名称'),
                  );
                  if (label != null) {
                    await _run(
                      () =>
                          widget.repository.renameTaskResource(resource, label),
                    );
                  }
                }
                if (action == 'edit') {
                  final target = await _textDialog(
                    tr('Edit URL', '编辑链接'),
                    resource.target!,
                    tr('URL', '链接地址 (URL)'),
                  );
                  if (target != null) {
                    await _run(
                      () => widget.repository.updateTaskUrl(resource, target),
                    );
                  }
                }
              },
              itemBuilder: (_) => [
                LiquidGlassMenuItem(
                  value: 'open',
                  icon: Icons.open_in_new_rounded,
                  label: tr('Open', '打开'),
                ),
                LiquidGlassMenuItem(
                  value: 'rename',
                  icon: Icons.drive_file_rename_outline,
                  label: tr('Rename label', '重命名标签'),
                ),
                if (resource.kind == TaskResourceKind.url)
                  LiquidGlassMenuItem(
                    value: 'edit',
                    icon: Icons.link_outlined,
                    label: tr('Edit URL', '编辑链接'),
                  ),
                LiquidGlassMenuItem(
                  value: 'remove',
                  icon: Icons.delete_outline,
                  label: tr('Remove', '移除'),
                  danger: true,
                ),
              ],
            ),
          ),
      ],
    ),
  );

  String _resourceStatus(TaskResource resource) => switch (resource.kind) {
    TaskResourceKind.managed => tr('Stored', '已存储副本'),
    TaskResourceKind.url => tr(
      'Availability checked when opened',
      '打开时检查可用性',
    ),
    _ =>
      availability[resource.id] == true
          ? tr('Available', '可用')
          : tr('Unavailable or inaccessible', '不可用或无法访问'),
  };
}

String _kindLabel(TaskResourceKind kind) => switch (kind) {
  TaskResourceKind.managed => tr('Attachment', '附件'),
  TaskResourceKind.externalFile => tr('External file', '外部文件'),
  TaskResourceKind.externalFolder => tr('External folder', '外部文件夹'),
  TaskResourceKind.url => tr('URL', '链接'),
};

bool _unsafeExtension(String extension) => const {
  '.exe',
  '.com',
  '.bat',
  '.cmd',
  '.ps1',
  '.psm1',
  '.vbs',
  '.vbe',
  '.js',
  '.jse',
  '.wsf',
  '.wsh',
  '.scr',
  '.msi',
  '.msp',
  '.lnk',
  '.url',
  '.scf',
  '.hta',
  '.cpl',
  '.reg',
}.contains(extension);
