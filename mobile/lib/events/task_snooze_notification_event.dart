import 'package:flutter/material.dart';
import 'package:sophie/main.dart';
import 'package:sophie/models/task.dart';
import 'package:sophie/screens/snooze_picker_screen.dart';
import 'package:sophie/services/storage.dart';
import 'package:sophie/services/task_events.dart';

class TaskSnoozeNotificationEvent extends TaskEvent {
  final int alarmId;
  final String taskId;
  final String body;

  TaskSnoozeNotificationEvent({
    required this.alarmId,
    required this.taskId,
    required this.body,
  });

  @override
  String get type => 'task_snooze_notification';

  @override
  Map<String, dynamic> toJson() {
    return {
      ...super.toJson(),
      'alarmId': alarmId,
      'taskId': taskId,
      'body': body,
    };
  }

  factory TaskSnoozeNotificationEvent.fromJson(Map<String, dynamic> m) {
    return TaskSnoozeNotificationEvent(
      alarmId: m['alarmId'] as int,
      taskId: m['taskId'] as String,
      body: m['body'] as String,
    );
  }

  @override
  Future<void> onApply(
    BuildContext context,
    List<Task> tasks,
    Function setState,
  ) async {
    final result = await navigatorKey.currentState?.push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            SnoozePickerScreen(alarmId: alarmId, taskId: taskId, body: body),
      ),
    );

    if (result == true) {
      await Storage.taskEvents.removeEvent(eventId);
    }
  }
}
