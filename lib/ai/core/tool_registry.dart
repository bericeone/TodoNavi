import '../providers/model_provider.dart';
import 'permission_policy.dart';

/// Per-invocation runtime context passed to a [ToolHandler].
class ToolInvocationContext {
  const ToolInvocationContext({
    required this.now,
    required this.sendNotes,
    required this.cancelToken,
  });

  final DateTime now;
  final bool sendNotes;
  final ModelCancelToken cancelToken;
}

/// Raw structured output returned by a [ToolHandler] before envelope encoding.
class ToolHandlerOutput {
  const ToolHandlerOutput.ok(
    this.data, {
    this.truncated = false,
    this.nextCursor,
  }) : ok = true,
       errorCode = null,
       errorMessage = null;

  const ToolHandlerOutput.error({required String code, required String message})
    : ok = false,
      data = null,
      truncated = false,
      nextCursor = null,
      errorCode = code,
      errorMessage = message;

  final bool ok;
  final Object? data;
  final bool truncated;
  final String? nextCursor;
  final String? errorCode;
  final String? errorMessage;
}

typedef ToolHandler = Future<ToolHandlerOutput> Function(
  Map<String, dynamic> arguments,
  ToolInvocationContext context,
);

/// Registered tool declaration paired with its permission tier and handler.
class RegisteredTool {
  const RegisteredTool({
    required this.definition,
    required this.permission,
    required this.handler,
  });

  final ToolDefinition definition;
  final ToolPermission permission;
  final ToolHandler handler;

  String get name => definition.name;
}

/// Registry of tools exposed to [AgentLoop] and executed by [ToolExecutor].
class ToolRegistry {
  final Map<String, RegisteredTool> _tools = {};

  void register(RegisteredTool tool) {
    if (_tools.containsKey(tool.name)) {
      throw StateError('Tool "${tool.name}" is already registered.');
    }
    _tools[tool.name] = tool;
  }

  RegisteredTool? lookup(String name) => _tools[name];

  Iterable<RegisteredTool> get all => _tools.values;

  /// Returns OpenAI tool definitions allowed under [policy] and [context].
  List<ToolDefinition> definitionsFor(
    PermissionPolicy policy,
    PermissionContext context,
  ) => [
    for (final tool in _tools.values)
      if (policy.checkTool(tool.permission, context).allowed) tool.definition,
  ];
}
