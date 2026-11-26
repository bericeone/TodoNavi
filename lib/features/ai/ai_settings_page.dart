import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../ai/providers/model_provider.dart';
import '../../ai/providers/openai_compatible_provider.dart';
import '../../ai/providers/proxy_http_client.dart';
import '../../ai/storage/ai_secret_store.dart';
import '../../ai/storage/ai_settings_store.dart';
import '../../l10n/app_locale.dart';
import '../../theme/onetake_theme.dart';
import '../shared/onetake_controls.dart';
import '../shared/onetake_motion.dart';

typedef AiProviderFactory = ModelProvider Function(
  ModelRequestConfig config,
  String proxy,
);

/// Settings page for configuring the optional, default-off AI assistant
/// (DeepSeek / OpenAI-compatible Chat Completions).
class AiSettingsPage extends StatefulWidget {
  const AiSettingsPage({
    super.key,
    this.settingsStore,
    this.secretStore,
    this.providerFactory,
    this.onSettingsChanged,
  });

  final AiSettingsStore? settingsStore;
  final AiSecretStore? secretStore;
  final AiProviderFactory? providerFactory;
  final ValueChanged<AiSettings>? onSettingsChanged;

  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends State<AiSettingsPage> {
  late final AiSettingsStore _settingsStore =
      widget.settingsStore ?? AiSettingsStore.forActiveProfile();
  late final AiSecretStore _secretStore =
      widget.secretStore ?? SecureAiSecretStore.forActiveProfile();

  final _baseUrlController = TextEditingController();
  final _modelController = TextEditingController();
  final _apiKeyController = TextEditingController();
  final _proxyController = TextEditingController();
  final _budgetController = TextEditingController();

  AiSettings _settings = const AiSettings();
  bool _loading = true;
  bool _hasSavedKey = false;
  bool _obscureKey = true;
  bool _saving = false;
  bool _testing = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final settings = await _settingsStore.load();
      final savedKey = await _secretStore.readApiKey();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _baseUrlController.text = settings.baseUrl;
        _modelController.text = settings.model;
        _proxyController.text = settings.proxy;
        _budgetController.text = settings.dailyTokenBudget.toString();
        _hasSavedKey = savedKey != null && savedKey.trim().isNotEmpty;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _statusMessage = tr('Could not load AI settings.', '无法加载 AI 设置。');
        _statusIsError = true;
      });
    }
  }

  @override
  void dispose() {
    _baseUrlController.dispose();
    _modelController.dispose();
    _apiKeyController.dispose();
    _proxyController.dispose();
    _budgetController.dispose();
    super.dispose();
  }

  AiSettings _draftSettings({bool? enabled, DateTime? disclosureAcceptedAt}) {
    final budget = int.tryParse(_budgetController.text.trim()) ?? -1;
    return _settings.copyWith(
      enabled: enabled,
      baseUrl: _baseUrlController.text.trim(),
      model: _modelController.text.trim(),
      proxy: _proxyController.text.trim(),
      dailyTokenBudget: budget,
      disclosureAcceptedAt: disclosureAcceptedAt,
    );
  }

  Future<void> _toggleEnabled(bool value) async {
    if (!value) {
      final next = _draftSettings(enabled: false);
      await _persistSettings(next);
      return;
    }
    DateTime? acceptedAt = _settings.disclosureAcceptedAt;
    if (acceptedAt == null) {
      final agreed = await _showDisclosureDialog();
      if (agreed != true || !mounted) return;
      acceptedAt = DateTime.now().toUtc();
    }
    final next = _draftSettings(
      enabled: true,
      disclosureAcceptedAt: acceptedAt,
    );
    await _persistSettings(next);
  }

  Future<bool?> _showDisclosureDialog() {
    var acknowledged = false;
    final endpoint = _baseUrlController.text.trim().isEmpty
        ? _settings.baseUrl
        : _baseUrlController.text.trim();
    return showOnetakeDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(tr('Enable AI Assistant?', '启用 AI 助手？')),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(
                    'TodoNavi is offline-first. Enabling the optional AI assistant sends data outside this device:',
                    'TodoNavi 默认离线运行。启用可选 AI 助手后，将在你主动提问时向外部发送数据：',
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  tr(
                    '• Target server: $endpoint\n'
                        '• Data sent: your prompt and the minimal task/calendar fields needed to answer (task notes stay off by default).\n'
                        '• Billing: model API fees are charged by your chosen provider to your API key.\n'
                        '• Safety: AI can never directly modify your data; every change requires your explicit confirmation.',
                    '• 发送目标：$endpoint\n'
                        '• 发送范围：你的提问及回答所需的最小任务/日程字段（任务备注默认不发送）。\n'
                        '• 费用说明：模型 API 费用由服务商按你的 API Key 计费。\n'
                        '• 安全边界：AI 永远不能直接修改数据，所有改动都需你预览并确认。',
                  ),
                  style: Theme.of(dialogContext).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: acknowledged,
                  onChanged: (v) =>
                      setDialogState(() => acknowledged = v ?? false),
                  title: Text(
                    tr(
                      'I understand the data egress and API billing terms.',
                      '我已了解上述数据外发范围与 API 计费说明。',
                    ),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr('Cancel', '取消')),
            ),
            FilledButton(
              onPressed: acknowledged
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
              child: Text(tr('Enable AI', '确认启用')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _persistSettings(AiSettings next) async {
    final validationError = next.validate();
    if (validationError != null) {
      setState(() {
        _statusMessage = validationError;
        _statusIsError = true;
      });
      return;
    }
    setState(() {
      _saving = true;
      _statusMessage = null;
    });
    try {
      await _settingsStore.save(next);
      final typedKey = _apiKeyController.text.trim();
      if (typedKey.isNotEmpty) {
        await _secretStore.writeApiKey(typedKey);
        _apiKeyController.clear();
        _hasSavedKey = true;
      }
      if (!mounted) return;
      setState(() {
        _settings = next;
        _statusMessage = tr('AI settings saved.', 'AI 设置已保存。');
        _statusIsError = false;
      });
      widget.onSettingsChanged?.call(next);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _statusMessage = tr('Could not save AI settings.', '无法保存 AI 设置。');
        _statusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clearKey() async {
    await _secretStore.deleteApiKey();
    _apiKeyController.clear();
    if (!mounted) return;
    setState(() {
      _hasSavedKey = false;
      _statusMessage = tr(
        'API key removed from secure storage.',
        '已从安全存储中清除 API Key。',
      );
      _statusIsError = false;
    });
  }

  Future<void> _testConnection() async {
    final draft = _draftSettings();
    final validationError = draft.validate();
    if (validationError != null) {
      setState(() {
        _statusMessage = validationError;
        _statusIsError = true;
      });
      return;
    }
    final typedKey = _apiKeyController.text.trim();
    final apiKey = typedKey.isNotEmpty
        ? typedKey
        : (await _secretStore.readApiKey()) ?? '';
    final isLocalhost =
        OpenAiCompatibleProvider.normalizeEndpoint(draft.baseUrl).host ==
            'localhost' ||
        OpenAiCompatibleProvider.normalizeEndpoint(draft.baseUrl).host ==
            '127.0.0.1';
    if (apiKey.isEmpty && !isLocalhost) {
      setState(() {
        _statusMessage = tr(
          'Enter or save an API key before testing this endpoint.',
          '请先输入或保存 API Key 再测试连接。',
        );
        _statusIsError = true;
      });
      return;
    }

    setState(() {
      _testing = true;
      _statusMessage = tr('Testing connection…', '正在测试连接…');
      _statusIsError = false;
    });

    final config = ModelRequestConfig(
      baseUrl: draft.baseUrl,
      apiKey: apiKey,
      model: draft.model,
      maxTokens: 8,
      timeout: const Duration(seconds: 20),
      streamToolCalls: draft.streamToolCalls,
    );

    http.Client? ownedClient;
    try {
      final ModelProvider provider;
      if (widget.providerFactory != null) {
        provider = widget.providerFactory!(config, draft.proxy);
      } else {
        ownedClient = createAiHttpClient(proxy: draft.proxy);
        provider = OpenAiCompatibleProvider(
          config: config,
          client: ownedClient,
        );
      }
      final stopwatch = Stopwatch()..start();
      final response = await provider.complete(
        messages: const [ChatMessage.user('Reply with OK.')],
      );
      stopwatch.stop();
      if (!mounted) return;
      final tokens = response.usage?.totalTokens;
      setState(() {
        _statusMessage = tr(
          'Connection succeeded (${stopwatch.elapsedMilliseconds} ms${tokens != null ? ' · $tokens tokens' : ''}).',
          '连接成功（${stopwatch.elapsedMilliseconds} ms${tokens != null ? ' · $tokens tokens' : ''}）。',
        );
        _statusIsError = false;
      });
    } on ModelError catch (error) {
      if (!mounted) return;
      setState(() {
        _statusMessage = _localizedError(error);
        _statusIsError = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _statusMessage = tr(
          'Connection test failed unexpectedly.',
          '连接测试失败，请检查网络或配置。',
        );
        _statusIsError = true;
      });
    } finally {
      ownedClient?.close();
      if (mounted) setState(() => _testing = false);
    }
  }

  String _localizedError(ModelError error) => switch (error.type) {
    ModelErrorType.auth => tr(
      'Authentication failed (401/403). Check your API key.',
      '鉴权失败（401/403），请检查 API Key 是否正确。',
    ),
    ModelErrorType.rateLimit => tr(
      'Rate limited (429). Please wait and try again.',
      '请求频率受限（429），请稍后再试。',
    ),
    ModelErrorType.timeout => tr(
      'Request timed out. Check network or proxy settings.',
      '连接超时，请检查网络或代理设置。',
    ),
    ModelErrorType.network => tr(
      'Network error. Check Base URL and proxy.',
      '网络异常，请检查接口地址与代理配置。',
    ),
    ModelErrorType.server => tr(
      'Provider server error (${error.statusCode ?? '5xx'}).',
      '服务商暂时异常（${error.statusCode ?? '5xx'}）。',
    ),
    ModelErrorType.invalidResponse => tr(
      'Invalid provider response: ${error.message}',
      '响应格式异常：${error.message}',
    ),
    ModelErrorType.cancelled => tr('Cancelled.', '已取消。'),
  };

  void _applyPreset(AiProviderPreset preset) {
    setState(() {
      _baseUrlController.text = preset.baseUrl;
      _modelController.text = preset.model;
      _statusMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: ot.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
            side: BorderSide(color: ot.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                tr('Enable AI Assistant', '启用 AI 助手'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                tr(
                  'Off by default. Zero network requests are sent while disabled.',
                  '默认关闭。关闭时应用不会发起任何 AI 网络请求。',
                ),
              ),
              value: _settings.enabled,
              onChanged: _saving ? null : _toggleEnabled,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          tr('Provider Presets', '常用模型预设'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in AiProviderPreset.all)
              OnetakePressScale(
                child: ActionChip(
                  label: Text(tr(preset.labelEn, preset.labelZh)),
                  onPressed: () => _applyPreset(preset),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        OnetakeFocusRing(
          child: TextField(
            key: const ValueKey('ai-base-url-field'),
            controller: _baseUrlController,
            decoration: InputDecoration(
              labelText: tr('Base URL (OpenAI-compatible)', '接口地址（OpenAI 兼容）'),
              hintText: 'https://api.deepseek.com/v1',
              helperText: tr(
                'HTTPS required (HTTP allowed only for localhost / Ollama).',
                '仅支持 HTTPS（仅本机 localhost / Ollama 允许 HTTP）。',
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        OnetakeFocusRing(
          child: TextField(
            key: const ValueKey('ai-model-field'),
            controller: _modelController,
            decoration: InputDecoration(
              labelText: tr('Model', '模型名称'),
              hintText: 'deepseek-chat',
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: OnetakeFocusRing(
                child: TextField(
                  key: const ValueKey('ai-api-key-field'),
                  controller: _apiKeyController,
                  obscureText: _obscureKey,
                  decoration: InputDecoration(
                    labelText: tr('API Key', 'API Key'),
                    hintText: _hasSavedKey
                        ? tr(
                            'Saved securely (leave blank to keep)',
                            '已安全保存（留空保持不变）',
                          )
                        : 'sk-...',
                    helperText: _hasSavedKey
                        ? tr(
                            'Stored in Windows Credential Manager; excluded from backups & exports.',
                            '已存于 Windows 凭据管理器，绝不进入备份或设置导出。',
                          )
                        : tr(
                            'Stored locally in Windows Credential Manager only.',
                            '仅存于本机 Windows 凭据管理器，不会写入配置文件。',
                          ),
                    suffixIcon: IconButton(
                      tooltip: _obscureKey
                          ? tr('Show key', '显示密钥')
                          : tr('Hide key', '隐藏密钥'),
                      onPressed: () =>
                          setState(() => _obscureKey = !_obscureKey),
                      icon: Icon(
                        _obscureKey
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (_hasSavedKey) ...[
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: OutlinedButton(
                  key: const ValueKey('ai-clear-key-button'),
                  onPressed: _saving ? null : _clearKey,
                  child: Text(tr('Clear', '清除')),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OnetakeFocusRing(
                child: TextField(
                  key: const ValueKey('ai-proxy-field'),
                  controller: _proxyController,
                  decoration: InputDecoration(
                    labelText: tr('HTTP Proxy (optional)', 'HTTP 代理（可选）'),
                    hintText: 'http://127.0.0.1:7890',
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 170,
              child: OnetakeFocusRing(
                child: TextField(
                  key: const ValueKey('ai-budget-field'),
                  controller: _budgetController,
                  keyboardType: TextInputType.number,
                  style: ot.monoStyle.copyWith(color: ot.ink, fontSize: 13.5),
                  decoration: InputDecoration(
                    labelText: tr('Daily Token Cap', '每日 Token 上限'),
                    hintText: '200000',
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('Allow sending task notes', '允许向模型发送任务备注')),
          subtitle: Text(
            tr(
              'Off by default to keep private notes local.',
              '默认关闭，保护备注中的敏感信息仅留在本地。',
            ),
          ),
          value: _settings.sendNotes,
          onChanged: (v) =>
              setState(() => _settings = _settings.copyWith(sendNotes: v)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('Stream tool calls', '流式工具调用')),
          subtitle: Text(
            tr(
              'Turn off if a custom provider does not support streamed tool calls.',
              'DeepSeek 默认支持；如自定义小模型流式工具异常可关闭以降级为非流式。',
            ),
          ),
          value: _settings.streamToolCalls,
          onChanged: (v) => setState(
            () => _settings = _settings.copyWith(streamToolCalls: v),
          ),
        ),
        if (_statusMessage != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: _statusIsError ? ot.errorSoft : ot.accentSoft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: (_statusIsError ? ot.error : ot.accent).withValues(
                  alpha: 0.35,
                ),
              ),
            ),
            child: Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 12.5,
                color: _statusIsError ? ot.error : ot.ink,
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            OnetakePressScale(
              child: OutlinedButton.icon(
                key: const ValueKey('ai-test-connection-button'),
                onPressed: _testing ? null : _testConnection,
                icon: const Icon(Icons.bolt_outlined, size: 17),
                label: Text(
                  _testing
                      ? tr('Testing…', '测试中…')
                      : tr('Test Connection', '测试连接'),
                ),
              ),
            ),
            const Spacer(),
            OnetakePressScale(
              child: FilledButton.icon(
                key: const ValueKey('ai-save-settings-button'),
                onPressed: _saving
                    ? null
                    : () => _persistSettings(_draftSettings()),
                icon: const Icon(Icons.save_outlined, size: 17),
                label: Text(tr('Save AI Settings', '保存 AI 设置')),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
