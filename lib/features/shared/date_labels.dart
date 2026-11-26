import 'package:flutter/material.dart';

String localDayLabel(BuildContext context, String isoDate) =>
    MaterialLocalizations.of(context)
        .formatCompactDate(DateTime.parse(isoDate));

String localDateTimeLabel(BuildContext context, DateTime value) {
  final format = MaterialLocalizations.of(context);
  final local = value.toLocal();
  final date = format.formatCompactDate(local);
  final time = format.formatTimeOfDay(TimeOfDay.fromDateTime(local));
  return '$date $time';
}
