import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

/// Supported write-intent operations that can be accumulated into a [ChangeDraft].
enum ChangeKind {
  createTask,
  updateTask,
  setTaskComplete,
  createEvent,
  scheduleSession,
  moveToTrash,
  createHabit,
  updateHabit,
  archiveHabit,
}

/// A single immutable proposed mutation rendered by UI code (never by model prose).
class ChangeItem {
  const ChangeItem({
    required this.id,
    required this.kind,
    required this.title,
    this.targetId,
    this.targetType,
    this.targetUpdatedAt,
    this.before = const {},
    this.after = const {},
    this.warnings = const [],
    this.conflicts = const [],
    this.tempRef,
    this.highRisk = false,
  });

  final String id;
  final ChangeKind kind;
  final String title;
  final String? targetId;
  final String? targetType;
  final String? targetUpdatedAt;
  final Map<String, Object?> before;
  final Map<String, Object?> after;
  final List<String> warnings;
  final List<String> conflicts;
  final String? tempRef;
  final bool highRisk;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'title': title,
    'targetId': targetId,
    'targetType': targetType,
    'targetUpdatedAt': targetUpdatedAt,
    'before': before,
    'after': after,
    'warnings': warnings,
    'conflicts': conflicts,
    'tempRef': tempRef,
    'highRisk': highRisk,
  };

  factory ChangeItem.fromJson(Map<String, dynamic> json) => ChangeItem(
    id: json['id'] as String,
    kind: ChangeKind.values.byName(json['kind'] as String),
    title: json['title'] as String,
    targetId: json['targetId'] as String?,
    targetType: json['targetType'] as String?,
    targetUpdatedAt: json['targetUpdatedAt'] as String?,
    before: Map<String, Object?>.from(
      (json['before'] as Map?) ?? const <String, Object?>{},
    ),
    after: Map<String, Object?>.from(
      (json['after'] as Map?) ?? const <String, Object?>{},
    ),
    warnings: List<String>.from((json['warnings'] as List?) ?? const []),
    conflicts: List<String>.from((json['conflicts'] as List?) ?? const []),
    tempRef: json['tempRef'] as String?,
    highRisk: json['highRisk'] == true,
  );
}

/// Immutable batch of proposed changes bound to [id] and SHA-256 [contentHash].
class ChangeDraft {
  ChangeDraft({
    required this.id,
    required this.runId,
    required List<ChangeItem> items,
    required this.createdAt,
  }) : items = List<ChangeItem>.unmodifiable(items),
       contentHash = computeHashFor(id, items);

  final String id;
  final String runId;
  final List<ChangeItem> items;
  final DateTime createdAt;
  final String contentHash;

  bool get isEmpty => items.isEmpty;
  bool get hasHighRisk => items.any((item) => item.highRisk);

  /// Recomputes the canonical SHA-256 content hash for verification before apply.
  String computeHash() => computeHashFor(id, items);

  /// Returns a derived [ChangeDraft] keeping only items whose IDs are in [selectedIds],
  /// with a recomputed [contentHash].
  ChangeDraft withSelectedIds(Set<String> selectedIds) => ChangeDraft(
    id: id,
    runId: runId,
    items: [
      for (final item in items)
        if (selectedIds.contains(item.id)) item,
    ],
    createdAt: createdAt,
  );

  static String computeHashFor(String draftId, List<ChangeItem> items) {
    final canonical = jsonEncode({
      'id': draftId,
      'items': [for (final item in items) _canonicalize(item.toJson())],
    });
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  static Object? _canonicalize(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      return {for (final key in keys) key: _canonicalize(value[key])};
    }
    if (value is List) {
      return [for (final item in value) _canonicalize(item)];
    }
    return value;
  }
}

/// Per-run mutable collector used ONLY while [AgentLoop] is executing draft tools.
///
/// Once the run finishes, [freeze] produces an immutable [ChangeDraft] and
/// prevents further mutations.
class ChangeDraftBuilder {
  ChangeDraftBuilder({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final List<ChangeItem> _items = [];
  bool _frozen = false;

  static const Uuid _uuid = Uuid();

  bool get isEmpty => _items.isEmpty;
  int get length => _items.length;
  List<ChangeItem> get items => List<ChangeItem>.unmodifiable(_items);

  /// Appends a new item and returns its assigned `draft_item_id` (e.g. `d1`).
  ChangeItem add({
    required ChangeKind kind,
    required String title,
    String? targetId,
    String? targetType,
    String? targetUpdatedAt,
    Map<String, Object?> before = const {},
    Map<String, Object?> after = const {},
    List<String> warnings = const [],
    List<String> conflicts = const [],
    bool assignTempRef = false,
    bool highRisk = false,
  }) {
    if (_frozen) {
      throw StateError('Cannot append items to a frozen ChangeDraftBuilder.');
    }
    final id = 'd${_items.length + 1}';
    final item = ChangeItem(
      id: id,
      kind: kind,
      title: title,
      targetId: targetId,
      targetType: targetType,
      targetUpdatedAt: targetUpdatedAt,
      before: Map<String, Object?>.unmodifiable(before),
      after: Map<String, Object?>.unmodifiable(after),
      warnings: List<String>.unmodifiable(warnings),
      conflicts: List<String>.unmodifiable(conflicts),
      tempRef: assignTempRef ? '\$$id' : null,
      highRisk: highRisk,
    );
    _items.add(item);
    return item;
  }

  /// Freezes accumulated items into an immutable [ChangeDraft].
  ChangeDraft freeze({required String runId, String? draftId}) {
    _frozen = true;
    return ChangeDraft(
      id: draftId ?? _uuid.v4(),
      runId: runId,
      items: _items,
      createdAt: _clock().toUtc(),
    );
  }
}
