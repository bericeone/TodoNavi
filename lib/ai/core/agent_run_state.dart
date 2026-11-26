import '../changes/change_draft.dart';
import '../providers/model_provider.dart';

/// Lifecycle phase of a single [AgentLoop] execution.
enum AgentRunPhase {
  idle,
  thinking,
  callingTools,
  awaitingConfirm,
  completed,
  cancelled,
  failed,
}

/// Summary record of one executed tool call in a run.
class ToolTraceEntry {
  const ToolTraceEntry({
    required this.callId,
    required this.toolName,
    required this.ok,
    required this.elapsed,
    this.errorCode,
    this.truncated = false,
  });

  final String callId;
  final String toolName;
  final bool ok;
  final Duration elapsed;
  final String? errorCode;
  final bool truncated;
}

/// Immutable snapshot streamed to UI listeners during an agent run.
class AgentRunSnapshot {
  const AgentRunSnapshot({
    required this.runId,
    required this.phase,
    required this.turn,
    this.text = '',
    this.reasoning = '',
    this.activeTools = const [],
    this.toolTrace = const [],
    this.usage,
    this.error,
    this.draft,
    this.sentMessages = const [],
  });

  final String runId;
  final AgentRunPhase phase;
  final int turn;
  final String text;
  final String reasoning;
  final List<String> activeTools;
  final List<ToolTraceEntry> toolTrace;
  final ModelUsage? usage;
  final ModelError? error;

  /// Frozen immutable change draft awaiting explicit user confirmation (Phase 2).
  final ChangeDraft? draft;

  /// Exact message list sent to the provider (for local payload inspection).
  final List<ChatMessage> sentMessages;

  bool get isTerminal =>
      phase == AgentRunPhase.completed ||
      phase == AgentRunPhase.awaitingConfirm ||
      phase == AgentRunPhase.cancelled ||
      phase == AgentRunPhase.failed;

  AgentRunSnapshot copyWith({
    AgentRunPhase? phase,
    int? turn,
    String? text,
    String? reasoning,
    List<String>? activeTools,
    List<ToolTraceEntry>? toolTrace,
    ModelUsage? usage,
    ModelError? error,
    ChangeDraft? draft,
    List<ChatMessage>? sentMessages,
  }) => AgentRunSnapshot(
    runId: runId,
    phase: phase ?? this.phase,
    turn: turn ?? this.turn,
    text: text ?? this.text,
    reasoning: reasoning ?? this.reasoning,
    activeTools: activeTools ?? this.activeTools,
    toolTrace: toolTrace ?? this.toolTrace,
    usage: usage ?? this.usage,
    error: error ?? this.error,
    draft: draft ?? this.draft,
    sentMessages: sentMessages ?? this.sentMessages,
  );
}
