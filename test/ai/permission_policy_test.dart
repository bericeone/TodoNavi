import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/ai/core/permission_policy.dart';
import 'package:life_manager/ai/core/tool_registry.dart';
import 'package:life_manager/ai/providers/model_provider.dart';

void main() {
  const policy = PermissionPolicy();

  test('denies runs and tools when AI is disabled or app is locked', () {
    const disabled = PermissionContext(aiEnabled: false, appLocked: false);
    expect(policy.checkRunAllowed(disabled).allowed, isFalse);
    expect(policy.checkRunAllowed(disabled).code, 'ai_disabled');
    expect(policy.checkTool(ToolPermission.read, disabled).code, 'ai_disabled');

    const locked = PermissionContext(
      aiEnabled: true,
      appLocked: true,
      allowDraftTools: true,
    );
    expect(policy.checkRunAllowed(locked).allowed, isFalse);
    expect(policy.checkRunAllowed(locked).code, 'app_locked');
    expect(policy.checkTool(ToolPermission.read, locked).code, 'app_locked');
    expect(policy.checkTool(ToolPermission.draft, locked).code, 'app_locked');
  });

  test('allows only read tools when allowDraftTools is false', () {
    const readOnly = PermissionContext(
      aiEnabled: true,
      appLocked: false,
      allowDraftTools: false,
    );
    expect(policy.checkRunAllowed(readOnly).allowed, isTrue);
    expect(policy.checkTool(ToolPermission.read, readOnly).allowed, isTrue);
    expect(policy.checkTool(ToolPermission.draft, readOnly).allowed, isFalse);
    expect(
      policy.checkTool(ToolPermission.draft, readOnly).code,
      'permission_denied',
    );
    expect(
      policy.checkTool(ToolPermission.highRiskDraft, readOnly).allowed,
      isFalse,
    );

    const withDrafts = PermissionContext(
      aiEnabled: true,
      appLocked: false,
      allowDraftTools: true,
    );
    expect(policy.checkTool(ToolPermission.draft, withDrafts).allowed, isTrue);
    expect(
      policy.checkTool(ToolPermission.highRiskDraft, withDrafts).allowed,
      isTrue,
    );
  });

  test('ToolRegistry.definitionsFor exposes only permitted tools', () {
    final registry = ToolRegistry();
    Future<ToolHandlerOutput> noop(
      Map<String, dynamic> _,
      ToolInvocationContext _,
    ) async => const ToolHandlerOutput.ok({});

    registry.register(
      RegisteredTool(
        permission: ToolPermission.read,
        definition: const ToolDefinition(
          name: 'list_tasks',
          description: 'read',
          parametersSchema: {'type': 'object'},
        ),
        handler: noop,
      ),
    );
    registry.register(
      RegisteredTool(
        permission: ToolPermission.draft,
        definition: const ToolDefinition(
          name: 'draft_create_task',
          description: 'draft',
          parametersSchema: {'type': 'object'},
        ),
        handler: noop,
      ),
    );

    final readOnlyDefs = registry.definitionsFor(
      policy,
      const PermissionContext(aiEnabled: true, appLocked: false),
    );
    expect(readOnlyDefs.map((d) => d.name), ['list_tasks']);

    final lockedDefs = registry.definitionsFor(
      policy,
      const PermissionContext(
        aiEnabled: true,
        appLocked: true,
        allowDraftTools: true,
      ),
    );
    expect(lockedDefs, isEmpty);
  });
}
