import 'package:flutter/cupertino.dart';
import 'package:sophie/models/task.dart';
import 'package:sophie/services/alert_notifications.dart';
import 'package:sophie/services/storage.dart';
import 'package:sophie/services/task_events.dart';

class TaskNotificationDisplayedEvent extends TaskEvent {
  final String taskId;
  final int alarmId;

  TaskNotificationDisplayedEvent({required this.taskId, required this.alarmId});

  @override
  String get type => 'task_notification_displayed';

  @override
  Map<String, dynamic> toJson() {
    return {...super.toJson(), 'taskId': taskId, 'alarmId': alarmId};
  }

  factory TaskNotificationDisplayedEvent.fromJson(Map<String, dynamic> m) {
    return TaskNotificationDisplayedEvent(
      taskId: m['taskId'] as String,
      alarmId: m['alarmId'] as int,
    );
  }

  @override
  Future<void> onApply(
    BuildContext context,
    List<Task> tasks,
    Function setState,
  ) async {
    final taskAlerts = Storage.getTaskAlerts(taskId);

    for (final alert in taskAlerts.where(
      (alert) => alert.active && alert.id != alarmId,
    )) {
      await AlertNotifications.cancelAlarm(alert);
    }

    final alert = taskAlerts.firstWhere((a) => a.id == alarmId);
    alert.active = true;
    await Storage.updateTaskAlerts(taskAlerts);
  }
}
