import 'package:flutter/material.dart';

import 'dart:io';
import 'dart:math' as math;

import '../../data/backup_service.dart';
import '../../data/app_database.dart';
import '../../l10n/app_locale.dart';
import 'windows_database_file_dialog.dart';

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
  final String? automaticError;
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
      if (mounted) setState(() => error = '$failure');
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
      if (mounted) setState(() => error = '$failure');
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
      if (mounted) setState(() => error = '$failure');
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
      if (mounted) setState(() => error = '$failure');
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
          () => error = tr(
            'Could not preview backup: $failure',
            '无法预览备份：$failure',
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
                '${summary.description.isEmpty ? 'No records in this backup' : summary.description}.\n\n'
                'When you next start Todorbit, this backup replaces your current tasks, events, and other database records. It does not merge them. Todorbit first saves your current database as a Before Restore backup so you can recover it.\n\n'
                'Changes made since this backup will no longer appear in the active database.',
            '${importedFrom == null ? '已保存的备份' : '导入的备份'}（创建时间：${_date(dialogContext, record.createdAt)}）。\n\n'
                '${summary.description.isEmpty ? '此备份中没有记录' : summary.description}。\n\n'
                '下次启动 Todorbit 时，此备份将替换您当前的任务、日程及其他所有数据库记录，不会进行合并。Todorbit 会先将当前数据库自动保存为一份“恢复前”备份，以便随时找回。\n\n'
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
      if (mounted) setState(() => error = '$failure');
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
      if (mounted) setState(() => error = '$failure');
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
                'Restoring replaces the current database after you close and reopen Todorbit.',
                '恢复操作将在您关闭并重新打开 Todorbit 后替换当前数据库。',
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
                tr(
                  'Automatic backup failed: ${widget.automaticError}',
                  '自动备份失败：${widget.automaticError}',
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
                  child: Text(restoreResult!),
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
                          'Close Todorbit and its widget, then reopen Todorbit to apply the backup. Your current database will first be saved as a Before Restore backup. This restore has not happened yet.',
                          '请关闭 Todorbit 及其桌面小组件，然后重新打开 Todorbit 以应用该备份。当前数据库会先保存为一份“恢复前”备份。目前恢复尚未执行。',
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
