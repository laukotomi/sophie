import 'package:flutter/cupertino.dart';
import 'package:collection/collection.dart';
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
    final alert = taskAlerts.firstWhereOrNull((a) => a.id == alarmId);
    if (alert == null) return;

    for (final staleAlert in taskAlerts.where(
      (staleAlert) =>
          staleAlert.id != alarmId &&
          !staleAlert.scheduledDateTime.isAfter(alert.scheduledDateTime),
    )) {
      await AlertNotifications.cancelAlarm(staleAlert);
    }
  }
}
