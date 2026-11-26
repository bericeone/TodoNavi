import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'model_provider.dart';
import 'sse_parser.dart';

/// OpenAI-compatible Chat Completions provider tuned for DeepSeek (`deepseek-chat`,
/// `deepseek-reasoner`), Qwen, Moonshot, OpenRouter, and local Ollama (`/v1`).
class OpenAiCompatibleProvider implements ModelProvider {
  OpenAiCompatibleProvider({
    required this.config,
    http.Client? client,
    this.sseParser = const SseParser(),
    this.retryDelay = const Duration(milliseconds: 400),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  final ModelRequestConfig config;
  final http.Client _client;
  final bool _ownsClient;
  final SseParser sseParser;
  final Duration retryDelay;

  /// Validates and normalizes [baseUrl] to the `/chat/completions` endpoint.
  ///
  /// Security rule (§6): only `https://` URLs are allowed, except `http://`
  /// targeting loopback hosts (`localhost`, `127.0.0.1`, `::1`) for local Ollama.
  static Uri normalizeEndpoint(String baseUrl) {
    final trimmed = baseUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const ModelError(
        type: ModelErrorType.invalidResponse,
        message: 'Invalid Base URL. Use an https:// endpoint or http://localhost.',
        retryable: false,
      );
    }
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final isLoopback = host == 'localhost' || host == '127.0.0.1' || host == '::1';
    if (scheme != 'https' && !(scheme == 'http' && isLoopback)) {
      throw const ModelError(
        type: ModelErrorType.invalidResponse,
        message: 'Only HTTPS endpoints are permitted (HTTP is restricted to localhost).',
        retryable: false,
      );
    }
    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    if (path.endsWith('/chat/completions')) {
      return uri.replace(path: path);
    }
    if (path.isEmpty) {
      return uri.replace(path: '/v1/chat/completions');
    }
    return uri.replace(path: '$path/chat/completions');
  }

  /// Strips the configured API key if a low-level error message ever echoed it.
  String _sanitize(String raw) {
    final key = config.apiKey.trim();
    if (key.isEmpty) return raw;
    return raw.replaceAll(key, '[REDACTED]');
  }

  Map<String, String> _headers() => {
    HttpHeaders.contentTypeHeader: 'application/json; charset=utf-8',
    HttpHeaders.acceptHeader: 'application/json, text/event-stream',
    if (config.apiKey.trim().isNotEmpty)
      HttpHeaders.authorizationHeader: 'Bearer ${config.apiKey.trim()}',
  };

  Map<String, Object?> _buildBody({
    required List<ChatMessage> messages,
    required List<ToolDefinition> tools,
    required bool stream,
  }) {
    final body = <String, Object?>{
      'model': config.model.trim(),
      'messages': [for (final message in messages) message.toOpenAiJson()],
      'stream': stream,
    };
    if (stream) {
      body['stream_options'] = const {'include_usage': true};
    }
    if (config.temperature != null) {
      body['temperature'] = config.temperature;
    }
    if (config.maxTokens != null) {
      body['max_tokens'] = config.maxTokens;
    }
    if (tools.isNotEmpty) {
      body['tools'] = [for (final tool in tools) tool.toOpenAiJson()];
      body['tool_choice'] = 'auto';
    }
    return body;
  }

  @override
  Future<ModelResponse> complete({
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    ModelCancelToken? cancelToken,
  }) async {
    final endpoint = normalizeEndpoint(config.baseUrl);
    var attempt = 0;
    while (true) {
      if (cancelToken?.isCancelled == true) {
        throw const ModelError(
          type: ModelErrorType.cancelled,
          message: 'Request cancelled.',
          retryable: false,
        );
      }
      try {
        return await _completeOnce(
          endpoint: endpoint,
          messages: messages,
          tools: tools,
          cancelToken: cancelToken,
        );
      } on ModelError catch (error) {
        if (attempt == 0 &&
            error.retryable &&
            cancelToken?.isCancelled != true) {
          attempt++;
          final delay = error.retryAfter != null &&
                  error.retryAfter! <= const Duration(seconds: 3)
              ? error.retryAfter!
              : retryDelay;
          await Future<void>.delayed(delay);
          continue;
        }
        rethrow;
      }
    }
  }

  Future<ModelResponse> _completeOnce({
    required Uri endpoint,
    required List<ChatMessage> messages,
    required List<ToolDefinition> tools,
    ModelCancelToken? cancelToken,
  }) async {
    final completer = Completer<http.Response>();
    void onCancel() {
      if (!completer.isCompleted) {
        completer.completeError(
          const ModelError(
            type: ModelErrorType.cancelled,
            message: 'Request cancelled.',
            retryable: false,
          ),
        );
      }
    }

    cancelToken?.addListener(onCancel);
    try {
      final requestFuture = _client
          .post(
            endpoint,
            headers: _headers(),
            body: jsonEncode(
              _buildBody(messages: messages, tools: tools, stream: false),
            ),
          )
          .timeout(config.timeout);

      requestFuture.then(
        (response) {
          if (!completer.isCompleted) completer.complete(response);
        },
        onError: (Object error, StackTrace stack) {
          if (!completer.isCompleted) completer.completeError(error, stack);
        },
      );

      final response = await completer.future;
      if (cancelToken?.isCancelled == true) {
        throw const ModelError(
          type: ModelErrorType.cancelled,
          message: 'Request cancelled.',
          retryable: false,
        );
      }
      if (response.statusCode != 200) {
        throw _httpError(response.statusCode, response.headers, response.body);
      }
      return _parseCompletionJson(response.body);
    } on ModelError {
      rethrow;
    } on TimeoutException {
      throw const ModelError(
        type: ModelErrorType.timeout,
        message: 'Model request timed out.',
        retryable: true,
      );
    } on SocketException catch (error) {
      throw ModelError(
        type: ModelErrorType.network,
        message: _sanitize('Network error: ${error.message}'),
        retryable: true,
      );
    } on http.ClientException catch (error) {
      throw ModelError(
        type: ModelErrorType.network,
        message: _sanitize('HTTP client error: ${error.message}'),
        retryable: true,
      );
    } finally {
      cancelToken?.removeListener(onCancel);
    }
  }

  @override
  Stream<ModelStreamEvent> stream({
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    ModelCancelToken? cancelToken,
  }) async* {
    if (cancelToken?.isCancelled == true) {
      throw const ModelError(
        type: ModelErrorType.cancelled,
        message: 'Request cancelled.',
        retryable: false,
      );
    }

    // Fallback to non-streaming when provider does not support streamed tool calls.
    if (tools.isNotEmpty && !config.streamToolCalls) {
      final response = await complete(
        messages: messages,
        tools: tools,
        cancelToken: cancelToken,
      );
      final reasoning = response.message.reasoningContent;
      if (reasoning != null && reasoning.isNotEmpty) {
        yield ModelReasoningDelta(reasoning);
      }
      final content = response.message.content;
      if (content != null && content.isNotEmpty) {
        yield ModelTextDelta(content);
      }
      if (response.message.toolCalls.isNotEmpty) {
        yield ModelToolCallsReady(response.message.toolCalls);
      }
      yield ModelStreamDone(response);
      return;
    }

    final endpoint = normalizeEndpoint(config.baseUrl);
    final request = http.Request('POST', endpoint)
      ..headers.addAll(_headers())
      ..body = jsonEncode(
        _buildBody(messages: messages, tools: tools, stream: true),
      );

    final http.StreamedResponse streamed;
    try {
      streamed = await _client.send(request).timeout(config.timeout);
    } on TimeoutException {
      throw const ModelError(
        type: ModelErrorType.timeout,
        message: 'Model stream request timed out.',
        retryable: true,
      );
    } on SocketException catch (error) {
      throw ModelError(
        type: ModelErrorType.network,
        message: _sanitize('Network error: ${error.message}'),
        retryable: true,
      );
    } on http.ClientException catch (error) {
      throw ModelError(
        type: ModelErrorType.network,
        message: _sanitize('HTTP client error: ${error.message}'),
        retryable: true,
      );
    }

    if (streamed.statusCode != 200) {
      final body = await streamed.stream.bytesToString();
      throw _httpError(streamed.statusCode, streamed.headers, body);
    }

    final controller = StreamController<ModelStreamEvent>();
    StreamSubscription<SseEvent>? subscription;
    var subscriptionCancelled = false;
    final contentBuffer = StringBuffer();
    final reasoningBuffer = StringBuffer();
    final toolBuffers = <int, _ToolCallAccumulator>{};
    var finishReason = 'stop';
    ModelUsage? usage;
    var receivedDone = false;

    void cancelUpstream() {
      if (subscriptionCancelled) return;
      subscriptionCancelled = true;
      final sub = subscription;
      if (sub != null) {
        unawaited(sub.cancel());
      }
    }

    controller.onCancel = cancelUpstream;

    void abortWith(ModelError error) {
      cancelUpstream();
      if (!controller.isClosed) {
        controller.addError(error);
        unawaited(controller.close());
      }
    }

    void onCancel() {
      abortWith(
        const ModelError(
          type: ModelErrorType.cancelled,
          message: 'Stream cancelled.',
          retryable: false,
        ),
      );
    }

    cancelToken?.addListener(onCancel);

    void finishStream() {
      if (controller.isClosed) return;
      final orderedIndices = toolBuffers.keys.toList()..sort();
      final assembledCalls = <ToolCall>[];
      for (final index in orderedIndices) {
        final acc = toolBuffers[index]!;
        final args = acc.arguments.toString().trim();
        final normalizedArgs = args.isEmpty ? '{}' : args;
        try {
          final parsed = jsonDecode(normalizedArgs);
          if (parsed is! Map<String, dynamic>) {
            throw const FormatException('Tool arguments must be a JSON object');
          }
        } on FormatException {
          abortWith(
            ModelError(
              type: ModelErrorType.invalidResponse,
              message:
                  'Model returned invalid JSON arguments for tool "${acc.name}".',
              retryable: false,
            ),
          );
          return;
        }
        if (acc.name.isEmpty) {
          abortWith(
            const ModelError(
              type: ModelErrorType.invalidResponse,
              message: 'Model returned a tool call without a function name.',
              retryable: false,
            ),
          );
          return;
        }
        assembledCalls.add(
          ToolCall(
            id: acc.id.isEmpty ? 'call_$index' : acc.id,
            name: acc.name,
            argumentsJson: normalizedArgs,
          ),
        );
      }

      if (assembledCalls.isNotEmpty) {
        controller.add(ModelToolCallsReady(assembledCalls));
      }
      controller.add(
        ModelStreamDone(
          ModelResponse(
            message: ChatMessage.assistant(
              content: contentBuffer.isEmpty ? null : contentBuffer.toString(),
              reasoningContent: reasoningBuffer.isEmpty
                  ? null
                  : reasoningBuffer.toString(),
              toolCalls: assembledCalls,
            ),
            finishReason: finishReason,
            usage: usage,
          ),
        ),
      );
      controller.close();
    }

    subscription = sseParser
        .parse(streamed.stream.timeout(config.timeout))
        .listen(
          (event) {
            if (cancelToken?.isCancelled == true) {
              onCancel();
              return;
            }
            if (event.isDone) {
              receivedDone = true;
              finishStream();
              return;
            }
            final Object? decoded;
            try {
              decoded = jsonDecode(event.data);
            } on FormatException {
              abortWith(
                const ModelError(
                  type: ModelErrorType.invalidResponse,
                  message: 'Model stream emitted malformed JSON chunk.',
                  retryable: false,
                ),
              );
              return;
            }
            if (decoded is! Map<String, dynamic>) {
              abortWith(
                const ModelError(
                  type: ModelErrorType.invalidResponse,
                  message: 'Model stream chunk must be a JSON object.',
                  retryable: false,
                ),
              );
              return;
            }
            if (decoded['error'] is Map<String, dynamic>) {
              final err = decoded['error'] as Map<String, dynamic>;
              abortWith(
                ModelError(
                  type: ModelErrorType.server,
                  message: _sanitize(
                    err['message']?.toString() ?? 'Provider stream error.',
                  ),
                  retryable: true,
                ),
              );
              return;
            }
            final chunkUsage = ModelUsage.fromJson(decoded['usage']);
            if (chunkUsage != null) usage = chunkUsage;

            final choices = decoded['choices'];
            if (choices is! List || choices.isEmpty) return;
            final first = choices.first;
            if (first is! Map<String, dynamic>) return;
            if (first['finish_reason'] is String) {
              finishReason = first['finish_reason'] as String;
            }
            final delta = first['delta'];
            if (delta is! Map<String, dynamic>) return;

            final reasoning = delta['reasoning_content'];
            if (reasoning is String && reasoning.isNotEmpty) {
              reasoningBuffer.write(reasoning);
              controller.add(ModelReasoningDelta(reasoning));
            }
            final content = delta['content'];
            if (content is String && content.isNotEmpty) {
              contentBuffer.write(content);
              controller.add(ModelTextDelta(content));
            }
            final deltaCalls = delta['tool_calls'];
            if (deltaCalls is List) {
              for (final rawCall in deltaCalls) {
                if (rawCall is! Map<String, dynamic>) continue;
                final index = rawCall['index'] is int
                    ? rawCall['index'] as int
                    : 0;
                final acc = toolBuffers.putIfAbsent(
                  index,
                  () => _ToolCallAccumulator(),
                );
                if (rawCall['id'] is String && (rawCall['id'] as String).isNotEmpty) {
                  acc.id = rawCall['id'] as String;
                }
                final fn = rawCall['function'];
                if (fn is Map<String, dynamic>) {
                  if (fn['name'] is String && (fn['name'] as String).isNotEmpty) {
                    acc.name = fn['name'] as String;
                  }
                  if (fn['arguments'] is String) {
                    acc.arguments.write(fn['arguments'] as String);
                  }
                }
              }
            }
          },
          onError: (Object error, StackTrace _) {
            if (error is ModelError) {
              abortWith(error);
            } else if (error is TimeoutException) {
              abortWith(
                const ModelError(
                  type: ModelErrorType.timeout,
                  message: 'Model stream timed out while reading chunks.',
                  retryable: true,
                ),
              );
            } else {
              abortWith(
                ModelError(
                  type: ModelErrorType.network,
                  message: _sanitize('Stream interrupted: $error'),
                  retryable: true,
                ),
              );
            }
          },
          onDone: () {
            if (!receivedDone && !controller.isClosed) {
              if (contentBuffer.isEmpty &&
                  reasoningBuffer.isEmpty &&
                  toolBuffers.isEmpty) {
                abortWith(
                  const ModelError(
                    type: ModelErrorType.network,
                    message: 'Model stream closed unexpectedly without content.',
                    retryable: true,
                  ),
                );
              } else {
                finishStream();
              }
            }
          },
          cancelOnError: true,
        );

    try {
      yield* controller.stream;
    } finally {
      cancelToken?.removeListener(onCancel);
      cancelUpstream();
    }
  }

  ModelResponse _parseCompletionJson(String rawBody) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawBody);
    } on FormatException {
      throw const ModelError(
        type: ModelErrorType.invalidResponse,
        message: 'Model returned malformed JSON.',
        retryable: false,
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const ModelError(
        type: ModelErrorType.invalidResponse,
        message: 'Model response must be a JSON object.',
        retryable: false,
      );
    }
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty || choices.first is! Map<String, dynamic>) {
      throw const ModelError(
        type: ModelErrorType.invalidResponse,
        message: 'Model response is missing choices.',
        retryable: false,
      );
    }
    final first = choices.first as Map<String, dynamic>;
    final rawMessage = first['message'];
    if (rawMessage is! Map<String, dynamic>) {
      throw const ModelError(
        type: ModelErrorType.invalidResponse,
        message: 'Model response choice is missing message.',
        retryable: false,
      );
    }
    final content = rawMessage['content'] is String
        ? rawMessage['content'] as String
        : null;
    final reasoning = rawMessage['reasoning_content'] is String
        ? rawMessage['reasoning_content'] as String
        : null;
    final toolCalls = <ToolCall>[];
    final rawToolCalls = rawMessage['tool_calls'];
    if (rawToolCalls is List) {
      for (var i = 0; i < rawToolCalls.length; i++) {
        final entry = rawToolCalls[i];
        if (entry is! Map<String, dynamic>) {
          throw const ModelError(
            type: ModelErrorType.invalidResponse,
            message: 'Malformed tool_calls item.',
            retryable: false,
          );
        }
        final fn = entry['function'];
        if (fn is! Map<String, dynamic> || fn['name'] is! String) {
          throw const ModelError(
            type: ModelErrorType.invalidResponse,
            message: 'Tool call is missing function name.',
            retryable: false,
          );
        }
        final args = fn['arguments'] is String
            ? fn['arguments'] as String
            : '{}';
        try {
          final parsedArgs = jsonDecode(args.trim().isEmpty ? '{}' : args);
          if (parsedArgs is! Map<String, dynamic>) {
            throw const FormatException('Arguments must be a JSON object');
          }
        } on FormatException {
          throw ModelError(
            type: ModelErrorType.invalidResponse,
            message:
                'Invalid JSON arguments in tool call "${fn['name']}".',
            retryable: false,
          );
        }
        toolCalls.add(
          ToolCall(
            id: entry['id'] is String && (entry['id'] as String).isNotEmpty
                ? entry['id'] as String
                : 'call_$i',
            name: fn['name'] as String,
            argumentsJson: args.trim().isEmpty ? '{}' : args,
          ),
        );
      }
    }

    return ModelResponse(
      message: ChatMessage.assistant(
        content: content,
        reasoningContent: reasoning,
        toolCalls: toolCalls,
      ),
      finishReason: first['finish_reason']?.toString() ?? 'stop',
      usage: ModelUsage.fromJson(decoded['usage']),
    );
  }

  ModelError _httpError(
    int statusCode,
    Map<String, String> headers,
    String body,
  ) {
    String? providerMessage;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic> &&
          decoded['error'] is Map<String, dynamic>) {
        providerMessage =
            (decoded['error'] as Map<String, dynamic>)['message']?.toString();
      }
    } catch (_) {
      // Ignore non-JSON error payloads.
    }
    final detail = providerMessage != null && providerMessage.isNotEmpty
        ? _sanitize(providerMessage)
        : 'HTTP $statusCode';

    if (statusCode == 401 || statusCode == 403) {
      return ModelError(
        type: ModelErrorType.auth,
        message: 'Authentication failed ($statusCode): $detail',
        retryable: false,
        statusCode: statusCode,
      );
    }
    if (statusCode == 429) {
      final retryHeader =
          headers['retry-after'] ?? headers['Retry-After'];
      final seconds = retryHeader != null ? int.tryParse(retryHeader.trim()) : null;
      return ModelError(
        type: ModelErrorType.rateLimit,
        message: 'Rate limited (429): $detail',
        retryable: true,
        statusCode: statusCode,
        retryAfter: seconds != null && seconds > 0
            ? Duration(seconds: seconds)
            : null,
      );
    }
    if (statusCode >= 500) {
      return ModelError(
        type: ModelErrorType.server,
        message: 'Provider server error ($statusCode): $detail',
        retryable: true,
        statusCode: statusCode,
      );
    }
    return ModelError(
      type: ModelErrorType.invalidResponse,
      message: 'Provider rejected request ($statusCode): $detail',
      retryable: false,
      statusCode: statusCode,
    );
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}

class _ToolCallAccumulator {
  String id = '';
  String name = '';
  final StringBuffer arguments = StringBuffer();
}
