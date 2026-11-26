import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

class WeekStartMaterialLocalizations extends DefaultMaterialLocalizations {
  const WeekStartMaterialLocalizations(this.firstWeekday);

  final int firstWeekday;

  @override
  int get firstDayOfWeekIndex => firstWeekday % 7;
}

class WeekStartMaterialLocalizationsZh extends MaterialLocalizationZhHans {
  const WeekStartMaterialLocalizationsZh({
    required this.firstWeekday,
    required super.fullYearFormat,
    required super.compactDateFormat,
    required super.shortDateFormat,
    required super.mediumDateFormat,
    required super.longDateFormat,
    required super.yearMonthFormat,
    required super.shortMonthDayFormat,
    required super.decimalFormat,
    required super.twoDigitZeroPaddedFormat,
  });

  final int firstWeekday;

  @override
  int get firstDayOfWeekIndex => firstWeekday % 7;
}

class WeekStartLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const WeekStartLocalizationsDelegate(this.firstWeekday);

  final int firstWeekday;

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'zh';

  @override
  Future<MaterialLocalizations> load(Locale locale) {
    if (locale.languageCode == 'zh') {
      return GlobalMaterialLocalizations.delegate.load(locale).then((_) {
        const name = 'zh_CN';
        final effective = intl.DateFormat.localeExists(name) ? name : 'zh';
        return WeekStartMaterialLocalizationsZh(
          firstWeekday: firstWeekday,
          fullYearFormat: intl.DateFormat.y(effective),
          compactDateFormat: intl.DateFormat.yMd(effective),
          shortDateFormat: intl.DateFormat.yMMMd(effective),
          mediumDateFormat: intl.DateFormat.MMMEd(effective),
          longDateFormat: intl.DateFormat.yMMMMEEEEd(effective),
          yearMonthFormat: intl.DateFormat.yMMMM(effective),
          shortMonthDayFormat: intl.DateFormat.MMMd(effective),
          decimalFormat: intl.NumberFormat.decimalPattern(effective),
          twoDigitZeroPaddedFormat: intl.NumberFormat('00', effective),
        );
      });
    }
    return SynchronousFuture<MaterialLocalizations>(
      WeekStartMaterialLocalizations(firstWeekday),
    );
  }

  @override
  bool shouldReload(covariant WeekStartLocalizationsDelegate old) =>
      old.firstWeekday != firstWeekday;
}
