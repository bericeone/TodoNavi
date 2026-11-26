import 'dart:async';

import 'package:uuid/uuid.dart';

import '../changes/change_draft.dart';
import '../providers/model_provider.dart';
import 'agent_run_state.dart';
import 'permission_policy.dart';
import 'tool_executor.dart';
import 'tool_registry.dart';
import 'usage_meter.dart';

/// Multi-turn agent harness connecting [ModelProvider] and [ToolExecutor].
///
/// Enforces turn limits, total timeout, cooperative cancellation, and live
/// [PermissionPolicy] checks (including mid-run [PrivacyManager] lock).
class AgentLoop {
  AgentLoop({
    required this.provider,
    required this.registry,
    required this.executor,
    this.policy = const PermissionPolicy(),
    this.usageMeter,
    this.maxTurns = 10,
    this.totalTimeout = const Duration(seconds: 120),
    DateTime Function()? clock,
    this.modelName = '',
  }) : _clock = clock ?? DateTime.now;

  final ModelProvider provider;
  final ToolRegistry registry;
  final ToolExecutor executor;
  final PermissionPolicy policy;
  final UsageMeter? usageMeter;
  final int maxTurns;
  final Duration totalTimeout;
  final DateTime Function() _clock;
  final String modelName;

  static const Uuid _uuid = Uuid();

  /// Executes one user turn (potentially spanning multiple model/tool rounds).
  ///
  /// [messages] must already include the system prompt and prior conversation
  /// turns ending with the latest user message.
  Stream<AgentRunSnapshot> run({
    required List<ChatMessage> messages,
    required PermissionContext Function() permissionContext,
    required bool sendNotes,
    int dailyTokenBudget = 0,
    ChangeDraftBuilder? draftBuilder,
    ModelCancelToken? cancelToken,
  }) {
    final controller = StreamController<AgentRunSnapshot>();
    final token = cancelToken ?? ModelCancelToken();
    final runId = _uuid.v4();

    () async {
      final working = List<ChatMessage>.of(messages);
      final trace = <ToolTraceEntry>[];
      ModelUsage? totalUsage;
      var turn = 0;
      var timedOut = false;

      final timeoutTimer = Timer(totalTimeout, () {
        timedOut = true;
        token.cancel();
      });

      void emit(AgentRunSnapshot snapshot) {
        if (!controller.isClosed) {
          controller.add(snapshot);
        }
      }

      try {
        while (true) {
          if (token.isCancelled) {
            emit(
              AgentRunSnapshot(
                runId: runId,
                phase: timedOut
                    ? AgentRunPhase.failed
                    : AgentRunPhase.cancelled,
                turn: turn,
                toolTrace: List.unmodifiable(trace),
                usage: totalUsage,
                error: timedOut
                    ? const ModelError(
                        type: ModelErrorType.timeout,
                        message: 'Agent run exceeded total timeout.',
                        retryable: true,
                      )
                    : const ModelError(
                        type: ModelErrorType.cancelled,
                        message: 'Run cancelled.',
                        retryable: false,
                      ),
                sentMessages: List.unmodifiable(working),
              ),
            );
            return;
          }

          final currentPerm = permissionContext();
          final runCheck = policy.checkRunAllowed(currentPerm);
          if (!runCheck.allowed) {
            emit(
              AgentRunSnapshot(
                runId: runId,
                phase: AgentRunPhase.failed,
                turn: turn,
                toolTrace: List.unmodifiable(trace),
                usage: totalUsage,
                error: ModelError(
                  type: ModelErrorType.cancelled,
                  message: runCheck.reason ?? 'AI run blocked by policy.',
                  retryable: false,
                ),
                sentMessages: List.unmodifiable(working),
              ),
            );
            return;
          }

          if (usageMeter != null &&
              usageMeter!.isBudgetExceeded(dailyTokenBudget)) {
            emit(
              AgentRunSnapshot(
                runId: runId,
                phase: AgentRunPhase.failed,
                turn: turn,
                toolTrace: List.unmodifiable(trace),
                usage: totalUsage,
                error: const ModelError(
                  type: ModelErrorType.rateLimit,
                  message: 'Daily token budget reached.',
                  retryable: false,
                ),
                sentMessages: List.unmodifiable(working),
              ),
            );
            return;
          }

          turn++;
          if (turn > maxTurns) {
            emit(
              AgentRunSnapshot(
                runId: runId,
                phase: AgentRunPhase.failed,
                turn: turn - 1,
                toolTrace: List.unmodifiable(trace),
                usage: totalUsage,
                error: ModelError(
                  type: ModelErrorType.invalidResponse,
                  message: 'Exceeded maximum tool-calling turns ($maxTurns).',
                  retryable: false,
                ),
                sentMessages: List.unmodifiable(working),
              ),
            );
            return;
          }

          final tools = registry.definitionsFor(policy, currentPerm);
          final textBuffer = StringBuffer();
          final reasoningBuffer = StringBuffer();
          ModelResponse? turnResponse;

          emit(
            AgentRunSnapshot(
              runId: runId,
              phase: AgentRunPhase.thinking,
              turn: turn,
              toolTrace: List.unmodifiable(trace),
              usage: totalUsage,
              sentMessages: List.unmodifiable(working),
            ),
          );

          await for (final event in provider.stream(
            messages: List.unmodifiable(working),
            tools: tools,
            cancelToken: token,
          )) {
            if (permissionContext().appLocked ||
                !permissionContext().aiEnabled) {
              token.cancel();
              break;
            }
            switch (event) {
              case ModelTextDelta(:final delta):
                textBuffer.write(delta);
                emit(
                  AgentRunSnapshot(
                    runId: runId,
                    phase: AgentRunPhase.thinking,
                    turn: turn,
                    text: textBuffer.toString(),
                    reasoning: reasoningBuffer.toString(),
                    toolTrace: List.unmodifiable(trace),
                    usage: totalUsage,
                    sentMessages: List.unmodifiable(working),
                  ),
                );
              case ModelReasoningDelta(:final delta):
                reasoningBuffer.write(delta);
                emit(
                  AgentRunSnapshot(
                    runId: runId,
                    phase: AgentRunPhase.thinking,
                    turn: turn,
                    text: textBuffer.toString(),
                    reasoning: reasoningBuffer.toString(),
                    toolTrace: List.unmodifiable(trace),
                    usage: totalUsage,
                    sentMessages: List.unmodifiable(working),
                  ),
                );
              case ModelToolCallsReady():
                break;
              case ModelStreamDone(:final response):
                turnResponse = response;
            }
          }

          if (token.isCancelled) continue;

          if (turnResponse == null) {
            emit(
              AgentRunSnapshot(
                runId: runId,
                phase: AgentRunPhase.failed,
                turn: turn,
                text: textBuffer.toString(),
                reasoning: reasoningBuffer.toString(),
                toolTrace: List.unmodifiable(trace),
                usage: totalUsage,
                error: const ModelError(
                  type: ModelErrorType.invalidResponse,
                  message: 'Model stream ended without a final response.',
                  retryable: true,
                ),
                sentMessages: List.unmodifiable(working),
              ),
            );
            return;
          }

          if (turnResponse.usage != null) {
            totalUsage = totalUsage == null
                ? turnResponse.usage
                : totalUsage + turnResponse.usage!;
            usageMeter?.record(turnResponse.usage!, model: modelName);
          }

          final assistantMessage = turnResponse.message;
          final finalText = assistantMessage.content ?? textBuffer.toString();
          final finalReasoning =
              assistantMessage.reasoningContent ?? reasoningBuffer.toString();
          working.add(assistantMessage);

          if (assistantMessage.toolCalls.isEmpty) {
            final frozenDraft = (draftBuilder != null && !draftBuilder.isEmpty)
                ? draftBuilder.freeze(runId: runId)
                : null;
            emit(
              AgentRunSnapshot(
                runId: runId,
                phase: frozenDraft != null
                    ? AgentRunPhase.awaitingConfirm
                    : AgentRunPhase.completed,
                turn: turn,
                text: finalText,
                reasoning: finalReasoning,
                toolTrace: List.unmodifiable(trace),
                usage: totalUsage,
                draft: frozenDraft,
                sentMessages: List.unmodifiable(working),
              ),
            );
            return;
          }

          // Execute requested tools sequentially and feed all results back.
          emit(
            AgentRunSnapshot(
              runId: runId,
              phase: AgentRunPhase.callingTools,
              turn: turn,
              text: finalText,
              reasoning: finalReasoning,
              activeTools: [
                for (final call in assistantMessage.toolCalls) call.name,
              ],
              toolTrace: List.unmodifiable(trace),
              usage: totalUsage,
              sentMessages: List.unmodifiable(working),
            ),
          );

          for (final call in assistantMessage.toolCalls) {
            if (token.isCancelled) break;
            final permNow = permissionContext();
            if (permNow.appLocked || !permNow.aiEnabled) {
              token.cancel();
              break;
            }
            final stopwatch = Stopwatch()..start();
            final result = await executor.execute(
              call: call,
              permissionContext: permNow,
              invocationContext: ToolInvocationContext(
                now: _clock(),
                sendNotes: sendNotes,
                cancelToken: token,
              ),
            );
            stopwatch.stop();
            trace.add(
              ToolTraceEntry(
                callId: call.id,
                toolName: call.name,
                ok: result.ok,
                elapsed: stopwatch.elapsed,
                errorCode: result.errorCode,
                truncated: result.truncated,
              ),
            );
            working.add(
              ChatMessage.tool(
                toolCallId: call.id,
                name: call.name,
                content: result.jsonContent,
              ),
            );
          }
        }
      } on ModelError catch (error) {
        final phase = error.type == ModelErrorType.cancelled && !timedOut
            ? AgentRunPhase.cancelled
            : AgentRunPhase.failed;
        emit(
          AgentRunSnapshot(
            runId: runId,
            phase: phase,
            turn: turn,
            toolTrace: List.unmodifiable(trace),
            usage: totalUsage,
            error: timedOut
                ? const ModelError(
                    type: ModelErrorType.timeout,
                    message: 'Agent run exceeded total timeout.',
                    retryable: true,
                  )
                : error,
            sentMessages: List.unmodifiable(working),
          ),
        );
      } catch (error) {
        emit(
          AgentRunSnapshot(
            runId: runId,
            phase: AgentRunPhase.failed,
            turn: turn,
            toolTrace: List.unmodifiable(trace),
            usage: totalUsage,
            error: ModelError(
              type: ModelErrorType.invalidResponse,
              message: error.toString(),
              retryable: false,
            ),
            sentMessages: List.unmodifiable(working),
          ),
        );
      } finally {
        timeoutTimer.cancel();
        if (!controller.isClosed) {
          await controller.close();
        }
      }
    }();

    return controller.stream;
  }
}
