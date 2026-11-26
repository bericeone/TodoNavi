import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../../data/profile_paths.dart';
import '../providers/openai_compatible_provider.dart';

/// Quick-fill presets for common OpenAI-compatible providers.
class AiProviderPreset {
  const AiProviderPreset({
    required this.id,
    required this.labelEn,
    required this.labelZh,
    required this.baseUrl,
    required this.model,
    this.requiresApiKey = true,
  });

  final String id;
  final String labelEn;
  final String labelZh;
  final String baseUrl;
  final String model;
  final bool requiresApiKey;

  static const deepSeekChat = AiProviderPreset(
    id: 'deepseek-chat',
    labelEn: 'DeepSeek Chat',
    labelZh: 'DeepSeek (推荐)',
    baseUrl: 'https://api.deepseek.com/v1',
    model: 'deepseek-chat',
  );

  static const deepSeekReasoner = AiProviderPreset(
    id: 'deepseek-reasoner',
    labelEn: 'DeepSeek R1',
    labelZh: 'DeepSeek 深度思考',
    baseUrl: 'https://api.deepseek.com/v1',
    model: 'deepseek-reasoner',
  );

  static const qwen = AiProviderPreset(
    id: 'qwen',
    labelEn: 'Qwen (DashScope)',
    labelZh: '通义千问',
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    model: 'qwen-plus',
  );

  static const openAi = AiProviderPreset(
    id: 'openai',
    labelEn: 'OpenAI',
    labelZh: 'OpenAI',
    baseUrl: 'https://api.openai.com/v1',
    model: 'gpt-4o-mini',
  );

  static const ollama = AiProviderPreset(
    id: 'ollama',
    labelEn: 'Ollama (Local)',
    labelZh: 'Ollama 本地模型',
    baseUrl: 'http://localhost:11434/v1',
    model: 'qwen2.5:7b',
    requiresApiKey: false,
  );

  static const all = <AiProviderPreset>[
    deepSeekChat,
    deepSeekReasoner,
    qwen,
    openAi,
    ollama,
  ];
}

/// Non-secret AI preferences persisted in `<profile>/ai-settings.json`.
///
/// API keys are NEVER stored here; see [AiSecretStore].
class AiSettings {
  const AiSettings({
    this.enabled = false,
    this.baseUrl = 'https://api.deepseek.com/v1',
    this.model = 'deepseek-chat',
    this.proxy = '',
    this.dailyTokenBudget = 200000,
    this.sendNotes = false,
    this.streamToolCalls = true,
    this.disclosureAcceptedAt,
  });

  static const int currentVersion = 1;

  final bool enabled;
  final String baseUrl;
  final String model;
  final String proxy;
  final int dailyTokenBudget;
  final bool sendNotes;
  final bool streamToolCalls;
  final DateTime? disclosureAcceptedAt;

  bool get hasAcceptedDisclosure => disclosureAcceptedAt != null;

  AiSettings copyWith({
    bool? enabled,
    String? baseUrl,
    String? model,
    String? proxy,
    int? dailyTokenBudget,
    bool? sendNotes,
    bool? streamToolCalls,
    DateTime? disclosureAcceptedAt,
    bool clearDisclosure = false,
  }) => AiSettings(
    enabled: enabled ?? this.enabled,
    baseUrl: baseUrl ?? this.baseUrl,
    model: model ?? this.model,
    proxy: proxy ?? this.proxy,
    dailyTokenBudget: dailyTokenBudget ?? this.dailyTokenBudget,
    sendNotes: sendNotes ?? this.sendNotes,
    streamToolCalls: streamToolCalls ?? this.streamToolCalls,
    disclosureAcceptedAt: clearDisclosure
        ? null
        : (disclosureAcceptedAt ?? this.disclosureAcceptedAt),
  );

  /// Validates Base URL and optional proxy; returns an error message or null.
  String? validate() {
    try {
      OpenAiCompatibleProvider.normalizeEndpoint(baseUrl);
    } catch (error) {
      return error.toString();
    }
    if (model.trim().isEmpty) {
      return 'Model name is required.';
    }
    if (dailyTokenBudget < 0) {
      return 'Daily token budget must be zero or positive.';
    }
    final trimmedProxy = proxy.trim();
    if (trimmedProxy.isNotEmpty) {
      final candidate = trimmedProxy.contains('://')
          ? trimmedProxy
          : 'http://$trimmedProxy';
      final uri = Uri.tryParse(candidate);
      if (uri == null || uri.host.isEmpty || uri.port <= 0) {
        return 'Proxy must include host and port (e.g. http://127.0.0.1:7890).';
      }
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'version': currentVersion,
    'enabled': enabled,
    'baseUrl': baseUrl.trim(),
    'model': model.trim(),
    'proxy': proxy.trim(),
    'dailyTokenBudget': dailyTokenBudget,
    'sendNotes': sendNotes,
    'streamToolCalls': streamToolCalls,
    'disclosureAcceptedAtUtc': disclosureAcceptedAt?.toUtc().toIso8601String(),
  };

  factory AiSettings.fromJson(Object? source) {
    if (source is! Map<String, dynamic> ||
        source['version'] != currentVersion) {
      throw const FormatException('Unsupported AI settings format');
    }
    final enabled = source['enabled'];
    final baseUrl = source['baseUrl'];
    final model = source['model'];
    final proxy = source['proxy'] ?? '';
    final budget = source['dailyTokenBudget'] ?? 200000;
    final sendNotes = source['sendNotes'] ?? false;
    final streamToolCalls = source['streamToolCalls'] ?? true;
    final disclosureRaw = source['disclosureAcceptedAtUtc'];
    if (enabled is! bool ||
        baseUrl is! String ||
        model is! String ||
        proxy is! String ||
        budget is! int ||
        budget < 0 ||
        sendNotes is! bool ||
        streamToolCalls is! bool ||
        (disclosureRaw != null && disclosureRaw is! String)) {
      throw const FormatException('Invalid AI settings field');
    }
    final disclosure = disclosureRaw is String
        ? DateTime.parse(disclosureRaw).toUtc()
        : null;
    // Never allow enabled=true if disclosure was never accepted.
    return AiSettings(
      enabled: enabled && disclosure != null,
      baseUrl: baseUrl,
      model: model,
      proxy: proxy,
      dailyTokenBudget: budget,
      sendNotes: sendNotes,
      streamToolCalls: streamToolCalls,
      disclosureAcceptedAt: disclosure,
    );
  }
}

/// Atomic profile-scoped JSON store for [AiSettings].
///
/// Malformed or future-version files are never silently overwritten on load;
/// safe disabled defaults are returned instead.
class AiSettingsStore {
  AiSettingsStore(this.file);
  final File file;

  factory AiSettingsStore.forActiveProfile() => AiSettingsStore(
    File(path.join(ProfilePaths.activeDirectory().path, 'ai-settings.json')),
  );

  Future<AiSettings> load() async {
    if (!file.existsSync()) return const AiSettings();
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      return AiSettings.fromJson(decoded);
    } on FormatException {
      return const AiSettings();
    }
  }

  Future<void> save(AiSettings settings) async {
    file.parent.createSync(recursive: true);
    final temporary = File('${file.path}.tmp');
    temporary.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(settings.toJson()),
      flush: true,
    );
    temporary.renameSync(file.path);
  }
}
