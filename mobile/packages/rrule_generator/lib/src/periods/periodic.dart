import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rrule_generator/localizations/text_delegate.dart';
import 'package:rrule_generator/src/pickers/helpers.dart';
import 'package:rrule_generator/src/periods/period.dart';

import '../rrule_generator_config.dart';

class Periodic extends StatelessWidget implements Period {
  @override
  final RRuleGeneratorConfig config;
  @override
  final RRuleTextDelegate textDelegate;
  @override
  final void Function() onChange;
  @override
  final String initialRRule;
  @override
  final DateTime initialDate;

  final periodNotifier = ValueNotifier(const TimeOfDay(hour: 1, minute: 0));

  Periodic(
    this.config,
    this.textDelegate,
    this.onChange,
    this.initialRRule,
    this.initialDate, {
    super.key,
  }) {
    if (initialRRule.contains('FREQ=MINUTELY')) handleInitialRRule();
  }

  @override
  String getRRule() {
    final totalMinutes =
        (periodNotifier.value.hour * 60) + periodNotifier.value.minute;
    return 'FREQ=MINUTELY;INTERVAL=${totalMinutes > 0 ? totalMinutes : 1}';
  }

  @override
  void handleInitialRRule() {
    final match = RegExp(r'INTERVAL=(\d+)').firstMatch(initialRRule);
    final totalMinutes = match == null ? null : int.tryParse(match.group(1)!);
    if (totalMinutes == null || totalMinutes < 1) return;

    final hours = (totalMinutes ~/ 60).clamp(0, 23);
    final minutes = totalMinutes % 60;
    periodNotifier.value = TimeOfDay(hour: hours, minute: minutes);
  }

  Future<void> _pickPeriod(BuildContext context) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: periodNotifier.value,
    );
    if (picked == null) return;

    periodNotifier.value = picked;
    onChange();
  }

  @override
  Widget build(BuildContext context) {
    return buildElement(
      title: textDelegate.every,
      style: config.labelStyle,
      child: ValueListenableBuilder(
        valueListenable: periodNotifier,
        builder: (context, period, child) {
          final now = DateTime.now();
          final preview = DateFormat.Hm().format(
            DateTime(now.year, now.month, now.day, period.hour, period.minute),
          );

          return OutlinedButton(
            onPressed: () => _pickPeriod(context),
            style: config.datePickerStyle.datePickerButtonStyle,
            child: Text(
              preview,
              style: config.datePickerStyle.datePickerTextStyle,
            ),
          );
        },
      ),
    );
  }
}
