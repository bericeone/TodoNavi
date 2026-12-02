import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/ai/context/context_builder.dart';
import 'package:life_manager/ai/core/agent_loop.dart';
import 'package:life_manager/ai/core/agent_run_state.dart';
import 'package:life_manager/ai/core/permission_policy.dart';
import 'package:life_manager/ai/core/tool_executor.dart';
import 'package:life_manager/ai/core/tool_registry.dart';
import 'package:life_manager/ai/core/usage_meter.dart';
import 'package:life_manager/ai/providers/fake_model_provider.dart';
import 'package:life_manager/ai/providers/model_provider.dart';
import 'package:life_manager/ai/tools/read_tools.dart';
import 'package:life_manager/domain/habits.dart';
import 'package:life_manager/domain/models.dart';
import 'package:life_manager/domain/scheduling_models.dart';
import 'package:life_manager/domain/task_composition.dart';
import 'package:life_manager/l10n/app_locale.dart';

class _InMemoryReadDataSource implements AiReadDataSource {
  _InMemoryReadDataSource({
    this.tasks = const [],
    this.language = AppLanguage.zh,
  });

  @override
  final List<LifeTask> tasks;
  @override
  final List<Category> categories = const [];
  @override
  final List<Project> projects = const [];
  @override
  final List<WorkSession> sessions = const [];
  @override
  final List<TaskChecklistItem> checklistItems = const [];
  @override
  final Map<String, String> taskParents = const {};
  @override
  final List<TaskDependency> dependencies = const [];
  @override
  final List<Habit> habits = const [];
  @override
  final List<HabitEntry> habitEntries = const [];
  @override
  final List<HabitRestDay> habitRestDays = const [];
  @override
  final AvailabilityPlan availability = const AvailabilityPlan(weekly: {});
  @override
  final int firstWeekday = DateTime.monday;
  @override
  final AppLanguage language;

  @override
  Future<List<FixedEvent>> eventOccurrences(
    String from,
    String through,
  ) async => const [];
}

class _SlowCancelProvider implements ModelProvider {
  @override
  Future<ModelResponse> complete({
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    ModelCancelToken? cancelToken,
  }) => throw UnimplementedError();

  @override
  Stream<ModelStreamEvent> stream({
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    ModelCancelToken? cancelToken,
  }) {
    final controller = StreamController<ModelStreamEvent>();
    cancelToken?.addListener(() {
      if (!controller.isClosed) {
        controller.addError(
          const ModelError(
            type: ModelErrorType.cancelled,
            message: 'Cancelled',
            retryable: false,
          ),
        );
        controller.close();
      }
    });
    controller.add(const ModelTextDelta('Partial...'));
    return controller.stream;
  }
}

void main() {
  final sampleData = _InMemoryReadDataSource(
    tasks: [
      LifeTask(
        id: 'task-1',
        title: 'Finish AI Harness',
        notes: 'Keep read-only',
        status: TaskStatus.notStarted,
        priority: 3,
        scheduledDate: '2026-11-26',
        deadlineDate: '2026-11-27',
        createdAt: DateTime.utc(2026, 11, 20),
        updatedAt: DateTime.utc(2026, 11, 26),
      ),
    ],
  );

  ToolRegistry buildRegistry({bool includeThrowingTool = false}) {
    final registry = ToolRegistry();
    registerReadTools(registry, sampleData);
    if (includeThrowingTool) {
      registry.register(
        RegisteredTool(
          permission: ToolPermission.read,
          definition: const ToolDefinition(
            name: 'unstable_tool',
            description: 'throws',
            parametersSchema: {'type': 'object'},
          ),
          handler: (_, _) async => throw Exception('disk hiccup'),
        ),
      );
    }
    return registry;
  }

  test('ContextBuilder renders bilingual system prompts with local time', () {
    final zhMsg = const ContextBuilder().buildSystemMessage(
      sampleData,
      now: DateTime(2026, 11, 26, 20, 0),
    );
    expect(zhMsg.role, ChatRole.system);
    expect(zhMsg.content, contains('2026-11-26'));
    expect(zhMsg.content, contains('untrusted_user_content'));
    expect(zhMsg.content, contains('未配置'));
    expect(zhMsg.content, contains('【Navi 人格卡】'));
    expect(zhMsg.content, contains('直接生成一张草案'));
    expect(zhMsg.content, isNot(contains('征得同意后再生成草案')));

    final enMsg = const ContextBuilder(userRules: 'Prefer mornings')
        .buildSystemMessage(
          _InMemoryReadDataSource(language: AppLanguage.en),
          now: DateTime(2026, 11, 26, 20, 0),
        );
    expect(enMsg.content, contains('Prefer mornings'));
    expect(enMsg.content, contains('Availability configured: no'));
    expect(enMsg.content, contains('[Navi Persona]'));
  });

  test(
    'AgentLoop handles direct answer with reasoning and usage metering',
    () async {
      final provider = FakeModelProvider(
        script: const [
          ModelResponse(
            message: ChatMessage.assistant(
              content: '今天建议先完成最高优先级的任务。',
              reasoningContent: '分析当前优先级',
            ),
            finishReason: 'stop',
            usage: ModelUsage(
              promptTokens: 100,
              completionTokens: 40,
              totalTokens: 140,
              promptCacheHitTokens: 60,
            ),
          ),
        ],
      );
      final registry = buildRegistry();
      final meter = UsageMeter(clock: () => DateTime(2026, 11, 26));
      final loop = AgentLoop(
        provider: provider,
        registry: registry,
        executor: ToolExecutor(registry: registry),
        usageMeter: meter,
        modelName: 'deepseek-reasoner',
        clock: () => DateTime(2026, 11, 26, 20, 0),
      );

      final snapshots = await loop
          .run(
            messages: const [
              ChatMessage.system('sys'),
              ChatMessage.user('今天先做什么？'),
            ],
            permissionContext: () =>
                const PermissionContext(aiEnabled: true, appLocked: false),
            sendNotes: false,
          )
          .toList();

      final last = snapshots.last;
      expect(last.phase, AgentRunPhase.completed);
      expect(last.text, '今天建议先完成最高优先级的任务。');
      expect(last.reasoning, '分析当前优先级');
      expect(last.usage?.totalTokens, 140);
      expect(meter.todayUsage.totalTokens, 140);
      expect(meter.todayEstimatedCny, greaterThan(0));
    },
  );

  test('AgentLoop executes single and multi-turn read tools', () async {
    final provider = FakeModelProvider(
      script: const [
        ModelResponse(
          message: ChatMessage.assistant(
            toolCalls: [
              ToolCall(
                id: 'call_1',
                name: 'get_current_context',
                argumentsJson: '{}',
              ),
            ],
          ),
          finishReason: 'tool_calls',
          usage: ModelUsage(
            promptTokens: 80,
            completionTokens: 20,
            totalTokens: 100,
          ),
        ),
        ModelResponse(
          message: ChatMessage.assistant(
            toolCalls: [
              ToolCall(
                id: 'call_2',
                name: 'list_tasks',
                argumentsJson: '{"scheduled_from":"2026-11-26","scheduled_through":"2026-11-26"}',
              ),
            ],
          ),
          finishReason: 'tool_calls',
          usage: ModelUsage(
            promptTokens: 120,
            completionTokens: 25,
            totalTokens: 145,
          ),
        ),
        ModelResponse(
          message: ChatMessage.assistant(
            content: '你今天有 1 项高优先级任务：Finish AI Harness（截止 2026-11-27）。',
          ),
          finishReason: 'stop',
          usage: ModelUsage(
            promptTokens: 160,
            completionTokens: 30,
            totalTokens: 190,
          ),
        ),
      ],
    );
    final registry = buildRegistry();
    final loop = AgentLoop(
      provider: provider,
      registry: registry,
      executor: ToolExecutor(registry: registry),
      clock: () => DateTime(2026, 11, 26, 20, 0),
    );

    final snapshots = await loop
        .run(
          messages: const [
            ChatMessage.system('sys'),
            ChatMessage.user('今天有什么任务？'),
          ],
          permissionContext: () =>
              const PermissionContext(aiEnabled: true, appLocked: false),
          sendNotes: false,
        )
        .toList();

    final last = snapshots.last;
    expect(last.phase, AgentRunPhase.completed);
    expect(last.turn, 3);
    expect(last.toolTrace.map((e) => e.toolName), [
      'get_current_context',
      'list_tasks',
    ]);
    expect(last.toolTrace.every((e) => e.ok), isTrue);
    expect(last.usage?.totalTokens, 435);
    expect(last.text, contains('Finish AI Harness'));
  });

  test('AgentLoop feeds unknown tool, invalid args, and tool exceptions back to model', () async {
    final provider = FakeModelProvider(
      script: const [
        ModelResponse(
          message: ChatMessage.assistant(
            toolCalls: [
              ToolCall(
                id: 'bad_1',
                name: 'delete_everything',
                argumentsJson: '{}',
              ),
              ToolCall(
                id: 'bad_2',
                name: 'list_tasks',
                argumentsJson: '{"scheduled_from":"not-a-date"}',
              ),
              ToolCall(id: 'bad_3', name: 'unstable_tool', argumentsJson: '{}'),
            ],
          ),
          finishReason: 'tool_calls',
        ),
        ModelResponse(
          message: ChatMessage.assistant(content: '刚才调用工具失败，我已了解原因。'),
          finishReason: 'stop',
        ),
      ],
    );
    final registry = buildRegistry(includeThrowingTool: true);
    final loop = AgentLoop(
      provider: provider,
      registry: registry,
      executor: ToolExecutor(registry: registry),
    );

    final snapshots = await loop
        .run(
          messages: const [ChatMessage.user('test recovery')],
          permissionContext: () =>
              const PermissionContext(aiEnabled: true, appLocked: false),
          sendNotes: false,
        )
        .toList();

    final last = snapshots.last;
    expect(last.phase, AgentRunPhase.completed);
    expect(last.toolTrace.map((e) => e.errorCode), [
      'unknown_tool',
      'invalid_arguments',
      'tool_execution_error',
    ]);

    // Verify all 3 structured error tool messages were fed back to the model on turn 2.
    final secondTurnMessages = provider.recordedMessages[1];
    final toolMessages = secondTurnMessages
        .where((m) => m.role == ChatRole.tool)
        .toList();
    expect(toolMessages.length, 3);
    for (final msg in toolMessages) {
      final decoded = jsonDecode(msg.content!) as Map<String, dynamic>;
      expect(decoded['ok'], isFalse);
    }
  });

  test(
    'AgentLoop enforces maxTurns, appLocked, budget, and cancellation',
    () async {
      // 1. maxTurns limit
      final infiniteToolProvider = FakeModelProvider(
        script: List.generate(
          5,
          (i) => ModelResponse(
            message: ChatMessage.assistant(
              toolCalls: [
                ToolCall(
                  id: 'loop_$i',
                  name: 'get_current_context',
                  argumentsJson: '{}',
                ),
              ],
            ),
            finishReason: 'tool_calls',
          ),
        ),
      );
      final registry = buildRegistry();
      final boundedLoop = AgentLoop(
        provider: infiniteToolProvider,
        registry: registry,
        executor: ToolExecutor(registry: registry),
        maxTurns: 3,
      );
      final maxRes = await boundedLoop
          .run(
            messages: const [ChatMessage.user('loop forever')],
            permissionContext: () =>
                const PermissionContext(aiEnabled: true, appLocked: false),
            sendNotes: false,
          )
          .toList();
      expect(maxRes.last.phase, AgentRunPhase.failed);
      expect(
        maxRes.last.error?.message,
        contains('maximum tool-calling turns'),
      );

      // 2. App locked blocks run BEFORE contacting provider
      final untouchedProvider = FakeModelProvider(script: const []);
      final lockedLoop = AgentLoop(
        provider: untouchedProvider,
        registry: registry,
        executor: ToolExecutor(registry: registry),
      );
      final lockedRes = await lockedLoop
          .run(
            messages: const [ChatMessage.user('hi')],
            permissionContext: () =>
                const PermissionContext(aiEnabled: true, appLocked: true),
            sendNotes: false,
          )
          .toList();
      expect(lockedRes.last.phase, AgentRunPhase.failed);
      expect(untouchedProvider.recordedMessages, isEmpty);

      // 3. Budget exceeded blocks run BEFORE contacting provider
      final meter = UsageMeter();
      meter.record(
        const ModelUsage(
          promptTokens: 500,
          completionTokens: 500,
          totalTokens: 1000,
        ),
      );
      final budgetLoop = AgentLoop(
        provider: untouchedProvider,
        registry: registry,
        executor: ToolExecutor(registry: registry),
        usageMeter: meter,
      );
      final budgetRes = await budgetLoop
          .run(
            messages: const [ChatMessage.user('hi')],
            permissionContext: () =>
                const PermissionContext(aiEnabled: true, appLocked: false),
            sendNotes: false,
            dailyTokenBudget: 1000,
          )
          .toList();
      expect(budgetRes.last.phase, AgentRunPhase.failed);
      expect(budgetRes.last.error?.type, ModelErrorType.rateLimit);
      expect(untouchedProvider.recordedMessages, isEmpty);

      // 4. Mid-stream cancellation
      final cancelToken = ModelCancelToken();
      final cancelLoop = AgentLoop(
        provider: _SlowCancelProvider(),
        registry: registry,
        executor: ToolExecutor(registry: registry),
      );
      final events = <AgentRunSnapshot>[];
      final sub = cancelLoop
          .run(
            messages: const [ChatMessage.user('slow')],
            permissionContext: () =>
                const PermissionContext(aiEnabled: true, appLocked: false),
            sendNotes: false,
            cancelToken: cancelToken,
          )
          .listen((snapshot) {
            events.add(snapshot);
            if (snapshot.text.isNotEmpty) {
              cancelToken.cancel();
            }
          });
      await sub.asFuture<void>();
      expect(events.last.phase, AgentRunPhase.cancelled);
    },
  );
}
