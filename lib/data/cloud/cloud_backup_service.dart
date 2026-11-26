import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:uuid/uuid.dart';

import '../app_database.dart';
import '../backup_service.dart';
import 'cloud_backup_codec.dart';
import 'cloud_storage_provider.dart';

class CloudRestorePreview {
  const CloudRestorePreview(this.manifest, this.snapshot, this.summary);
  final Map<String, dynamic> manifest;
  final BackupRecord? snapshot;
  final BackupSummary? summary;
}

class CloudBackupService {
  CloudBackupService({
    required this.local,
    required this.provider,
    required this.appVersion,
    CloudBackupCodec? codec,
  }) : codec = codec ?? CloudBackupCodec();
  final BackupService local;
  final CloudStorageProvider provider;
  final CloudBackupCodec codec;
  final String appVersion;

  Future<String> _profileId() async {
    final file = File(
      path.join(local.databaseFile.parent.path, 'cloud-profile-id'),
    );
    if (await file.exists()) {
      final id = (await file.readAsString()).trim();
      if (Uuid.isValidUUID(fromString: id)) return id;
      throw const CloudFailure('Local cloud profile identifier is invalid.', '本地云备份配置标识无效。');
    }
    final id = const Uuid().v4();
    await file.writeAsString(id, flush: true);
    return id;
  }

  Future<CloudObject> backUp({
    required CloudBackupKind kind,
    required String settings,
    required String passphrase,
    required CloudProgress progress,
  }) async {
    if (provider.account == null) {
      throw const CloudFailure('Connect Google Drive first.', '请先连接 Google Drive。');
    }
    final accountId = provider.account!.id;
    final id = const Uuid().v4();
    final profileId = await _profileId();
    final manifest = <String, dynamic>{
      'format': 'todorbit-cloud-package',
      'version': 1,
      'id': id,
      'profileId': profileId,
      'appVersion': appVersion,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'kind': kind.name,
      'schema': AppDatabase.currentSchemaVersion,
      'settings': settings,
    };
    if (kind == CloudBackupKind.full) {
      progress('Creating verified SQLite snapshot', 0, 0);
      final snapshot = await local.createBackup(BackupKind.manual);
      // Bound memory before reading/base64 encoding; the codec enforces the
      // final JSON limit as well. External task-resource files are not bundled.
      if (snapshot.bytes > 50 * 1024 * 1024) {
        throw const CloudFailure(
          'Database exceeds the 50 MiB cloud snapshot limit. Use a local backup.',
          '数据库超过 50 MiB 的云快照限制，请使用本地备份。',
        );
      }
      final bytes = await snapshot.file.readAsBytes();
      manifest.addAll({
        'schema': snapshot.schemaVersion,
        'database': base64Encode(bytes),
        'databaseBytes': bytes.length,
        'databaseSha256': sha256.convert(bytes).toString(),
      });
    }
    progress('Encrypting with your recovery passphrase', 0, 0);
    final encrypted = await codec.encrypt(manifest, passphrase);
    if (provider.account?.id != accountId) {
      throw const CloudFailure('Google account changed. Try again.', 'Google 账号已更改，请重试。');
    }
    return provider.upload(encrypted, {
      'backupId': id,
      'kind': kind.name,
      'appVersion': appVersion,
      'schema': '${manifest['schema']}',
      'formatVersion': '1',
      'encryption': 'aes256gcm-v1',
    }, progress);
  }

  Future<CloudRestorePreview> preview(
    CloudObject object,
    String passphrase,
    CloudProgress progress,
  ) async {
    final bytes = await provider.download(object, progress);
    progress('Decrypting and validating backup', 0, 0);
    final manifest = await codec.decrypt(bytes, passphrase);
    if (manifest['id'] != object.properties['backupId'] ||
        manifest['kind'] != object.kind?.name ||
        manifest['appVersion'] != object.properties['appVersion'] ||
        '${manifest['schema']}' != object.properties['schema']) {
      throw const CloudFailure(
        'Backup manifest does not match the selected cloud object.',
        '备份清单与所选云备份不匹配。',
      );
    }
    if (manifest['kind'] == 'settings') {
      return CloudRestorePreview(manifest, null, null);
    }
    final schema = manifest['schema'] as int;
    if (schema < 1 || schema > AppDatabase.currentSchemaVersion) {
      throw const CloudFailure(
        'This database schema is not supported by this Todorbit version.',
        '当前版本的 Todorbit 不支持此数据库结构。',
      );
    }
    final directory = await Directory.systemTemp.createTemp(
      'todorbit-cloud-restore-',
    );
    try {
      final file = File(path.join(directory.path, 'snapshot.sqlite'));
      await file.writeAsBytes(
        base64Decode(manifest['database'] as String),
        flush: true,
      );
      final staged = await local.importSnapshot(
        file,
        appSchemaVersion: AppDatabase.currentSchemaVersion,
      );
      if (staged.schemaVersion != schema) {
        throw const CloudFailure('Backup schema differs from its manifest.', '备份数据库结构与清单不一致。');
      }
      final summary = await local.summarize(staged);
      // Do not keep a second in-memory base64 database after validation.
      manifest.remove('database');
      return CloudRestorePreview(manifest, staged, summary);
    } finally {
      await directory.delete(recursive: true);
    }
  }

  Future<void> scheduleRestore(CloudRestorePreview preview) async {
    final snapshot = preview.snapshot;
    if (snapshot == null) {
      throw const CloudFailure('Select a full database backup.', '请选择完整数据库备份。');
    }
    // Reuses all managed-file, digest, integrity and schema gates. Startup
    // creates Before Restore and closes native connections before applying.
    await local.scheduleRestore(
      snapshot,
      appSchemaVersion: AppDatabase.currentSchemaVersion,
      portableSettings: preview.manifest['settings'] as String,
    );
  }
}
