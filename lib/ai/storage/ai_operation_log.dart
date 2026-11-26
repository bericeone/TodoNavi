import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../../data/profile_paths.dart';
import '../changes/change_draft.dart';

/// Per-item execution record stored in `<profile>/ai-operation-log.json`
/// (kept strictly separate from SQLite schema 22).
class AiAppliedItemRecord {
  const AiAppliedItemRecord({
    required this.itemId,
    required this.kind,
    required this.ok,
    this.errorMessage,
    this.createdId,
    this.targetId,
    this.targetType,
    this.beforeSnapshot = const {},
    this.afterUpdatedAtUtc,
  });

  final String itemId;
  final ChangeKind kind;
  final bool ok;
  final String? errorMessage;
  final String? createdId;
  final String? targetId;
  final String? targetType;
  final Map<String, Object?> beforeSnapshot;
  final String? afterUpdatedAtUtc;

  Map<String, Object?> toJson() => {
    'itemId': itemId,
    'kind': kind.name,
    'ok': ok,
    'errorMessage': errorMessage,
    'createdId': createdId,
    'targetId': targetId,
    'targetType': targetType,
    'beforeSnapshot': beforeSnapshot,
    'afterUpdatedAtUtc': afterUpdatedAtUtc,
  };

  factory AiAppliedItemRecord.fromJson(Map<String, dynamic> json) =>
      AiAppliedItemRecord(
        itemId: json['itemId'] as String,
        kind: ChangeKind.values.byName(json['kind'] as String),
        ok: json['ok'] == true,
        errorMessage: json['errorMessage'] as String?,
        createdId: json['createdId'] as String?,
        targetId: json['targetId'] as String?,
        targetType: json['targetType'] as String?,
        beforeSnapshot: Map<String, Object?>.from(
          (json['beforeSnapshot'] as Map?) ?? const <String, Object?>{},
        ),
        afterUpdatedAtUtc: json['afterUpdatedAtUtc'] as String?,
      );
}

/// Logged record of a user-confirmed [ChangeDraft] execution.
class AiOperationLogEntry {
  const AiOperationLogEntry({
    required this.draftId,
    required this.contentHash,
    required this.appliedAtUtc,
    required this.items,
    this.undone = false,
    this.undoneAtUtc,
  });

  final String draftId;
  final String contentHash;
  final String appliedAtUtc;
  final List<AiAppliedItemRecord> items;
  final bool undone;
  final String? undoneAtUtc;

  AiOperationLogEntry copyWith({bool? undone, String? undoneAtUtc}) =>
      AiOperationLogEntry(
        draftId: draftId,
        contentHash: contentHash,
        appliedAtUtc: appliedAtUtc,
        items: items,
        undone: undone ?? this.undone,
        undoneAtUtc: undoneAtUtc ?? this.undoneAtUtc,
      );

  Map<String, Object?> toJson() => {
    'draftId': draftId,
    'contentHash': contentHash,
    'appliedAtUtc': appliedAtUtc,
    'items': [for (final item in items) item.toJson()],
    'undone': undone,
    'undoneAtUtc': undoneAtUtc,
  };

  factory AiOperationLogEntry.fromJson(Map<String, dynamic> json) =>
      AiOperationLogEntry(
        draftId: json['draftId'] as String,
        contentHash: json['contentHash'] as String,
        appliedAtUtc: json['appliedAtUtc'] as String,
        items: [
          for (final raw in (json['items'] as List? ?? const []))
            AiAppliedItemRecord.fromJson(Map<String, dynamic>.from(raw as Map)),
        ],
        undone: json['undone'] == true,
        undoneAtUtc: json['undoneAtUtc'] as String?,
      );
}

/// Atomic profile-scoped operation log providing idempotency & undo snapshots.
///
/// Never stores API keys or Authorization headers.
class AiOperationLog {
  AiOperationLog(this.file, {this.maxEntries = 200});

  final File file;
  final int maxEntries;

  static const int currentVersion = 1;

  factory AiOperationLog.forActiveProfile() => AiOperationLog(
    File(
      path.join(ProfilePaths.activeDirectory().path, 'ai-operation-log.json'),
    ),
  );

  List<AiOperationLogEntry> loadAll() {
    if (!file.existsSync()) return const [];
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map<String, dynamic> ||
          decoded['version'] != currentVersion ||
          decoded['entries'] is! List) {
        return const [];
      }
      return [
        for (final raw in decoded['entries'] as List)
          if (raw is Map)
            AiOperationLogEntry.fromJson(Map<String, dynamic>.from(raw)),
      ];
    } on FormatException {
      return const [];
    }
  }

  bool hasAppliedDraft(String draftId) =>
      loadAll().any((entry) => entry.draftId == draftId);

  AiOperationLogEntry? findByDraftId(String draftId) {
    for (final entry in loadAll()) {
      if (entry.draftId == draftId) return entry;
    }
    return null;
  }

  void append(AiOperationLogEntry entry) {
    final entries = List<AiOperationLogEntry>.of(loadAll())..add(entry);
    final trimmed = entries.length > maxEntries
        ? entries.sublist(entries.length - maxEntries)
        : entries;
    _writeAll(trimmed);
  }

  void markUndone(String draftId, {DateTime? now}) {
    final entries = loadAll();
    final updated = [
      for (final entry in entries)
        if (entry.draftId == draftId)
          entry.copyWith(
            undone: true,
            undoneAtUtc: (now ?? DateTime.now()).toUtc().toIso8601String(),
          )
        else
          entry,
    ];
    _writeAll(updated);
  }

  void _writeAll(List<AiOperationLogEntry> entries) {
    file.parent.createSync(recursive: true);
    final temporary = File('${file.path}.tmp');
    temporary.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        'version': currentVersion,
        'entries': [for (final e in entries) e.toJson()],
      }),
      flush: true,
    );
    temporary.renameSync(file.path);
  }
}
