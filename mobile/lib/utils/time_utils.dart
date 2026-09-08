import 'package:flutter/material.dart';

class TimeUtils {
  static String pad(int n) => n.toString().padLeft(2, '0');

  static String durationToTime(Duration d) =>
      '${pad(d.inHours)}:${pad(d.inMinutes.remainder(60))}:00';

  static String formatHm(DateTime dt) => '${pad(dt.hour)}:${pad(dt.minute)}';

  static Duration timeToDuration(String timeBeforeStr) {
    final parts = timeBeforeStr.split(':');
    if (parts.length != 3) {
      throw Exception('Invalid time format: $timeBeforeStr');
    }
    final hours = int.parse(parts[0]);
    final minutes = int.parse(parts[1]);
    return Duration(hours: hours, minutes: minutes);
  }

  static Future<DateTime?> pickDateAndTime(
    String helpText,
    BuildContext context,
    DateTime initialDate,
  ) async {
    final date = await showDatePicker(
      helpText: helpText,
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(initialDate.year - 1),
      lastDate: DateTime(initialDate.year + 5),
    );
    if (date == null || !context.mounted) return null;

    final time = await showTimePicker(
      helpText: helpText,
      context: context,
      initialTime: TimeOfDay.fromDateTime(initialDate),
    );

    if (time == null || !context.mounted) return null;

    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  static String formatTimeUntil(DateTime dateTime) {
    final now = DateTime.now();
    // dateTime always has 0 seconds/milliseconds, so match that on now
    final nowTrimmed = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
    );
    final duration = dateTime.difference(nowTrimmed);

    if (duration.inDays >= 1) {
      final days = duration.inDays;
      final hours = duration.inHours.remainder(24);
      final daysPart = '$days ${days == 1 ? 'day' : 'days'}';
      if (hours == 0) return daysPart;
      return '$daysPart $hours ${hours == 1 ? 'hour' : 'hours'}';
    }

    if (duration.inHours >= 1) {
      final hours = duration.inHours;
      final minutes = duration.inMinutes.remainder(60);
      final hoursPart = '$hours ${hours == 1 ? 'hour' : 'hours'}';
      if (minutes == 0) return hoursPart;
      return '$hoursPart $minutes ${minutes == 1 ? 'minute' : 'minutes'}';
    }

    final minutes = duration.inMinutes.clamp(1, 59);
    return '$minutes ${minutes == 1 ? 'minute' : 'minutes'}';
  }
}
