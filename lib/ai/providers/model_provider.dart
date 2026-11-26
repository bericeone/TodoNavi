import 'dart:convert';

enum ChatRole { system, user, assistant, tool }

/// A single function/tool call emitted by the model.
class ToolCall {
  const ToolCall({
    required this.id,
    required this.name,
    required this.argumentsJson,
  });

  final String id;
  final String name;
  final String argumentsJson;

  /// Parses [argumentsJson] as a JSON object; throws [FormatException] if invalid.
  Map<String, dynamic> decodeArguments() {
    final trimmed = argumentsJson.trim();
    if (trimmed.isEmpty) return const {};
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Tool call arguments must be a JSON object');
    }
    return decoded;
  }

  Map<String, Object?> toOpenAiJson() => {
    'id': id,
    'type': 'function',
    'function': {
      'name': name,
      'arguments': argumentsJson,
    },
  };
}

/// JSON-schema tool declaration sent to OpenAI-compatible Chat Completions.
class ToolDefinition {
  const ToolDefinition({
    required this.name,
    required this.description,
    required this.parametersSchema,
  });

  final String name;
  final String description;
  final Map<String, Object?> parametersSchema;

  Map<String, Object?> toOpenAiJson() => {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': parametersSchema,
    },
  };
}

/// Immutable conversation turn exchanged with [ModelProvider].
class ChatMessage {
  const ChatMessage({
    required this.role,
    this.content,
    this.reasoningContent,
    this.toolCalls = const [],
    this.toolCallId,
    this.name,
  });

  const ChatMessage.system(String text)
    : this(role: ChatRole.system, content: text);

  const ChatMessage.user(String text)
    : this(role: ChatRole.user, content: text);

  const ChatMessage.assistant({
    String? content,
    String? reasoningContent,
    List<ToolCall> toolCalls = const [],
  }) : this(
         role: ChatRole.assistant,
         content: content,
         reasoningContent: reasoningContent,
         toolCalls: toolCalls,
       );

  const ChatMessage.tool({
    required String toolCallId,
    required String content,
    String? name,
  }) : this(
         role: ChatRole.tool,
         toolCallId: toolCallId,
         content: content,
         name: name,
       );

  final ChatRole role;
  final String? content;
  final String? reasoningContent;
  final List<ToolCall> toolCalls;
  final String? toolCallId;
  final String? name;

  Map<String, Object?> toOpenAiJson() {
    final map = <String, Object?>{
      'role': role.name,
    };
    if (role == ChatRole.assistant && toolCalls.isNotEmpty) {
      map['content'] = content ?? '';
      map['tool_calls'] = [for (final call in toolCalls) call.toOpenAiJson()];
    } else {
      map['content'] = content ?? '';
    }
    if (role == ChatRole.tool && toolCallId != null) {
      map['tool_call_id'] = toolCallId;
    }
    if (name != null && name!.isNotEmpty) {
      map['name'] = name;
    }
    return map;
  }
}

/// Token consumption metrics, including DeepSeek prompt cache breakdown.
class ModelUsage {
  const ModelUsage({
    required this.promptTokens,
    required this.completionTokens,
    required this.totalTokens,
    this.promptCacheHitTokens,
    this.promptCacheMissTokens,
  });

  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  final int? promptCacheHitTokens;
  final int? promptCacheMissTokens;

  static ModelUsage? fromJson(Object? source) {
    if (source is! Map<String, dynamic>) return null;
    final prompt = source['prompt_tokens'];
    final completion = source['completion_tokens'];
    final total = source['total_tokens'];
    if (prompt is! int && completion is! int && total is! int) return null;
    final p = prompt is int ? prompt : 0;
    final c = completion is int ? completion : 0;
    final t = total is int ? total : p + c;
    int? cacheHit;
    if (source['prompt_cache_hit_tokens'] is int) {
      cacheHit = source['prompt_cache_hit_tokens'] as int;
    } else if (source['prompt_tokens_details'] is Map<String, dynamic> &&
        (source['prompt_tokens_details'] as Map<String, dynamic>)['cached_tokens']
            is int) {
      cacheHit =
          (source['prompt_tokens_details']
                  as Map<String, dynamic>)['cached_tokens']
              as int;
    }
    final cacheMiss = source['prompt_cache_miss_tokens'] is int
        ? source['prompt_cache_miss_tokens'] as int
        : (cacheHit != null ? (p - cacheHit).clamp(0, p) : null);
    return ModelUsage(
      promptTokens: p,
      completionTokens: c,
      totalTokens: t,
      promptCacheHitTokens: cacheHit,
      promptCacheMissTokens: cacheMiss,
    );
  }

  /// Rough CNY estimate for DeepSeek official pricing; returns null for unknown models.
  double? estimateDeepSeekCny(String model) {
    final lower = model.toLowerCase();
    final hit = promptCacheHitTokens ?? 0;
    final miss = promptCacheMissTokens ?? (promptTokens - hit).clamp(0, promptTokens);
    if (lower.contains('deepseek-reasoner')) {
      return (hit * 1.0 + miss * 4.0 + completionTokens * 16.0) / 1000000.0;
    }
    if (lower.contains('deepseek')) {
      return (hit * 0.5 + miss * 2.0 + completionTokens * 8.0) / 1000000.0;
    }
    return null;
  }

  ModelUsage operator +(ModelUsage other) => ModelUsage(
    promptTokens: promptTokens + other.promptTokens,
    completionTokens: completionTokens + other.completionTokens,
    totalTokens: totalTokens + other.totalTokens,
    promptCacheHitTokens:
        (promptCacheHitTokens == null && other.promptCacheHitTokens == null)
        ? null
        : (promptCacheHitTokens ?? 0) + (other.promptCacheHitTokens ?? 0),
    promptCacheMissTokens:
        (promptCacheMissTokens == null && other.promptCacheMissTokens == null)
        ? null
        : (promptCacheMissTokens ?? 0) + (other.promptCacheMissTokens ?? 0),
  );
}

class ModelResponse {
  const ModelResponse({
    required this.message,
    required this.finishReason,
    this.usage,
  });

  final ChatMessage message;
  final String finishReason;
  final ModelUsage? usage;
}

enum ModelErrorType {
  auth,
  rateLimit,
  server,
  timeout,
  network,
  invalidResponse,
  cancelled,
}

class ModelError implements Exception {
  const ModelError({
    required this.type,
    required this.message,
    required this.retryable,
    this.statusCode,
    this.retryAfter,
  });

  final ModelErrorType type;
  final String message;
  final bool retryable;
  final int? statusCode;
  final Duration? retryAfter;

  @override
  String toString() => 'ModelError(${type.name}): $message';
}

/// Cooperative cancellation token for in-flight HTTP/SSE model requests.
class ModelCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      listener();
    }
  }

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }
}

sealed class ModelStreamEvent {
  const ModelStreamEvent();
}

final class ModelTextDelta extends ModelStreamEvent {
  const ModelTextDelta(this.delta);
  final String delta;
}

/// Optional reasoning-chain delta (e.g. DeepSeek `deepseek-reasoner`).
final class ModelReasoningDelta extends ModelStreamEvent {
  const ModelReasoningDelta(this.delta);
  final String delta;
}

final class ModelToolCallsReady extends ModelStreamEvent {
  const ModelToolCallsReady(this.toolCalls);
  final List<ToolCall> toolCalls;
}

final class ModelStreamDone extends ModelStreamEvent {
  const ModelStreamDone(this.response);
  final ModelResponse response;
}

class ModelRequestConfig {
  const ModelRequestConfig({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.temperature,
    this.maxTokens,
    this.timeout = const Duration(seconds: 60),
    this.streamToolCalls = true,
  });

  final String baseUrl;
  final String apiKey;
  final String model;
  final double? temperature;
  final int? maxTokens;
  final Duration timeout;
  final bool streamToolCalls;
}

abstract class ModelProvider {
  Future<ModelResponse> complete({
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    ModelCancelToken? cancelToken,
  });

  Stream<ModelStreamEvent> stream({
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    ModelCancelToken? cancelToken,
  });
}
