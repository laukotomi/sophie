import 'package:flutter/cupertino.dart';
import 'package:sophie/models/task.dart';
import 'package:sophie/services/alerts.dart';
import 'package:sophie/services/storage.dart';
import 'package:sophie/services/task_events.dart';

class TaskNotificationDismissEvent extends TaskEvent {
  final String taskId;
  final int alarmId;

  TaskNotificationDismissEvent({required this.taskId, required this.alarmId});

  @override
  String get type => 'task_notification_dismiss';

  @override
  Map<String, dynamic> toJson() {
    return {...super.toJson(), 'taskId': taskId, 'alarmId': alarmId};
  }

  factory TaskNotificationDismissEvent.fromJson(Map<String, dynamic> m) {
    return TaskNotificationDismissEvent(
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
    await Alerts.cancelByAlarmId(alarmId);
    await Storage.removeTaskAlert(taskId, alarmId);
  }
}
