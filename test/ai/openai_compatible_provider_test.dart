import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:life_manager/ai/providers/model_provider.dart';
import 'package:life_manager/ai/providers/openai_compatible_provider.dart';

void main() {
  group('Endpoint normalization and security', () {
    test('normalizes DeepSeek and localhost URLs', () {
      expect(
        OpenAiCompatibleProvider.normalizeEndpoint('https://api.deepseek.com')
            .toString(),
        'https://api.deepseek.com/v1/chat/completions',
      );
      expect(
        OpenAiCompatibleProvider.normalizeEndpoint(
          'https://api.deepseek.com/v1/',
        ).toString(),
        'https://api.deepseek.com/v1/chat/completions',
      );
      expect(
        OpenAiCompatibleProvider.normalizeEndpoint(
          'http://127.0.0.1:11434/v1',
        ).toString(),
        'http://127.0.0.1:11434/v1/chat/completions',
      );
      expect(
        OpenAiCompatibleProvider.normalizeEndpoint(
          'http://localhost:11434/v1/chat/completions',
        ).toString(),
        'http://localhost:11434/v1/chat/completions',
      );
    });

    test('rejects non-localhost HTTP endpoints', () {
      expect(
        () => OpenAiCompatibleProvider.normalizeEndpoint(
          'http://api.deepseek.com/v1',
        ),
        throwsA(
          isA<ModelError>().having(
            (e) => e.type,
            'type',
            ModelErrorType.invalidResponse,
          ),
        ),
      );
    });
  });

  group('Non-streaming complete()', () {
    test('parses DeepSeek text, reasoning_content, and cache usage', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'finish_reason': 'stop',
                'message': {
                  'role': 'assistant',
                  'reasoning_content': '先检查今天截止的任务',
                  'content': '建议先完成《完成汉化》。',
                },
              },
            ],
            'usage': {
              'prompt_tokens': 120,
              'completion_tokens': 30,
              'total_tokens': 150,
              'prompt_cache_hit_tokens': 80,
              'prompt_cache_miss_tokens': 40,
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final provider = OpenAiCompatibleProvider(
        config: const ModelRequestConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-secret-key-123',
          model: 'deepseek-chat',
        ),
        client: client,
      );

      final response = await provider.complete(
        messages: const [ChatMessage.user('今天我应该先做什么？')],
      );

      expect(
        captured.url.toString(),
        'https://api.deepseek.com/v1/chat/completions',
      );
      expect(captured.headers['authorization'], 'Bearer sk-secret-key-123');
      expect(response.message.content, '建议先完成《完成汉化》。');
      expect(response.message.reasoningContent, '先检查今天截止的任务');
      expect(response.usage?.promptCacheHitTokens, 80);
      expect(response.usage?.estimateDeepSeekCny('deepseek-chat'), isNotNull);
    });

    test('parses multiple tool calls', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'choices': [
              {
                'finish_reason': 'tool_calls',
                'message': {
                  'role': 'assistant',
                  'content': null,
                  'tool_calls': [
                    {
                      'id': 'call_1',
                      'type': 'function',
                      'function': {
                        'name': 'list_tasks',
                        'arguments': '{"status":"open"}',
                      },
                    },
                    {
                      'id': 'call_2',
                      'type': 'function',
                      'function': {
                        'name': 'list_calendar',
                        'arguments': '{"from":"2026-11-26","through":"2026-11-27"}',
                      },
                    },
                  ],
                },
              },
            ],
          }),
          200,
        ),
      );
      final provider = OpenAiCompatibleProvider(
        config: const ModelRequestConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test',
          model: 'deepseek-chat',
        ),
        client: client,
      );
      final response = await provider.complete(
        messages: const [ChatMessage.user('查看今天安排')],
        tools: const [
          ToolDefinition(
            name: 'list_tasks',
            description: 'List tasks',
            parametersSchema: {'type': 'object'},
          ),
        ],
      );
      expect(response.finishReason, 'tool_calls');
      expect(response.message.toolCalls, hasLength(2));
      expect(response.message.toolCalls[0].name, 'list_tasks');
      expect(response.message.toolCalls[1].decodeArguments()['from'], '2026-11-26');
    });

    test('maps 401 without leaking API key and does not retry', () async {
      var calls = 0;
      const secretKey = 'sk-super-secret-value';
      final client = MockClient((_) async {
        calls++;
        return http.Response(
          jsonEncode({
            'error': {'message': 'Invalid key $secretKey'},
          }),
          401,
        );
      });
      final provider = OpenAiCompatibleProvider(
        config: const ModelRequestConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: secretKey,
          model: 'deepseek-chat',
        ),
        client: client,
      );
      await expectLater(
        provider.complete(messages: const [ChatMessage.user('hi')]),
        throwsA(
          isA<ModelError>()
              .having((e) => e.type, 'type', ModelErrorType.auth)
              .having((e) => e.retryable, 'retryable', isFalse)
              .having(
                (e) => e.message.contains(secretKey),
                'leaksKey',
                isFalse,
              ),
        ),
      );
      expect(calls, 1);
    });

    test('parses 429 Retry-After and retries once on 500', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        if (calls == 1) {
          return http.Response(
            '{"error":{"message":"busy"}}',
            500,
          );
        }
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'finish_reason': 'stop',
                'message': {'role': 'assistant', 'content': 'recovered'},
              },
            ],
          }),
          200,
        );
      });
      final provider = OpenAiCompatibleProvider(
        config: const ModelRequestConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test',
          model: 'deepseek-chat',
        ),
        client: client,
        retryDelay: const Duration(milliseconds: 1),
      );
      final response = await provider.complete(
        messages: const [ChatMessage.user('ping')],
      );
      expect(calls, 2);
      expect(response.message.content, 'recovered');

      final rateLimitedClient = MockClient(
        (_) async => http.Response(
          '{"error":{"message":"rate limited"}}',
          429,
          headers: {'retry-after': '12'},
        ),
      );
      final rateProvider = OpenAiCompatibleProvider(
        config: const ModelRequestConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test',
          model: 'deepseek-chat',
        ),
        client: rateLimitedClient,
        retryDelay: const Duration(milliseconds: 1),
      );
      await expectLater(
        rateProvider.complete(messages: const [ChatMessage.user('ping')]),
        throwsA(
          isA<ModelError>()
              .having((e) => e.type, 'type', ModelErrorType.rateLimit)
              .having((e) => e.retryAfter, 'retryAfter', const Duration(seconds: 12)),
        ),
      );
    });

    test('handles timeout, malformed JSON, missing choices, and cancellation', () async {
      final timeoutClient = MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 80));
        return http.Response('{}', 200);
      });
      final timeoutProvider = OpenAiCompatibleProvider(
        config: const ModelRequestConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test',
          model: 'deepseek-chat',
          timeout: Duration(milliseconds: 15),
        ),
        client: timeoutClient,
        retryDelay: const Duration(milliseconds: 1),
      );
      await expectLater(
        timeoutProvider.complete(messages: const [ChatMessage.user('hi')]),
        throwsA(
          isA<ModelError>().having((e) => e.type, 'type', ModelErrorType.timeout),
        ),
      );

      final badJsonProvider = OpenAiCompatibleProvider(
        config: const ModelRequestConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test',
          model: 'deepseek-chat',
        ),
        client: MockClient((_) async => http.Response('{not-json', 200)),
      );
      await expectLater(
        badJsonProvider.complete(messages: const [ChatMessage.user('hi')]),
        throwsA(
          isA<ModelError>().having(
            (e) => e.type,
            'type',
            ModelErrorType.invalidResponse,
          ),
        ),
      );

      final emptyChoicesProvider = OpenAiCompatibleProvider(
        config: const ModelRequestConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test',
          model: 'deepseek-chat',
        ),
        client: MockClient((_) async => http.Response('{"choices":[]}', 200)),
      );
      await expectLater(
        emptyChoicesProvider.complete(messages: const [ChatMessage.user('hi')]),
        throwsA(
          isA<ModelError>().having(
            (e) => e.type,
            'type',
            ModelErrorType.invalidResponse,
          ),
        ),
      );

      final token = ModelCancelToken()..cancel();
      await expectLater(
        emptyChoicesProvider.complete(
          messages: const [ChatMessage.user('hi')],
          cancelToken: token,
        ),
        throwsA(
          isA<ModelError>().having((e) => e.type, 'type', ModelErrorType.cancelled),
        ),
      );
    });
  });

  group('Streaming stream()', () {
    test('reassembles split Chinese text, reasoning, and parallel tool calls', () async {
      final sseBody = [
        'data: ${jsonEncode({'choices': [{'delta': {'reasoning_content': '思考中'}}]})}\n\n',
        'data: ${jsonEncode({'choices': [{'delta': {'content': '正在查询'}}]})}\n\n',
        'data: ${jsonEncode({'choices': [{'delta': {'tool_calls': [{'index': 0, 'id': 'call_a', 'function': {'name': 'list_tasks', 'arguments': '{"sta'}}]}}]})}\n\n',
        'data: ${jsonEncode({'choices': [{'delta': {'tool_calls': [{'index': 1, 'id': 'call_b', 'function': {'name': 'get_availability', 'arguments': '{}'}}]}}]})}\n\n',
        'data: ${jsonEncode({'choices': [{'delta': {'tool_calls': [{'index': 0, 'function': {'arguments': 'tus":"open"}'}}]}}]})}\n\n',
        'data: ${jsonEncode({'choices': [{'delta': {}, 'finish_reason': 'tool_calls'}], 'usage': {'prompt_tokens': 50, 'completion_tokens': 12, 'total_tokens': 62, 'prompt_cache_hit_tokens': 40}})}\n\n',
        'data: [DONE]\n\n',
      ].join();

      final bytes = utf8.encode(sseBody);
      final client = MockClient.streaming((request, _) async {
        // Emit in tiny 5-byte slices to stress UTF-8 & SSE boundaries.
        Stream<List<int>> chunked() async* {
          for (var i = 0; i < bytes.length; i += 5) {
            yield bytes.sublist(i, (i + 5).clamp(0, bytes.length));
          }
        }
        return http.StreamedResponse(chunked(), 200);
      });

      final provider = OpenAiCompatibleProvider(
        config: const ModelRequestConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test',
          model: 'deepseek-reasoner',
        ),
        client: client,
      );

      final events = await provider
          .stream(messages: const [ChatMessage.user('安排今天')])
          .toList();

      expect(events.whereType<ModelReasoningDelta>().map((e) => e.delta).join(), '思考中');
      expect(events.whereType<ModelTextDelta>().map((e) => e.delta).join(), '正在查询');
      final toolEvent = events.whereType<ModelToolCallsReady>().single;
      expect(toolEvent.toolCalls, hasLength(2));
      expect(toolEvent.toolCalls[0].id, 'call_a');
      expect(toolEvent.toolCalls[0].decodeArguments()['status'], 'open');
      expect(toolEvent.toolCalls[1].name, 'get_availability');
      final done = events.whereType<ModelStreamDone>().single;
      expect(done.response.usage?.promptCacheHitTokens, 40);
    });

    test('falls back to non-streaming when streamToolCalls is false', () async {
      late Map<String, dynamic> sentBody;
      final client = MockClient((request) async {
        sentBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'finish_reason': 'stop',
                'message': {'role': 'assistant', 'content': 'fallback ok'},
              },
            ],
          }),
          200,
        );
      });
      final provider = OpenAiCompatibleProvider(
        config: const ModelRequestConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test',
          model: 'deepseek-chat',
          streamToolCalls: false,
        ),
        client: client,
      );
      final events = await provider.stream(
        messages: const [ChatMessage.user('hi')],
        tools: const [
          ToolDefinition(
            name: 'list_tasks',
            description: 'list',
            parametersSchema: {'type': 'object'},
          ),
        ],
      ).toList();
      expect(sentBody['stream'], isFalse);
      expect(events.whereType<ModelTextDelta>().single.delta, 'fallback ok');
      expect(events.whereType<ModelStreamDone>().single.response.message.content, 'fallback ok');
    });

    test('rejects broken tool call JSON and supports mid-stream cancellation', () async {
      final brokenSse =
          'data: ${jsonEncode({'choices': [{'delta': {'tool_calls': [{'index': 0, 'id': 'c1', 'function': {'name': 'list_tasks', 'arguments': '{broken'}}]}}]})}\n\n'
          'data: [DONE]\n\n';
      final brokenProvider = OpenAiCompatibleProvider(
        config: const ModelRequestConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test',
          model: 'deepseek-chat',
        ),
        client: MockClient.streaming(
          (_, _) async =>
              http.StreamedResponse(Stream.value(utf8.encode(brokenSse)), 200),
        ),
      );
      await expectLater(
        brokenProvider.stream(messages: const [ChatMessage.user('hi')]).toList(),
        throwsA(
          isA<ModelError>().having(
            (e) => e.type,
            'type',
            ModelErrorType.invalidResponse,
          ),
        ),
      );

      final cancelToken = ModelCancelToken();
      final controller = StreamController<List<int>>();
      final slowProvider = OpenAiCompatibleProvider(
        config: const ModelRequestConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test',
          model: 'deepseek-chat',
        ),
        client: MockClient.streaming(
          (_, _) async => http.StreamedResponse(controller.stream, 200),
        ),
      );
      final future = slowProvider
          .stream(
            messages: const [ChatMessage.user('hi')],
            cancelToken: cancelToken,
          )
          .toList();
      controller.add(
        utf8.encode(
          'data: ${jsonEncode({'choices': [{'delta': {'content': '部分'}}]})}\n\n',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 15));
      cancelToken.cancel();
      await expectLater(
        future,
        throwsA(
          isA<ModelError>().having((e) => e.type, 'type', ModelErrorType.cancelled),
        ),
      );
      await controller.close();
    });
  });
}
