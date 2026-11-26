import 'dart:collection';

import 'model_provider.dart';

/// Deterministic scripted [ModelProvider] for offline unit tests and eval runs.
class FakeModelProvider implements ModelProvider {
  FakeModelProvider({
    List<Object> script = const [],
    this.chunkSize = 4,
  }) : _script = Queue<Object>.of(script);

  final Queue<Object> _script;
  final int chunkSize;

  final List<List<ChatMessage>> recordedMessages = [];
  final List<List<ToolDefinition>> recordedTools = [];

  void enqueueResponse(ModelResponse response) => _script.add(response);
  void enqueueError(ModelError error) => _script.add(error);

  Object _nextTurn(List<ChatMessage> messages, List<ToolDefinition> tools) {
    recordedMessages.add(List<ChatMessage>.unmodifiable(messages));
    recordedTools.add(List<ToolDefinition>.unmodifiable(tools));
    if (_script.isEmpty) {
      throw const ModelError(
        type: ModelErrorType.invalidResponse,
        message: 'FakeModelProvider script exhausted.',
        retryable: false,
      );
    }
    return _script.removeFirst();
  }

  @override
  Future<ModelResponse> complete({
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    ModelCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) {
      throw const ModelError(
        type: ModelErrorType.cancelled,
        message: 'Request cancelled.',
        retryable: false,
      );
    }
    final next = _nextTurn(messages, tools);
    if (next is ModelError) throw next;
    return next as ModelResponse;
  }

  @override
  Stream<ModelStreamEvent> stream({
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    ModelCancelToken? cancelToken,
  }) async* {
    final response = await complete(
      messages: messages,
      tools: tools,
      cancelToken: cancelToken,
    );
    final reasoning = response.message.reasoningContent;
    if (reasoning != null && reasoning.isNotEmpty) {
      yield ModelReasoningDelta(reasoning);
    }
    final content = response.message.content ?? '';
    for (var i = 0; i < content.length; i += chunkSize) {
      if (cancelToken?.isCancelled == true) {
        throw const ModelError(
          type: ModelErrorType.cancelled,
          message: 'Stream cancelled.',
          retryable: false,
        );
      }
      final end = (i + chunkSize).clamp(0, content.length);
      yield ModelTextDelta(content.substring(i, end));
    }
    if (response.message.toolCalls.isNotEmpty) {
      yield ModelToolCallsReady(response.message.toolCalls);
    }
    yield ModelStreamDone(response);
  }
}
