import 'package:flutter/material.dart';

final firstSkyTime = DateTime.utc(1800);
final lastSkyTime = DateTime.utc(2050, 12, 31, 23, 59, 59);

DateTime boundedSkyTime(DateTime time) {
  if (time.isBefore(firstSkyTime)) return firstSkyTime;
  if (time.isAfter(lastSkyTime)) return lastSkyTime;
  return time.toUtc();
}

/// The chart always labels times UTC, independent of the device time zone.
Future<DateTime?> pickSkyTime(BuildContext context, DateTime mapTime) async {
  final initial = boundedSkyTime(mapTime);
  final date = await showDatePicker(
    context: context,
    initialDate: DateTime(initial.year, initial.month, initial.day),
    firstDate: DateTime(1800),
    lastDate: DateTime(2050, 12, 31),
    initialEntryMode: DatePickerEntryMode.input,
    helpText: 'Sky date (UTC)',
  );
  if (!context.mounted || date == null) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
    helpText: 'Sky time (UTC)',
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
  );
  return time == null
      ? null
      : DateTime.utc(date.year, date.month, date.day, time.hour, time.minute);
}
