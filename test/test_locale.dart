import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/l10n/app_locale.dart';

void useEnglishTestLocale() {
  setUp(() {
    final previousLanguage = AppLocale.current;
    AppLocale.current = AppLanguage.en;
    addTearDown(() => AppLocale.current = previousLanguage);
  });
}
