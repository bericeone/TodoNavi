/// Permission tier required by a registered AI tool.
enum ToolPermission { read, draft, highRiskDraft }

/// Runtime flags evaluated before every model call and tool invocation.
class PermissionContext {
  const PermissionContext({
    required this.aiEnabled,
    required this.appLocked,
    this.allowDraftTools = false,
  });

  final bool aiEnabled;
  final bool appLocked;
  final bool allowDraftTools;
}

/// Result of a [PermissionPolicy] check.
class PermissionDecision {
  const PermissionDecision.allow() : allowed = true, code = null, reason = null;

  const PermissionDecision.deny({required this.code, required this.reason})
    : allowed = false;

  final bool allowed;
  final String? code;
  final String? reason;
}

/// Central gate enforcing default-off AI, PrivacyManager app lock, and tool tiers.
class PermissionPolicy {
  const PermissionPolicy();

  /// Validates whether an agent run may contact a model provider at all.
  PermissionDecision checkRunAllowed(PermissionContext context) {
    if (context.appLocked) {
      return const PermissionDecision.deny(
        code: 'app_locked',
        reason: 'AI is unavailable while the app is locked.',
      );
    }
    if (!context.aiEnabled) {
      return const PermissionDecision.deny(
        code: 'ai_disabled',
        reason: 'AI assistant is disabled in Settings.',
      );
    }
    return const PermissionDecision.allow();
  }

  /// Validates whether a tool with [permission] may execute in [context].
  PermissionDecision checkTool(
    ToolPermission permission,
    PermissionContext context,
  ) {
    final runDecision = checkRunAllowed(context);
    if (!runDecision.allowed) return runDecision;
    if (permission != ToolPermission.read && !context.allowDraftTools) {
      return const PermissionDecision.deny(
        code: 'permission_denied',
        reason: 'Only read-only tools are permitted in the current mode.',
      );
    }
    return const PermissionDecision.allow();
  }
}
