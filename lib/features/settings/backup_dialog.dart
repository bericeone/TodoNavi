import 'package:flutter/material.dart';

import 'dart:io';
import 'dart:math' as math;

import '../../data/backup_service.dart';
import '../../data/app_database.dart';
import '../../l10n/app_locale.dart';
import '../../l10n/failure_message.dart';
import 'windows_database_file_dialog.dart';

String backupSummaryLabel(BackupSummary? summary) {
  final counts = summary?.counts.entries.where((entry) => entry.value > 0);
  if (counts == null || counts.isEmpty) {
    return tr('No records in this backup', '此备份中没有记录');
  }
  return counts.map((entry) {
    final label = switch (entry.key) {
      'tasks' => '项任务',
      'events' => '个日程事件',
      'categories' => '个分类',
      'projects' => '个项目',
      'habits' => '项习惯',
      'goals' => '个目标',
      'work sessions' => '个工作时段',
      'task recurrence series' => '个重复任务系列',
      _ => '条记录',
    };
    return tr('${entry.value} ${entry.key}', '${entry.value} $label');
  }).join(' · ');
}

String _backupFailureMessage(Object failure, String en, String zh) {
  final message = switch (failure) {
    StateError(:final message) => message,
    ArgumentError(:final message) => message,
    _ => null,
  };
  return switch (message) {
    'Backup name already exists' =>
      tr('A backup with this name already exists.', '已存在同名备份。'),
    'The export filename already exists' ||
    'The export filename was created by another process' =>
      tr('The export file already exists.', '导出文件已存在。'),
    'The export folder does not exist' =>
      tr('The export folder does not exist.', '导出文件夹不存在。'),
    'Import file is missing' => tr('The import file is missing.', '找不到导入文件。'),
    'Choose a .sqlite filename' =>
      tr('Choose a .sqlite filename.', '请选择扩展名为 .sqlite 的文件。'),
    'Snapshot is not a TodoNavi database' =>
      tr('This backup is not a TodoNavi database.', '此备份不是 TodoNavi 数据库。'),
    'A restore is already scheduled. Cancel it first.' =>
      tr('Cancel the existing scheduled restore first.', '请先取消已安排的恢复。'),
    'Backup changed. Reload the list.' =>
      tr('The backup changed. Reload the list.', '备份已更改，请重新加载列表。'),
    _ => failureMessage(failure, en, zh),
  };
}

class BackupDialog extends StatefulWidget {
  const BackupDialog({
    super.key,
    required this.service,
    this.automaticError,
    this.chooseImport,
    this.chooseExport,
    this.embedded = false,
  });
  final BackupService service;
  final Object? automaticError;
  final Future<File?> Function()? chooseImport;
  final Future<File?> Function()? chooseExport;
  final bool embedded;

  @override
  State<BackupDialog> createState() => _BackupDialogState();
}

class _BackupDialogState extends State<BackupDialog> {
  List<BackupRecord>? records;
  String? pendingName;
  String? restoreResult;
  String? error;
  String? success;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final loaded = await widget.service.list();
      final pending = await widget.service.pendingRestoreName();
      final result = await widget.service.restoreStatus();
      if (mounted) {
        setState(() {
          records = loaded;
          pendingName = pending;
          restoreResult = result;
          error = null;
        });
      }
    } catch (failure) {
      if (mounted) setState(() => error = _backupFailureMessage(failure, 'Could not load backups.', '无法加载备份。'));
    }
  }

  Future<void> _create() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.service.createBackup(BackupKind.manual);
      await _reload();
      if (mounted) {
        setState(
          () => success = tr('Backup created and verified.', '备份已创建并通过校验。'),
        );
      }
    } catch (failure) {
      if (mounted) setState(() => error = _backupFailureMessage(failure, 'Could not create the backup.', '无法创建备份。'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _export() async {
    setState(() {
      busy = true;
      error = null;
      success = null;
    });
    try {
      final destination =
          await (widget.chooseExport ??
              const WindowsDatabaseFileDialog().chooseExport)();
      if (destination == null || !mounted) return;
      final exported = await widget.service.exportTo(destination);
      if (mounted) {
        setState(
          () => success = tr(
            'Exported a verified SQLite snapshot to ${exported.path}',
            '已导出经校验的 SQLite 快照至 ${exported.path}',
          ),
        );
      }
    } catch (failure) {
      if (mounted) setState(() => error = _backupFailureMessage(failure, 'Could not export the database.', '无法导出数据库。'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _import() async {
    setState(() {
      busy = true;
      error = null;
      success = null;
    });
    try {
      final source =
          await (widget.chooseImport ??
              const WindowsDatabaseFileDialog().chooseImport)();
      if (source == null || !mounted) return;
      final imported = await widget.service.importSnapshot(
        source,
        appSchemaVersion: AppDatabase.currentSchemaVersion,
      );
      if (!mounted) return;
      setState(() {
        success = tr(
          'Staged a verified snapshot from ${source.path}',
          '已暂存来自 ${source.path} 的经校验快照',
        );
      });
      await _reload();
      if (mounted) await _schedule(imported, importedFrom: source.path);
    } catch (failure) {
      if (mounted) setState(() => error = _backupFailureMessage(failure, 'Could not import the database.', '无法导入数据库。'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _schedule(BackupRecord record, {String? importedFrom}) async {
    BackupSummary summary;
    try {
      summary = await widget.service.summarize(record);
    } catch (failure) {
      if (mounted) {
        setState(
          () => error = _backupFailureMessage(
            failure,
            'Could not preview backup.',
            '无法预览备份。',
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          tr('Replace current data on next launch?', '在下次启动时替换当前数据？'),
        ),
        content: Text(
          tr(
            '${importedFrom == null ? 'Stored backup' : 'Imported backup'} from ${_date(dialogContext, record.createdAt)}.\n\n'
                '${backupSummaryLabel(summary)}.\n\n'
                'When you next start TodoNavi, this backup replaces your current tasks, events, and other database records. It does not merge them. TodoNavi first saves your current database as a Before Restore backup so you can recover it.\n\n'
                'Changes made since this backup will no longer appear in the active database.',
            '${importedFrom == null ? '已保存的备份' : '导入的备份'}（创建时间：${_date(dialogContext, record.createdAt)}）。\n\n'
                '${backupSummaryLabel(summary)}。\n\n'
                '下次启动 TodoNavi 时，此备份将替换您当前的任务、日程及其他所有数据库记录，不会进行合并。TodoNavi 会先将当前数据库自动保存为一份“恢复前”备份，以便随时找回。\n\n'
                '在此备份之后所做的更改将不再显示在当前数据库中。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr('Confirm replacement', '确认替换')),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.service.scheduleRestore(
        record,
        appSchemaVersion: AppDatabase.currentSchemaVersion,
      );
      await _reload();
    } catch (failure) {
      if (mounted) setState(() => error = _backupFailureMessage(failure, 'Could not schedule the restore.', '无法安排恢复。'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _cancelRestore() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.service.cancelScheduledRestore();
      await _reload();
    } catch (failure) {
      if (mounted) setState(() => error = _backupFailureMessage(failure, 'Could not cancel the scheduled restore.', '无法取消已安排的恢复。'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = SizedBox(
      width: 700,
      height: widget.embedded
          ? 720
          : math.min(
              MediaQuery.sizeOf(context).height * 0.85,
              records != null && records!.length < 3 && pendingName == null
                  ? 480.0
                  : 620.0,
            ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: ListView(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('Backup & Restore', '备份与恢复'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (!widget.embedded)
                  IconButton(
                    tooltip: tr('Close backups', '关闭备份窗口'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            Text(
              tr(
                'Backups include your tasks, events, and other database records.',
                '备份包含您的任务、日程及其他数据库记录。',
              ),
            ),
            const SizedBox(height: 16),
            Text(
              tr('Create or export', '创建或导出'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: busy ? null : _create,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(
                    busy
                        ? tr('Creating…', '正在创建…')
                        : tr('Create backup now', '立即创建备份'),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : _export,
                  icon: const Icon(Icons.file_upload_outlined),
                  label: Text(tr('Export SQLite', '导出 SQLite')),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              tr('Import or restore', '导入或恢复'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              tr(
                'Restoring replaces the current database after you close and reopen TodoNavi.',
                '恢复操作将在您关闭并重新打开 TodoNavi 后替换当前数据库。',
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: busy || pendingName != null ? null : _import,
                icon: const Icon(Icons.file_download_outlined),
                label: Text(tr('Import SQLite', '导入 SQLite')),
              ),
            ),
            if (widget.automaticError != null)
              Text(
                _backupFailureMessage(
                  widget.automaticError!,
                  'The automatic backup failed.',
                  '自动备份失败。',
                ),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (success != null) SelectableText(success!),
            if (pendingName == null && restoreResult != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(tr(
                    restoreResult!,
                    '已恢复选定的备份，并成功打开数据库。',
                  )),
                ),
              ),
            if (pendingName != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Pending restore', '待执行的恢复'),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        tr(
                          'Close TodoNavi and its widget, then reopen TodoNavi to apply the backup. Your current database will first be saved as a Before Restore backup. This restore has not happened yet.',
                          '请关闭 TodoNavi 及其桌面小组件，然后重新打开 TodoNavi 以应用该备份。当前数据库会先保存为一份“恢复前”备份。目前恢复尚未执行。',
                        ),
                      ),
                      TextButton(
                        onPressed: busy ? null : _cancelRestore,
                        child: Text(
                          tr('Cancel scheduled restore', '取消已排期的恢复'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              tr('Backup history', '备份历史'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            records == null
                ? const Center(child: CircularProgressIndicator())
                : records!.isEmpty
                ? Center(child: Text(tr('No backups yet.', '暂无备份记录。')))
                : ListView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      for (final record in records!) ...[
                        ListTile(
                          dense: true,
                          leading: Icon(
                            record.schemaVersion < 0
                                ? Icons.warning_amber_outlined
                                : Icons.storage_outlined,
                          ),
                          title: Text(
                            '${_kind(record.kind)} · ${_date(context, record.createdAt)}',
                          ),
                          subtitle: Text(
                            record.schemaVersion < 0
                                ? tr('Integrity check failed', '完整性校验失败')
                                : '${_size(record.bytes)} · ${record.schemaVersion > AppDatabase.currentSchemaVersion ? tr('Newer version, cannot restore', '版本较新，无法恢复') : tr('Ready to restore', '可恢复')}',
                          ),
                          trailing:
                              record.schemaVersion < 1 ||
                                  record.schemaVersion >
                                      AppDatabase.currentSchemaVersion ||
                                  pendingName != null ||
                                  busy
                              ? null
                              : TextButton(
                                  onPressed: () => _schedule(record),
                                  child: Text(tr('Restore', '恢复')),
                                ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(
                            left: 48,
                            right: 8,
                            bottom: 4,
                          ),
                          child: ExpansionTile(
                            title: Text(tr('Details', '详情')),
                            tilePadding: EdgeInsets.zero,
                            children: [
                              Align(
                                alignment: Alignment.centerLeft,
                                child: SelectableText(
                                  tr(
                                    'Schema ${record.schemaVersion}\n${record.file.path}',
                                    '数据库结构版本 ${record.schemaVersion}\n${record.file.path}',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
          ],
        ),
      ),
    );
    return widget.embedded ? content : Dialog(child: content);
  }
}

String _date(BuildContext context, DateTime instant) {
  final local = instant.toLocal();
  final format = MaterialLocalizations.of(context);
  return '${format.formatMediumDate(local)} ${format.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

String _kind(BackupKind kind) => switch (kind) {
  BackupKind.automatic => tr('Automatic', '自动备份'),
  BackupKind.beforeUpgrade => tr('Before upgrade', '升级前备份'),
  BackupKind.beforeRestore => tr('Before restore', '恢复前备份'),
  BackupKind.manual => tr('Manual', '手动备份'),
};

String _size(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).toStringAsFixed(0)} KB'
    : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
