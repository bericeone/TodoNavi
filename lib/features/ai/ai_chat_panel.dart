import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/changes/change_draft.dart';
import '../../ai/core/agent_run_state.dart';
import '../../ai/providers/model_provider.dart';
import '../../l10n/app_locale.dart';
import '../../theme/onetake_theme.dart';
import '../shared/onetake_controls.dart';
import '../shared/onetake_motion.dart';
import 'ai_change_preview.dart';
import 'ai_chat_controller.dart';
import 'navi_avatar.dart';
import 'navi_stage.dart';

/// Main workspace view for the optional, read-only (Phase 1) AI assistant.
class AiChatPanel extends ConsumerStatefulWidget {
  const AiChatPanel({super.key, required this.onOpenSettings});

  final Future<void> Function() onOpenSettings;

  @override
  ConsumerState<AiChatPanel> createState() => _AiChatPanelState();
}

class _AiChatPanelState extends ConsumerState<AiChatPanel> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  final _chatViewportKey = GlobalKey(debugLabel: 'ai-chat-viewport');
  final _latestReplyAnchorKey = GlobalKey(debugLabel: 'ai-latest-reply-anchor');
  NaviStageController? _naviStage;
  late final FocusNode _inputFocusNode = FocusNode(
    onKeyEvent: _handleInputKeyEvent,
  );
  int _lastMessageCount = 0;
  bool _inputFocused = false;

  @override
  void initState() {
    super.initState();
    _inputFocusNode.addListener(_onInputFocusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _naviStage = NaviStageScope.maybeOf(context);
  }

  void _onInputFocusChanged() {
    if (_inputFocused != _inputFocusNode.hasFocus && mounted) {
      setState(() => _inputFocused = _inputFocusNode.hasFocus);
    }
  }

  KeyEventResult _handleInputKeyEvent(FocusNode node, KeyEvent event) {
    final isEnter =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (isEnter &&
        !HardwareKeyboard.instance.isShiftPressed &&
        !_inputController.value.composing.isValid) {
      if (event is KeyDownEvent) {
        final chat = ref.read(aiChatControllerProvider);
        if (!chat.isRunning && !chat.isApplying) {
          _submit(chat);
        }
        return KeyEventResult.handled;
      }
      if (event is KeyRepeatEvent) {
        return KeyEventResult.handled;
      }
    }
    // Always let EditableText / DefaultTextEditingShortcuts handle Backspace,
    // Delete, arrows, and standard text editing keys natively.
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _naviStage?.unregisterReplyAnchor(_latestReplyAnchorKey);
    _naviStage?.setAiState(
      ready: false,
      locked: false,
      hasMessages: false,
      isRunning: false,
      inputFocused: false,
    );
    _inputFocusNode.removeListener(_onInputFocusChanged);
    _inputController.dispose();
    _scrollController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  Future<void> _openSettings(AiChatController chat) async {
    await widget.onOpenSettings();
    if (mounted) {
      await chat.reloadSettings();
    }
  }

  Future<void> _submit(AiChatController chat, [String? preset]) async {
    final text = (preset ?? _inputController.text).trim();
    if (text.isEmpty || chat.isRunning) return;
    if (preset == null) {
      _inputController.clear();
    }
    await chat.sendMessage(text);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _inspectPayload(List<ChatMessage> messages) {
    final ot = OnetakeTheme.of(context);
    final pretty = const JsonEncoder.withIndent('  ')
        .convert([for (final msg in messages) msg.toOpenAiJson()]);
    showOnetakeDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Last Request Payload (Local)', '本次发送给模型的内容（本地查看）')),
        content: SizedBox(
          width: 640,
          height: 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  'Exact messages sent on the last run. Your API key is never included in message payloads.',
                  '以下为最近一轮实际发送给模型的消息原文，不包含 API Key。',
                ),
                style: TextStyle(fontSize: 12.5, color: ot.mute),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ot.ground,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: ot.hairline),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      pretty,
                      style: ot.monoStyle.copyWith(
                        fontSize: 12,
                        color: ot.ink,
                        height: 1.45,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: pretty));
              Navigator.pop(dialogContext);
            },
            child: Text(tr('Copy JSON', '复制 JSON')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr('Close', '关闭')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(aiChatControllerProvider);
    final ot = OnetakeTheme.of(context);

    final hasAssistantReply = chat.messages.any((m) => !m.isUser);
    _naviStage?.setAiState(
      ready: chat.settingsLoaded && chat.isReady,
      locked: chat.isLocked,
      hasMessages: hasAssistantReply,
      isRunning: chat.isRunning,
      inputFocused: _inputFocused,
    );
    if (hasAssistantReply) {
      _naviStage?.registerReplyAnchor(_latestReplyAnchorKey, _chatViewportKey);
    } else {
      _naviStage?.unregisterReplyAnchor(_latestReplyAnchorKey);
    }

    if (chat.messages.length != _lastMessageCount) {
      _lastMessageCount = chat.messages.length;
      _scrollToBottom();
    }

    if (chat.isLocked) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline, size: 36, color: ot.mute),
            const SizedBox(height: 10),
            Text(
              tr(
                'AI Assistant is hidden while the app is locked.',
                '应用已锁定，AI 助手内容已自动隐藏。',
              ),
              style: TextStyle(color: ot.mute),
            ),
          ],
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final showCenteredHero =
        chat.settingsLoaded && chat.isReady && chat.messages.isEmpty;
    final showFloatingBottomComposer =
        chat.settingsLoaded && chat.isReady && chat.messages.isNotEmpty;

    return Container(
      color: ot.ground,
      child: Stack(
        children: [
          // Ambient Gemini-style aurora glow (borderless, zero hard edges).
          Positioned.fill(
            child: IgnorePointer(
              child: _AuroraAmbientBackdrop(
                isDark: isDark,
                active: _inputFocused || chat.isRunning,
                centered: showCenteredHero,
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(context, chat, ot),
              Expanded(
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 300),
                  switchInCurve: const Cubic(0.22, 1.08, 0.36, 1.0),
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: CurvedAnimation(
                      parent: animation,
                      curve: Curves.easeOutCubic,
                    ),
                    child: ScaleTransition(
                      scale: Tween<double>(
                        begin: 0.98,
                        end: 1.0,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: !chat.settingsLoaded
                      ? const Center(
                          key: ValueKey('ai-loading'),
                          child: CircularProgressIndicator(),
                        )
                      : !chat.isReady
                      ? KeyedSubtree(
                          key: const ValueKey('ai-setup'),
                          child: _buildSetupGuide(context, chat, ot),
                        )
                      : showCenteredHero
                      ? KeyedSubtree(
                          key: const ValueKey('ai-hero'),
                          child: _buildEmptyState(context, chat, ot),
                        )
                      : KeyedSubtree(
                          key: const ValueKey('ai-messages'),
                          child: _buildMessageList(context, chat, ot),
                        ),
                ),
              ),
            ],
          ),
          if (showFloatingBottomComposer)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Soft feather fade to keep scrolled text legible without hiding the aurora glow.
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              ot.ground.withValues(alpha: 0.0),
                              ot.ground.withValues(alpha: 0.52),
                              ot.ground.withValues(alpha: 0.78),
                            ],
                            stops: const [0.0, 0.45, 1.0],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Luminous bottom aurora wash right behind the floating capsule.
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: const Alignment(0.0, 1.15),
                            radius: 1.1,
                            colors: [
                              (isDark
                                      ? const Color(0xFF3B6BFF)
                                      : const Color(0xFF60A5FA))
                                  .withValues(alpha: isDark ? 0.28 : 0.30),
                              (isDark
                                      ? const Color(0xFF7C5CFF)
                                      : const Color(0xFF93C5FD))
                                  .withValues(alpha: isDark ? 0.14 : 0.18),
                              Colors.transparent,
                            ],
                            stops: const [0.0, 0.55, 1.0],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 26, 20, 20),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 760),
                        child: NaviOrbitStage(
                          isHero: false,
                          active: _inputFocused || chat.isRunning,
                          naviBaseSize: 44,
                          child: _buildFloatingComposer(context, chat, ot),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    AiChatController chat,
    OnetakeTheme ot,
  ) {
    final usage = chat.todayUsage;
    final cny = chat.todayEstimatedCny;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 20, 14),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.auto_awesome_rounded, size: 20, color: ot.accent),
              const SizedBox(width: 9),
              Text(
                tr('AI Assistant', 'AI 助手'),
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w600, color: ot.ink),
              ),
              const SizedBox(width: 10),
              if (chat.settings.enabled)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: ot.cardSurface,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: ot.hairline),
                  ),
                  child: Text(
                    chat.settings.model,
                    style: ot.monoStyle.copyWith(
                      fontSize: 11.5,
                      color: ot.mute,
                    ),
                  ),
                ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: ot.accentSoft,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  tr('Draft & Confirm', '草案确认'),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: ot.accent,
                  ),
                ),
              ),
            ],
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            children: [
              if (usage.totalTokens > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: ot.cardSurface,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: ot.hairline),
                  ),
                  child: Text(
                    cny > 0
                        ? '${usage.totalTokens} tok · ~¥${cny.toStringAsFixed(4)}'
                        : '${usage.totalTokens} tok',
                    style: ot.monoStyle.copyWith(
                      fontSize: 11.5,
                      color: ot.mute,
                    ),
                  ),
                ),
              if (chat.lastSentMessages.isNotEmpty)
                OnetakePressScale(
                  child: IconButton(
                    key: const ValueKey('ai-inspect-payload-button'),
                    tooltip: tr('Inspect sent payload', '查看本次发送内容'),
                    onPressed: () => _inspectPayload(chat.lastSentMessages),
                    icon: Icon(Icons.code_outlined, size: 19, color: ot.mute),
                  ),
                ),
              if (chat.messages.isNotEmpty)
                OnetakePressScale(
                  child: IconButton(
                    key: const ValueKey('ai-clear-session-button'),
                    tooltip: tr('Clear session', '清空会话'),
                    onPressed: chat.clearSession,
                    icon: Icon(
                      Icons.delete_sweep_outlined,
                      size: 19,
                      color: ot.mute,
                    ),
                  ),
                ),
              OnetakePressScale(
                child: OutlinedButton.icon(
                  key: const ValueKey('ai-header-settings-button'),
                  onPressed: () => _openSettings(chat),
                  icon: const Icon(Icons.tune_outlined, size: 16),
                  label: Text(tr('AI Settings', 'AI 设置')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSetupGuide(
    BuildContext context,
    AiChatController chat,
    OnetakeTheme ot,
  ) {
    final needsEnable = !chat.settings.enabled;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: ot.cardSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: ot.hairline),
              boxShadow: ot.cardShadows,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.auto_awesome_outlined, size: 28, color: ot.accent),
                const SizedBox(height: 12),
                Text(
                  needsEnable
                      ? tr('Enable your optional AI Assistant', '启用可选 AI 计划助手')
                      : tr('Add your API key to start', '配置 API Key 即可开始'),
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w600, color: ot.ink),
                ),
                const SizedBox(height: 8),
                Text(
                  needsEnable
                      ? tr(
                          'TodoNavi stays offline by default. Turn on AI in Settings and enter a DeepSeek, OpenAI-compatible, or local Ollama endpoint. AI can read your tasks and calendar to advise you, and can never modify data without your confirmation.',
                          'TodoNavi 默认完全离线。在设置中启用 AI 并填入 DeepSeek（或任意 OpenAI 兼容 / 本地 Ollama 接口）即可使用。AI 会基于你的真实任务和日程提供建议，且永远不能未经确认修改数据。',
                        )
                      : tr(
                          'AI is enabled for ${chat.settings.baseUrl}, but no API key is saved in Windows Credential Manager yet.',
                          '已启用 AI（${chat.settings.baseUrl}），但尚未在 Windows 凭据管理器中保存 API Key。',
                        ),
                  style: TextStyle(color: ot.mute, height: 1.5),
                ),
                const SizedBox(height: 18),
                OnetakePressScale(
                  child: FilledButton.icon(
                    key: const ValueKey('ai-open-settings-button'),
                    onPressed: () => _openSettings(chat),
                    icon: const Icon(Icons.settings_outlined, size: 17),
                    label: Text(tr('Open AI Settings', '前往 AI 设置')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    AiChatController chat,
    OnetakeTheme ot,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final starters = [
      (tr('What should I focus on today?', '今天我应该先做什么？'), Icons.today_outlined),
      (
        tr('Summarize my tasks and calendar for this week', '帮我梳理一下本周的日程和任务安排'),
        Icons.calendar_month_outlined,
      ),
      (
        tr('Which open tasks have upcoming deadlines?', '哪些未完成任务快到截止日期了？'),
        Icons.flag_outlined,
      ),
    ];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 48),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                tr('What can I help you plan?', '需要我为你做些什么？'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                  letterSpacing: -0.4,
                  color: ot.ink,
                ),
              ),
              const SizedBox(height: 26),
              NaviOrbitStage(
                isHero: true,
                active: _inputFocused || chat.isRunning,
                naviBaseSize: 58,
                child: _buildFloatingComposer(context, chat, ot),
              ),
              const SizedBox(height: 22),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (prompt, icon) in starters)
                    OnetakePressScale(
                      child: ActionChip(
                        backgroundColor: isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.white.withValues(alpha: 0.72),
                        side: BorderSide(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.10)
                              : ot.hairline.withValues(alpha: 0.75),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        avatar: Icon(icon, size: 15, color: ot.accent),
                        label: Text(
                          prompt,
                          style: TextStyle(fontSize: 12.5, color: ot.ink),
                        ),
                        onPressed: () => _submit(chat, prompt),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessageList(
    BuildContext context,
    AiChatController chat,
    OnetakeTheme ot,
  ) {
    final latestAssistantIndex = chat.messages.lastIndexWhere((m) => !m.isUser);
    return ListView.separated(
      key: _chatViewportKey,
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 164),
      itemCount: chat.messages.length,
      separatorBuilder: (_, _) => const SizedBox(height: 22),
      itemBuilder: (context, index) {
        final entry = chat.messages[index];
        final isLatestAssistant = index == latestAssistantIndex;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Align(
              alignment: entry.isUser
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
              child: _ChatMessageEntrance(
                key: ValueKey('msg-entrance-${entry.id}'),
                isUser: entry.isUser,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: entry.isUser ? 560 : 760,
                  ),
                  child: entry.isUser
                      ? _UserBubble(entry: entry, ot: ot)
                      : _AssistantCard(
                          entry: entry,
                          ot: ot,
                          modelName: chat.settings.model,
                          isLatestAssistant: isLatestAssistant,
                          replyAnchorKey: isLatestAssistant
                              ? _latestReplyAnchorKey
                              : null,
                          onConfirmDraft:
                              (selected, {required highRiskConfirmed}) =>
                                  chat.confirmDraft(
                                    entry.id,
                                    selected,
                                    highRiskConfirmed: highRiskConfirmed,
                                  ),
                          onRejectDraft: () => chat.rejectDraft(entry.id),
                          onUndoDraft: () => chat.undoDraft(entry.id),
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFloatingComposer(
    BuildContext context,
    AiChatController chat,
    OnetakeTheme ot,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final active = _inputFocused || chat.isRunning;

    final capsuleColor = isDark
        ? const Color(0xFF1F2127)
        : Colors.white.withValues(alpha: 0.94);
    final primaryGlow = isDark
        ? const Color(0xFF4F7CFF)
        : const Color(0xFF60A5FA);
    final secondaryGlow = isDark
        ? const Color(0xFF8B5CF6)
        : const Color(0xFF818CF8);
    final rimColor = active
        ? primaryGlow.withValues(alpha: isDark ? 0.42 : 0.45)
        : (isDark
              ? Colors.white.withValues(alpha: 0.09)
              : Colors.white.withValues(alpha: 0.90));

    return AnimatedContainer(
      duration: reduced ? Duration.zero : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.fromLTRB(18, 12, 12, 10),
      decoration: BoxDecoration(
        color: capsuleColor,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: rimColor, width: 1),
        boxShadow: [
          // Soft Gemini-like ambient halo radiating around the capsule.
          BoxShadow(
            color: primaryGlow.withValues(
              alpha: active ? (isDark ? 0.28 : 0.30) : (isDark ? 0.14 : 0.18),
            ),
            blurRadius: active ? 34 : 24,
            spreadRadius: active ? 2 : 0,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: secondaryGlow.withValues(
              alpha: active ? (isDark ? 0.20 : 0.18) : (isDark ? 0.09 : 0.10),
            ),
            blurRadius: active ? 46 : 30,
            spreadRadius: active ? 3 : 0,
            offset: const Offset(-10, 4),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.06),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('ai-chat-input'),
            focusNode: _inputFocusNode,
            controller: _inputController,
            minLines: 1,
            maxLines: 5,
            readOnly: chat.isRunning,
            style: TextStyle(color: ot.ink, fontSize: 14.5, height: 1.45),
            decoration: InputDecoration(
              hintText: tr(
                'Ask TodoNavi AI… (Enter to send, Shift+Enter for newline)',
                '问问 TodoNavi AI…（Enter 发送，Shift+Enter 换行）',
              ),
              hintStyle: TextStyle(
                color: ot.mute.withValues(alpha: 0.85),
                fontSize: 14.5,
              ),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              filled: false,
              fillColor: Colors.transparent,
              hoverColor: Colors.transparent,
              isDense: true,
              contentPadding: const EdgeInsets.fromLTRB(2, 4, 6, 8),
            ),
          ),
          Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => _openSettings(chat),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : primaryGlow.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.auto_awesome_outlined,
                        size: 13.5,
                        color: primaryGlow,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        chat.settings.model,
                        style: ot.monoStyle.copyWith(
                          fontSize: 11.5,
                          color: ot.mute,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              AnimatedSwitcher(
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                switchInCurve: const Cubic(0.22, 1.18, 0.36, 1.0),
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => ScaleTransition(
                  scale: Tween<double>(
                    begin: 0.72,
                    end: 1.0,
                  ).animate(animation),
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: chat.isRunning
                    ? _SpringActionCircle(
                        key: const ValueKey('ai-stop-wrap'),
                        buttonKey: const ValueKey('ai-chat-stop-button'),
                        tooltip: tr('Stop', '停止'),
                        color: ot.errorSoft,
                        iconColor: ot.error,
                        icon: Icons.stop_rounded,
                        onTap: chat.cancelRun,
                      )
                    : _SpringActionCircle(
                        key: const ValueKey('ai-send-wrap'),
                        buttonKey: const ValueKey('ai-chat-send-button'),
                        tooltip: tr('Send', '发送'),
                        color: primaryGlow,
                        iconColor: Colors.white,
                        icon: Icons.arrow_upward_rounded,
                        glowColor: primaryGlow,
                        onTap: () => _submit(chat),
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Soft borderless radial aurora backdrop inspired by Gemini's luminous canvas.
class _AuroraAmbientBackdrop extends StatelessWidget {
  const _AuroraAmbientBackdrop({
    required this.isDark,
    required this.active,
    required this.centered,
  });

  final bool isDark;
  final bool active;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = reduced
        ? Duration.zero
        : const Duration(milliseconds: 420);

    final primary = isDark ? const Color(0xFF2B5BFF) : const Color(0xFF60A5FA);
    final secondary = isDark
        ? const Color(0xFF6D4CFF)
        : const Color(0xFF818CF8);
    final mist = isDark ? const Color(0xFF1D9BF0) : const Color(0xFF7DD3FC);

    return AnimatedOpacity(
      duration: duration,
      curve: Curves.easeOutCubic,
      opacity: active ? 1.0 : 0.78,
      child: Stack(
        children: [
          // Main bottom luminous wash
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: centered
                      ? const Alignment(0.0, 0.15)
                      : const Alignment(0.0, 1.05),
                  radius: centered ? 0.95 : 1.05,
                  colors: [
                    primary.withValues(alpha: isDark ? 0.24 : 0.26),
                    secondary.withValues(alpha: isDark ? 0.12 : 0.13),
                    Colors.transparent,
                  ],
                  stops: const [0.0, 0.45, 1.0],
                ),
              ),
            ),
          ),
          // Secondary offset cyan-indigo shimmer on bottom-right
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: centered
                      ? const Alignment(0.45, 0.35)
                      : const Alignment(0.55, 1.0),
                  radius: 0.80,
                  colors: [
                    mist.withValues(alpha: isDark ? 0.14 : 0.20),
                    Colors.transparent,
                  ],
                  stops: const [0.0, 1.0],
                ),
              ),
            ),
          ),
          // Soft violet counterpart on bottom-left
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: centered
                      ? const Alignment(-0.45, 0.25)
                      : const Alignment(-0.55, 1.0),
                  radius: 0.78,
                  colors: [
                    secondary.withValues(alpha: isDark ? 0.15 : 0.16),
                    Colors.transparent,
                  ],
                  stops: const [0.0, 1.0],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Organic spring entrance for newly appended chat bubbles (plays once per message ID).
class _ChatMessageEntrance extends StatefulWidget {
  const _ChatMessageEntrance({
    super.key,
    required this.isUser,
    required this.child,
  });

  final bool isUser;
  final Widget child;

  @override
  State<_ChatMessageEntrance> createState() => _ChatMessageEntranceState();
}

class _ChatMessageEntranceState extends State<_ChatMessageEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );

  late final Animation<double> _scale = Tween<double>(begin: 0.94, end: 1.0)
      .animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Cubic(0.22, 1.12, 0.36, 1.0),
        ),
      );

  late final Animation<Offset> _slide =
      Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero).animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Cubic(0.22, 1.10, 0.36, 1.0),
        ),
      );

  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.0, 0.65, curve: Curves.easeOutCubic),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(
        position: _slide,
        child: ScaleTransition(
          scale: _scale,
          alignment: widget.isUser
              ? Alignment.bottomRight
              : Alignment.bottomLeft,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Circular Send/Stop action button with gentle hover lift and natural spring press.
class _SpringActionCircle extends StatefulWidget {
  const _SpringActionCircle({
    super.key,
    required this.buttonKey,
    required this.tooltip,
    required this.color,
    required this.iconColor,
    required this.icon,
    required this.onTap,
    this.glowColor,
  });

  final Key buttonKey;
  final String tooltip;
  final Color color;
  final Color iconColor;
  final IconData icon;
  final VoidCallback onTap;
  final Color? glowColor;

  @override
  State<_SpringActionCircle> createState() => _SpringActionCircleState();
}

class _SpringActionCircleState extends State<_SpringActionCircle> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final scale = _pressed
        ? 0.90
        : _hovered
        ? 1.06
        : 1.0;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: Listener(
        onPointerDown: (_) => setState(() => _pressed = true),
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: AnimatedScale(
          scale: reduced ? 1.0 : scale,
          duration: reduced
              ? Duration.zero
              : (_pressed
                    ? const Duration(milliseconds: 90)
                    : const Duration(milliseconds: 260)),
          curve: _pressed
              ? Curves.easeOutCubic
              : const Cubic(0.22, 1.22, 0.36, 1.0),
          child: Tooltip(
            message: widget.tooltip,
            child: AnimatedContainer(
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: widget.glowColor == null
                    ? null
                    : [
                        BoxShadow(
                          color: widget.glowColor!.withValues(
                            alpha: _hovered ? 0.45 : 0.28,
                          ),
                          blurRadius: _hovered ? 14 : 9,
                          offset: const Offset(0, 2),
                        ),
                      ],
              ),
              child: Material(
                color: widget.color,
                shape: const CircleBorder(),
                child: InkWell(
                  key: widget.buttonKey,
                  customBorder: const CircleBorder(),
                  onTap: widget.onTap,
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: Icon(widget.icon, size: 19, color: widget.iconColor),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.entry, required this.ot});

  final AiChatEntry entry;
  final OnetakeTheme ot;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = isDark ? const Color(0xFF262A36) : const Color(0xFFEAF2FF);
    final rim = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : const Color(0xFF60A5FA).withValues(alpha: 0.28);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 11),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(20),
          topRight: Radius.circular(20),
          bottomLeft: Radius.circular(20),
          bottomRight: Radius.circular(6),
        ),
        border: Border.all(color: rim, width: 1),
        boxShadow: [
          BoxShadow(
            color: (isDark ? Colors.black : const Color(0xFF3B82F6)).withValues(
              alpha: isDark ? 0.22 : 0.08,
            ),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: SelectableText(
        entry.text,
        style: TextStyle(color: ot.ink, fontSize: 14.5, height: 1.5),
      ),
    );
  }
}

class _AssistantCard extends StatefulWidget {
  const _AssistantCard({
    required this.entry,
    required this.ot,
    required this.modelName,
    required this.isLatestAssistant,
    this.replyAnchorKey,
    required this.onConfirmDraft,
    required this.onRejectDraft,
    required this.onUndoDraft,
  });

  final AiChatEntry entry;
  final OnetakeTheme ot;
  final String modelName;
  final bool isLatestAssistant;
  final GlobalKey? replyAnchorKey;
  final Future<void> Function(
    ChangeDraft selected, {
    required bool highRiskConfirmed,
  })
  onConfirmDraft;
  final VoidCallback onRejectDraft;
  final Future<void> Function() onUndoDraft;

  @override
  State<_AssistantCard> createState() => _AssistantCardState();
}

class _AssistantCardState extends State<_AssistantCard> {
  bool _showReasoning = false;
  bool _copied = false;

  void _copyReply(String text) {
    Clipboard.setData(ClipboardData(text: text));
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final ot = widget.ot;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final usage = entry.usage;
    final cny = usage?.estimateDeepSeekCny(widget.modelName);

    final sparkleStart = isDark
        ? const Color(0xFF5B8CFF)
        : const Color(0xFF3B82F6);
    final codeBg = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : Colors.white.withValues(alpha: 0.72);
    final subtleRim = isDark
        ? Colors.white.withValues(alpha: 0.09)
        : ot.hairline.withValues(alpha: 0.8);

    final stage = NaviStageScope.maybeOf(context);
    final hostedLiveNavi =
        stage != null &&
        !Platform.environment.containsKey('FLUTTER_TEST') &&
        !reduced;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Single living Navi lands beside the latest reply and dances while speaking;
        // earlier replies display a subtle pastel starlight dot (no duplicate Navis).
        if (hostedLiveNavi)
          widget.isLatestAssistant
              ? SizedBox(key: widget.replyAnchorKey, width: 44, height: 44)
              : SizedBox(
                  width: 44,
                  height: 28,
                  child: Center(
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: isDark
                              ? const [Color(0xFFF5D0FE), Color(0xFF818CF8)]
                              : const [Color(0xFFC084FC), Color(0xFF6366F1)],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color:
                                (isDark
                                        ? const Color(0xFFF0ABFC)
                                        : const Color(0xFF818CF8))
                                    .withValues(alpha: 0.45),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
        else
          Padding(
            padding: const EdgeInsets.only(top: 0),
            child: NaviAvatar(size: 40, active: entry.isStreaming),
          ),
        const SizedBox(width: 12),
        Expanded(
          child: AnimatedSize(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (entry.toolTrace.isNotEmpty ||
                    entry.activeTools.isNotEmpty) ...[
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final item in entry.toolTrace)
                        _ToolBadge(entry: item, ot: ot),
                      if (entry.isStreaming)
                        for (final tool in entry.activeTools)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3.5,
                            ),
                            decoration: BoxDecoration(
                              color: sparkleStart.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 11,
                                  height: 11,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.8,
                                    color: sparkleStart,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  tool,
                                  style: ot.monoStyle.copyWith(
                                    fontSize: 11,
                                    color: sparkleStart,
                                  ),
                                ),
                              ],
                            ),
                          ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                if (entry.reasoning.isNotEmpty) ...[
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () =>
                        setState(() => _showReasoning = !_showReasoning),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _showReasoning
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 16,
                            color: ot.mute,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            tr('Thinking process', '深度思考过程'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: ot.mute,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showReasoning)
                    Container(
                      margin: const EdgeInsets.only(top: 4, bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: codeBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: subtleRim),
                      ),
                      child: SelectableText(
                        entry.reasoning,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: ot.mute,
                          height: 1.5,
                        ),
                      ),
                    ),
                ],
                if (entry.text.isNotEmpty)
                  MarkdownBody(
                    data: entry.text,
                    selectable: true,
                    styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context))
                        .copyWith(
                          p: TextStyle(
                            color: ot.ink,
                            fontSize: 14.5,
                            height: 1.62,
                          ),
                          listBullet: TextStyle(
                            color: sparkleStart,
                            fontSize: 14.5,
                          ),
                          code: ot.monoStyle.copyWith(
                            fontSize: 12.5,
                            color: ot.ink,
                            backgroundColor: codeBg,
                          ),
                          codeblockDecoration: BoxDecoration(
                            color: codeBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: subtleRim),
                          ),
                          blockquoteDecoration: BoxDecoration(
                            color: codeBg,
                            borderRadius: const BorderRadius.horizontal(
                              right: Radius.circular(10),
                            ),
                            border: Border(
                              left: BorderSide(color: sparkleStart, width: 3),
                            ),
                          ),
                          tableBorder: TableBorder.all(
                            color: subtleRim,
                            width: 1,
                          ),
                          tableCellsPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                        ),
                  )
                else if (entry.isStreaming)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: sparkleStart,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          tr('Thinking…', '思考中…'),
                          style: TextStyle(fontSize: 13.5, color: ot.mute),
                        ),
                      ],
                    ),
                  ),
                if (entry.error case final error?) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: ot.errorSoft,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: ot.error.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      _localizedRunError(error),
                      style: TextStyle(fontSize: 12.5, color: ot.error),
                    ),
                  ),
                ],
                if (entry.draft case final draft?)
                  AiChangePreview(
                    draft: draft,
                    status: entry.draftStatus,
                    statusMessage: entry.draftStatusMessage,
                    onConfirm: widget.onConfirmDraft,
                    onReject: widget.onRejectDraft,
                    onUndo: widget.onUndoDraft,
                  ),
                if (!entry.isStreaming &&
                    (entry.text.isNotEmpty || usage != null)) ...[
                  const SizedBox(height: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (entry.text.isNotEmpty)
                        Tooltip(
                          message: _copied
                              ? tr('Copied', '已复制')
                              : tr('Copy reply', '复制回复'),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => _copyReply(entry.text),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                _copied
                                    ? Icons.check_rounded
                                    : Icons.content_copy_rounded,
                                size: 14,
                                color: _copied ? ot.success : ot.mute,
                              ),
                            ),
                          ),
                        ),
                      if (usage != null) ...[
                        if (entry.text.isNotEmpty) const SizedBox(width: 8),
                        Text(
                          _usageCaption(usage, cny),
                          style: ot.monoStyle.copyWith(
                            fontSize: 11,
                            color: ot.mute.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _usageCaption(ModelUsage usage, double? cny) {
    final parts = <String>[
      '${usage.totalTokens} tokens',
      if (usage.promptCacheHitTokens != null && usage.promptCacheHitTokens! > 0)
        tr(
          'cache ${usage.promptCacheHitTokens}',
          '缓存命中 ${usage.promptCacheHitTokens}',
        ),
      if (cny != null) '~¥${cny.toStringAsFixed(4)}',
    ];
    return parts.join(' · ');
  }

  String _localizedRunError(ModelError error) => switch (error.type) {
    ModelErrorType.auth => tr(
      'Authentication failed (401/403). Check your API key in AI Settings.',
      '鉴权失败（401/403），请在 AI 设置中检查 API Key。',
    ),
    ModelErrorType.rateLimit => tr(
      'Rate limited or daily token budget reached. (${error.message})',
      '触发限流或已达到每日 Token 预算上限。（${error.message}）',
    ),
    ModelErrorType.timeout => tr(
      'Request timed out. Check network or proxy settings.',
      '请求超时，请检查网络连接或代理配置。',
    ),
    ModelErrorType.network => tr(
      'Network error. Check Base URL and proxy settings.',
      '网络异常，请检查接口地址与代理设置。',
    ),
    ModelErrorType.server => tr(
      'Model provider server error (${error.statusCode ?? '5xx'}).',
      '模型服务商暂时异常（${error.statusCode ?? '5xx'}）。',
    ),
    ModelErrorType.cancelled => tr('Stopped.', '已停止生成。'),
    ModelErrorType.invalidResponse => tr(
      'Unexpected model response: ${error.message}',
      '模型响应异常：${error.message}',
    ),
  };
}

class _ToolBadge extends StatelessWidget {
  const _ToolBadge({required this.entry, required this.ot});

  final ToolTraceEntry entry;
  final OnetakeTheme ot;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: entry.ok
            ? (isDark
                  ? Colors.white.withValues(alpha: 0.06)
                  : Colors.white.withValues(alpha: 0.72))
            : ot.errorSoft,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: entry.ok
              ? (isDark
                    ? Colors.white.withValues(alpha: 0.10)
                    : ot.hairline.withValues(alpha: 0.8))
              : ot.error.withValues(alpha: 0.35),
        ),
      ),
      child: Text(
        '${entry.toolName} ${entry.ok ? '✓' : '✕'} ${entry.elapsed.inMilliseconds}ms',
        style: ot.monoStyle.copyWith(
          fontSize: 11,
          color: entry.ok ? ot.mute : ot.error,
        ),
      ),
    );
  }
}
