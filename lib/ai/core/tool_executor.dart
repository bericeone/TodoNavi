import 'dart:convert';

import '../providers/model_provider.dart';
import 'permission_policy.dart';
import 'tool_registry.dart';

/// Structured outcome of executing a single [ToolCall].
class ToolExecutionResult {
  const ToolExecutionResult({
    required this.toolName,
    required this.ok,
    required this.jsonContent,
    this.errorCode,
    this.truncated = false,
  });

  final String toolName;
  final bool ok;
  final String jsonContent;
  final String? errorCode;
  final bool truncated;
}

/// Validates tool arguments, checks [PermissionPolicy], executes handlers,
/// and enforces structured JSON envelope and payload size limits.
class ToolExecutor {
  const ToolExecutor({
    required this.registry,
    this.policy = const PermissionPolicy(),
    this.maxChars = 8000,
    this.maxListItems = 50,
  });

  final ToolRegistry registry;
  final PermissionPolicy policy;
  final int maxChars;
  final int maxListItems;

  static final RegExp _datePattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');
  static final RegExp _dateTimeOffsetPattern = RegExp(
    r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:\d{2})$',
  );

  Future<ToolExecutionResult> execute({
    required ToolCall call,
    required PermissionContext permissionContext,
    required ToolInvocationContext invocationContext,
  }) async {
    final runDecision = policy.checkRunAllowed(permissionContext);
    if (!runDecision.allowed) {
      return _errorResult(
        call.name,
        runDecision.code ?? 'permission_denied',
        runDecision.reason ?? 'Tool execution is not permitted.',
      );
    }

    final tool = registry.lookup(call.name);
    if (tool == null) {
      return _errorResult(
        call.name,
        'unknown_tool',
        'Tool "${call.name}" does not exist.',
      );
    }

    final decision = policy.checkTool(tool.permission, permissionContext);
    if (!decision.allowed) {
      return _errorResult(
        call.name,
        decision.code ?? 'permission_denied',
        decision.reason ?? 'Tool "${call.name}" is not permitted.',
      );
    }

    final Map<String, dynamic> args;
    try {
      args = call.decodeArguments();
    } on FormatException catch (error) {
      return _errorResult(
        call.name,
        'invalid_arguments',
        'Arguments must be valid JSON object: ${error.message}',
      );
    }

    final schemaError = validateSchema(
      args,
      tool.definition.parametersSchema,
      path: r'$',
    );
    if (schemaError != null) {
      return _errorResult(call.name, 'invalid_arguments', schemaError);
    }

    final ToolHandlerOutput output;
    try {
      output = await tool.handler(args, invocationContext);
    } catch (error) {
      return _errorResult(
        call.name,
        'tool_execution_error',
        'Tool "${call.name}" failed: ${_sanitizeErrorMessage(error.toString())}',
      );
    }

    if (!output.ok) {
      return _errorResult(
        call.name,
        output.errorCode ?? 'tool_error',
        output.errorMessage ?? 'Tool returned an error.',
      );
    }

    final capped = _capLists(output.data, maxListItems);
    final truncatedByItems = capped.truncated;
    var truncated = output.truncated || truncatedByItems;

    final envelope = <String, Object?>{
      'ok': true,
      'data': capped.value,
      'truncated': truncated,
      if (output.nextCursor != null) 'nextCursor': output.nextCursor,
    };

    var encoded = jsonEncode(envelope);
    if (encoded.length > maxChars) {
      truncated = true;
      encoded = _truncateEnvelope(
        data: capped.value,
        nextCursor: output.nextCursor,
        maxChars: maxChars,
      );
    }

    return ToolExecutionResult(
      toolName: call.name,
      ok: true,
      jsonContent: encoded,
      truncated: truncated,
    );
  }

  /// Lightweight JSON Schema validator covering the subset used by AI tools:
  /// `type`, `required`, `properties`, `additionalProperties`, `enum`,
  /// `format` (`date`, `date-time`), `maxLength`, `minLength`, `minimum`,
  /// `maximum`, `items`, `maxItems`.
  static String? validateSchema(
    Object? value,
    Map<String, Object?> schema, {
    required String path,
  }) {
    final type = schema['type'];
    if (type is String) {
      if (!_matchesType(value, type)) {
        return 'Field $path must have type "$type".';
      }
    }

    final enumValues = schema['enum'];
    if (enumValues is List && !enumValues.contains(value)) {
      return 'Field $path must be one of ${enumValues.join(', ')}.';
    }

    if (value is String) {
      final minLength = schema['minLength'];
      if (minLength is int && value.length < minLength) {
        return 'Field $path length must be >= $minLength.';
      }
      final maxLength = schema['maxLength'];
      if (maxLength is int && value.length > maxLength) {
        return 'Field $path length must be <= $maxLength.';
      }
      final format = schema['format'];
      if (format == 'date' && !_isValidLocalDate(value)) {
        return 'Field $path must be a valid YYYY-MM-DD date.';
      }
      if (format == 'date-time' && !_isValidOffsetDateTime(value)) {
        return 'Field $path must be an ISO-8601 date-time with timezone offset.';
      }
    }

    if (value is num) {
      final minimum = schema['minimum'];
      if (minimum is num && value < minimum) {
        return 'Field $path must be >= $minimum.';
      }
      final maximum = schema['maximum'];
      if (maximum is num && value > maximum) {
        return 'Field $path must be <= $maximum.';
      }
    }

    if (value is List) {
      final maxItems = schema['maxItems'];
      if (maxItems is int && value.length > maxItems) {
        return 'Field $path must contain at most $maxItems items.';
      }
      final itemSchema = schema['items'];
      if (itemSchema is Map<String, Object?>) {
        for (var i = 0; i < value.length; i++) {
          final err = validateSchema(value[i], itemSchema, path: '$path[$i]');
          if (err != null) return err;
        }
      }
    }

    if (value is Map) {
      final required = schema['required'];
      if (required is List) {
        for (final key in required) {
          if (key is String && !value.containsKey(key)) {
            return 'Missing required field "$key" at $path.';
          }
        }
      }
      final properties = schema['properties'];
      final additionalProperties = schema['additionalProperties'];
      if (properties is Map<String, Object?>) {
        for (final entry in value.entries) {
          final key = entry.key.toString();
          final propSchema = properties[key];
          if (propSchema is Map<String, Object?>) {
            final err = validateSchema(
              entry.value,
              propSchema,
              path: '$path.$key',
            );
            if (err != null) return err;
          } else if (additionalProperties == false) {
            return 'Unexpected field "$key" at $path.';
          }
        }
      }
    }

    return null;
  }

  static bool _matchesType(Object? value, String type) => switch (type) {
    'object' => value is Map,
    'array' => value is List,
    'string' => value is String,
    'integer' => value is int,
    'number' => value is num,
    'boolean' => value is bool,
    'null' => value == null,
    _ => true,
  };

  static bool _isValidLocalDate(String value) {
    final match = _datePattern.firstMatch(value);
    if (match == null) return false;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    if (month < 1 || month > 12 || day < 1 || day > 31) return false;
    final parsed = DateTime(year, month, day);
    return parsed.year == year && parsed.month == month && parsed.day == day;
  }

  static bool _isValidOffsetDateTime(String value) {
    if (!_dateTimeOffsetPattern.hasMatch(value)) return false;
    return DateTime.tryParse(value) != null;
  }

  ToolExecutionResult _errorResult(
    String toolName,
    String code,
    String message,
  ) => ToolExecutionResult(
    toolName: toolName,
    ok: false,
    errorCode: code,
    jsonContent: jsonEncode({
      'ok': false,
      'error': {'code': code, 'message': message},
    }),
  );

  static ({Object? value, bool truncated}) _capLists(
    Object? value,
    int maxItems,
  ) {
    if (value is List) {
      var truncated = value.length > maxItems;
      final kept = value.take(maxItems).toList();
      final mapped = <Object?>[];
      for (final item in kept) {
        final child = _capLists(item, maxItems);
        if (child.truncated) truncated = true;
        mapped.add(child.value);
      }
      return (value: mapped, truncated: truncated);
    }
    if (value is Map) {
      var truncated = false;
      final out = <String, Object?>{};
      for (final entry in value.entries) {
        final child = _capLists(entry.value, maxItems);
        if (child.truncated) truncated = true;
        out[entry.key.toString()] = child.value;
      }
      return (value: out, truncated: truncated);
    }
    return (value: value, truncated: false);
  }

  static String _truncateEnvelope({
    required Object? data,
    required String? nextCursor,
    required int maxChars,
  }) {
    // Try shrinking top-level lists inside a map first to preserve structured JSON.
    if (data is Map) {
      final copy = <String, Object?>{
        for (final e in data.entries) e.key.toString(): e.value,
      };
      for (final key in copy.keys.toList()) {
        final v = copy[key];
        if (v is List && v.isNotEmpty) {
          var low = 0;
          var high = v.length;
          while (low < high) {
            final mid = (low + high + 1) >> 1;
            copy[key] = v.take(mid).toList();
            final candidate = jsonEncode({
              'ok': true,
              'data': copy,
              'truncated': true,
              'nextCursor': ?nextCursor,
            });
            if (candidate.length <= maxChars) {
              low = mid;
            } else {
              high = mid - 1;
            }
          }
          copy[key] = v.take(low).toList();
          final candidate = jsonEncode({
            'ok': true,
            'data': copy,
            'truncated': true,
            'nextCursor': ?nextCursor,
          });
          if (candidate.length <= maxChars) return candidate;
        }
      }
    }

    // Fallback: return a safe compact JSON preview within maxChars.
    final previewBudget = (maxChars - 160).clamp(64, maxChars);
    final raw = jsonEncode(data);
    final snippet = raw.length > previewBudget
        ? '${raw.substring(0, previewBudget)}...'
        : raw;
    return jsonEncode({
      'ok': true,
      'data': {'preview': snippet},
      'truncated': true,
      'nextCursor': ?nextCursor,
    });
  }

  static String _sanitizeErrorMessage(String raw) => raw
      .replaceAll(
        RegExp(r'Bearer\s+\S+', caseSensitive: false),
        'Bearer [REDACTED]',
      )
      .replaceAll(RegExp(r'sk-[A-Za-z0-9_-]{8,}'), '[REDACTED]');
}
