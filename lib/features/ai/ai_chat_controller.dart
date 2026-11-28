import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../../ai/changes/apply_service.dart';
import '../../ai/changes/change_draft.dart';
import '../../ai/changes/undo_service.dart';
import '../../ai/context/context_builder.dart';
import '../../ai/core/agent_loop.dart';
import '../../ai/core/agent_run_state.dart';
import '../../ai/core/permission_policy.dart';
import '../../ai/core/tool_executor.dart';
import '../../ai/core/tool_registry.dart';
import '../../ai/core/usage_meter.dart';
import '../../ai/providers/model_provider.dart';
import '../../ai/providers/openai_compatible_provider.dart';
import '../../ai/providers/proxy_http_client.dart';
import '../../ai/storage/ai_operation_log.dart';
import '../../ai/storage/ai_secret_store.dart';
import '../../ai/storage/ai_settings_store.dart';
import '../../ai/tools/draft_tools.dart';
import '../../ai/tools/read_tools.dart';
import '../../app/app_controller.dart';
import '../../app/privacy_manager.dart';
import '../../app/sound_service.dart';
import '../../l10n/app_locale.dart';
import '../settings/privacy_dialog.dart';
import 'ai_change_preview.dart';
import 'ai_settings_page.dart';

/// Immutable UI chat entry stored in memory only.
class AiChatEntry {
  const AiChatEntry({
    required this.id,
    required this.isUser,
    required this.text,
    required this.createdAt,
    this.reasoning = '',
    this.activeTools = const [],
    this.toolTrace = const [],
    this.usage,
    this.error,
    this.draft,
    this.draftStatus = AiDraftUiStatus.pending,
    this.draftStatusMessage,
    this.sentMessages = const [],
    this.isStreaming = false,
  });

  final String id;
  final bool isUser;
  final String text;
  final DateTime createdAt;
  final String reasoning;
  final List<String> activeTools;
  final List<ToolTraceEntry> toolTrace;
  final ModelUsage? usage;
  final ModelError? error;
  final ChangeDraft? draft;
  final AiDraftUiStatus draftStatus;
  final String? draftStatusMessage;
  final List<ChatMessage> sentMessages;
  final bool isStreaming;

  AiChatEntry copyWith({
    String? text,
    String? reasoning,
    List<String>? activeTools,
    List<ToolTraceEntry>? toolTrace,
    ModelUsage? usage,
    ModelError? error,
    bool clearError = false,
    ChangeDraft? draft,
    AiDraftUiStatus? draftStatus,
    String? draftStatusMessage,
    List<ChatMessage>? sentMessages,
    bool? isStreaming,
  }) => AiChatEntry(
    id: id,
    isUser: isUser,
    text: text ?? this.text,
    createdAt: createdAt,
    reasoning: reasoning ?? this.reasoning,
    activeTools: activeTools ?? this.activeTools,
    toolTrace: toolTrace ?? this.toolTrace,
    usage: usage ?? this.usage,
    error: clearError ? null : (error ?? this.error),
    draft: draft ?? this.draft,
    draftStatus: draftStatus ?? this.draftStatus,
    draftStatusMessage: draftStatusMessage ?? this.draftStatusMessage,
    sentMessages: sentMessages ?? this.sentMessages,
    isStreaming: isStreaming ?? this.isStreaming,
  );
}

final aiChatControllerProvider = ChangeNotifierProvider<AiChatController>((
  ref,
) {
  final appController = ref.read(appControllerProvider);
  PrivacyManager? privacy;
  try {
    privacy = ref.read(privacyManagerProvider);
  } catch (_) {
    privacy = null;
  }
  final controller = AiChatController(
    appController: appController,
    privacyManager: privacy,
  );
  ref.onDispose(controller.dispose);
  return controller;
});

/// Coordinates in-memory AI chat sessions, settings reload, lock enforcement,
/// streaming [AgentLoop] runs, and confirmed [ApplyService] / [UndoService] execution.
class AiChatController extends ChangeNotifier {
  AiChatController({
    required this.appController,
    this.privacyManager,
    AiSettingsStore? settingsStore,
    AiSecretStore? secretStore,
    AiOperationLog? operationLog,
    this.providerFactory,
    DateTime Function()? clock,
  }) : _settingsStore = settingsStore ?? AiSettingsStore.forActiveProfile(),
       _secretStore = secretStore ?? SecureAiSecretStore.forActiveProfile(),
       _operationLog = operationLog ?? AiOperationLog.forActiveProfile(),
       _clock = clock ?? DateTime.now,
       _usageMeter = UsageMeter(clock: clock) {
    privacyManager?.addListener(_onPrivacyChanged);
    unawaited(reloadSettings());
  }

  final AppController appController;
  final PrivacyManager? privacyManager;
  final AiSettingsStore _settingsStore;
  final AiSecretStore _secretStore;
  final AiOperationLog _operationLog;
  final AiProviderFactory? providerFactory;
  final DateTime Function() _clock;
  final UsageMeter _usageMeter;

  static const Uuid _uuid = Uuid();

  AiSettings _settings = const AiSettings();
  bool _settingsLoaded = false;
  bool _hasApiKey = false;
  bool _running = false;
  bool _applying = false;
  ModelCancelToken? _activeCancelToken;
  final List<AiChatEntry> _messages = [];
  List<ChatMessage> _lastSentMessages = const [];

  AiSettings get settings => _settings;
  bool get settingsLoaded => _settingsLoaded;
  bool get hasApiKey => _hasApiKey;
  bool get isRunning => _running;
  bool get isApplying => _applying;
  bool get isLocked => privacyManager?.locked ?? false;
  List<AiChatEntry> get messages => List.unmodifiable(_messages);
  List<ChatMessage> get lastSentMessages =>
      List.unmodifiable(_lastSentMessages);
  ModelUsage get todayUsage => _usageMeter.todayUsage;
  double get todayEstimatedCny => _usageMeter.todayEstimatedCny;

  bool get isLocalhostEndpoint {
    try {
      final uri = OpenAiCompatibleProvider.normalizeEndpoint(_settings.baseUrl);
      return uri.host == 'localhost' || uri.host == '127.0.0.1';
    } catch (_) {
      return false;
    }
  }

  bool get isReady =>
      _settings.enabled &&
      _settings.hasAcceptedDisclosure &&
      (_hasApiKey || isLocalhostEndpoint) &&
      !isLocked;

  Future<void> reloadSettings() async {
    try {
      final loaded = await _settingsStore.load();
      final key = await _secretStore.readApiKey();
      _settings = loaded;
      _hasApiKey = key != null && key.trim().isNotEmpty;
    } catch (_) {
      _settings = const AiSettings();
      _hasApiKey = false;
    } finally {
      _settingsLoaded = true;
      notifyListeners();
    }
  }

  void _onPrivacyChanged() {
    if (isLocked) {
      cancelRun();
      _messages.clear();
      _lastSentMessages = const [];
    }
    notifyListeners();
  }

  void cancelRun() {
    _activeCancelToken?.cancel();
  }

  void clearSession() {
    if (_applying) return;
    cancelRun();
    _messages.clear();
    _lastSentMessages = const [];
    notifyListeners();
  }

  Future<void> sendMessage(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty || _running || _applying) return;
    await reloadSettings();
    if (isLocked || !_settings.enabled) return;

    final apiKey = (await _secretStore.readApiKey())?.trim() ?? '';
    if (apiKey.isEmpty && !isLocalhostEndpoint) {
      _hasApiKey = false;
      notifyListeners();
      return;
    }

    final now = _clock();
    final userEntry = AiChatEntry(
      id: _uuid.v4(),
      isUser: true,
      text: text,
      createdAt: now,
    );
    final assistantId = _uuid.v4();
    final assistantPlaceholder = AiChatEntry(
      id: assistantId,
      isUser: false,
      text: '',
      createdAt: now,
      isStreaming: true,
    );

    final historyMessages = <ChatMessage>[
      const ContextBuilder().buildSystemMessage(
        AppControllerReadDataSource(appController),
        now: now,
      ),
      for (final item in _messages)
        if (item.isUser)
          ChatMessage.user(item.text)
        else if (item.text.trim().isNotEmpty)
          ChatMessage.assistant(content: item.text),
      ChatMessage.user(text),
    ];

    _messages.add(userEntry);
    _messages.add(assistantPlaceholder);
    _running = true;
    final cancelToken = ModelCancelToken();
    _activeCancelToken = cancelToken;
    notifyListeners();

    final config = ModelRequestConfig(
      baseUrl: _settings.baseUrl,
      apiKey: apiKey,
      model: _settings.model,
      streamToolCalls: _settings.streamToolCalls,
    );

    http.Client? ownedClient;
    try {
      final ModelProvider provider;
      if (providerFactory != null) {
        provider = providerFactory!(config, _settings.proxy);
      } else {
        ownedClient = createAiHttpClient(proxy: _settings.proxy);
        provider = OpenAiCompatibleProvider(
          config: config,
          client: ownedClient,
        );
      }

      final readSource = AppControllerReadDataSource(appController);
      final draftBuilder = ChangeDraftBuilder(clock: _clock);
      final registry = ToolRegistry();
      registerReadTools(registry, readSource);
      registerDraftTools(registry, readSource, draftBuilder);
      final executor = ToolExecutor(registry: registry);
      final loop = AgentLoop(
        provider: provider,
        registry: registry,
        executor: executor,
        usageMeter: _usageMeter,
        clock: _clock,
        modelName: _settings.model,
      );

      await for (final snapshot in loop.run(
        messages: historyMessages,
        permissionContext: () => PermissionContext(
          aiEnabled: _settings.enabled,
          appLocked: isLocked,
          allowDraftTools: true,
        ),
        sendNotes: _settings.sendNotes,
        dailyTokenBudget: _settings.dailyTokenBudget,
        draftBuilder: draftBuilder,
        cancelToken: cancelToken,
      )) {
        if (isLocked) break;
        _lastSentMessages = snapshot.sentMessages;
        _updateEntry(
          assistantId,
          (entry) => entry.copyWith(
            text: snapshot.text,
            reasoning: snapshot.reasoning,
            activeTools: snapshot.activeTools,
            toolTrace: snapshot.toolTrace,
            usage: snapshot.usage,
            error: snapshot.error,
            clearError: snapshot.error == null,
            draft: snapshot.draft,
            draftStatus: snapshot.draft != null
                ? AiDraftUiStatus.pending
                : entry.draftStatus,
            sentMessages: snapshot.sentMessages,
            isStreaming: !snapshot.isTerminal,
          ),
        );
      }
    } finally {
      ownedClient?.close();
      if (_activeCancelToken == cancelToken) {
        _activeCancelToken = null;
      }
      _running = false;
      if (!isLocked) {
        _updateEntry(
          assistantId,
          (entry) => entry.copyWith(isStreaming: false),
        );
        final finished = _messages
            .where((m) => m.id == assistantId)
            .firstOrNull;
        if (finished?.error != null) {
          SoundService.instance.play(AppSound.puzzleError);
        }
      }
      notifyListeners();
    }
  }

  /// Applies a user-confirmed [selectedDraft] bound to its exact `(id, contentHash)`.
  Future<void> confirmDraft(
    String messageId,
    ChangeDraft selectedDraft, {
    required bool highRiskConfirmed,
  }) async {
    if (_applying || isLocked) return;
    _applying = true;
    _updateEntry(
      messageId,
      (entry) => entry.copyWith(
        draftStatus: AiDraftUiStatus.applying,
        draftStatusMessage: '',
      ),
    );
    try {
      final service = ApplyService(
        controller: appController,
        operationLog: _operationLog,
        clock: _clock,
      );
      final result = await service.apply(
        draft: selectedDraft,
        expectedDraftId: selectedDraft.id,
        expectedContentHash: selectedDraft.contentHash,
        highRiskConfirmed: highRiskConfirmed,
      );
      if (result.ok) {
        SoundService.instance.play(AppSound.puzzleSolved);
        _updateEntry(
          messageId,
          (entry) => entry.copyWith(
            draftStatus: AiDraftUiStatus.applied,
            draftStatusMessage: tr(
              'Applied ${selectedDraft.items.length} change(s) successfully.',
              '已成功执行 ${selectedDraft.items.length} 项变更。',
            ),
          ),
        );
      } else {
        SoundService.instance.play(AppSound.puzzleError);
        _updateEntry(
          messageId,
          (entry) => entry.copyWith(
            draftStatus: AiDraftUiStatus.failed,
            draftStatusMessage:
                result.errorMessage ??
                tr('Could not apply changes.', '无法执行变更，请重试。'),
          ),
        );
      }
    } finally {
      _applying = false;
      notifyListeners();
    }
  }

  void rejectDraft(String messageId) {
    if (_applying) return;
    _updateEntry(
      messageId,
      (entry) => entry.copyWith(
        draftStatus: AiDraftUiStatus.rejected,
        draftStatusMessage: tr(
          'Changes discarded. Nothing was modified.',
          '已拒绝本次草案，未做任何修改。',
        ),
      ),
    );
  }

  Future<void> undoDraft(String messageId) async {
    if (_applying || isLocked) return;
    final entry = _messages.where((m) => m.id == messageId).firstOrNull;
    final draft = entry?.draft;
    if (draft == null) return;
    _applying = true;
    notifyListeners();
    try {
      final undo = UndoService(
        controller: appController,
        operationLog: _operationLog,
        clock: _clock,
      );
      final result = await undo.undo(draft.id);
      if (result.ok) {
        SoundService.instance.play(AppSound.fairyHeal);
        _updateEntry(
          messageId,
          (e) => e.copyWith(
            draftStatus: AiDraftUiStatus.undone,
            draftStatusMessage: tr('Changes have been undone.', '已撤销本次 AI 变更。'),
          ),
        );
      } else {
        SoundService.instance.play(AppSound.puzzleError);
        _updateEntry(
          messageId,
          (e) => e.copyWith(
            draftStatusMessage:
                result.errorMessage ??
                tr('Could not undo changes.', '无法撤销本次变更。'),
          ),
        );
      }
    } finally {
      _applying = false;
      notifyListeners();
    }
  }

  void _updateEntry(String id, AiChatEntry Function(AiChatEntry) transform) {
    final index = _messages.indexWhere((m) => m.id == id);
    if (index < 0) return;
    _messages[index] = transform(_messages[index]);
    notifyListeners();
  }

  @override
  void dispose() {
    cancelRun();
    privacyManager?.removeListener(_onPrivacyChanged);
    super.dispose();
  }
}
