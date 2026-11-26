import '../../l10n/app_locale.dart';
import '../providers/model_provider.dart';
import '../tools/read_tools.dart';
import '../tools/tool_result_codec.dart';
import 'system_prompt.dart';

/// Builds the per-run system prompt message from [AiReadDataSource] and local clock.
class ContextBuilder {
  const ContextBuilder({this.userRules});

  final String? userRules;

  ChatMessage buildSystemMessage(AiReadDataSource dataSource, {DateTime? now}) {
    final localNow = (now ?? DateTime.now()).toLocal();
    final isZh = dataSource.language == AppLanguage.zh;
    final content = AiSystemPrompt.render(
      isZh: isZh,
      nowLocal: ToolResultCodec.formatLocalDateTimeWithOffset(localNow),
      weekday: ToolResultCodec.weekdayName(localNow.weekday, zh: isZh),
      timezone: localNow.timeZoneName,
      utcOffset: ToolResultCodec.formatUtcOffset(localNow.timeZoneOffset),
      weekStart: ToolResultCodec.weekdayName(dataSource.firstWeekday, zh: isZh),
      locale: isZh ? 'zh-CN' : 'en-US',
      availabilityConfigured: !dataSource.availability.isEmpty,
      userRules: userRules,
    );
    return ChatMessage.system(content);
  }
}
