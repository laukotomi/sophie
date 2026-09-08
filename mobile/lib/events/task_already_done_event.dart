import 'package:flutter/material.dart';
import 'package:sophie/events/app_sync_event.dart';
import 'package:sophie/models/task.dart';
import 'package:sophie/services/alert_notifications.dart';
import 'package:sophie/services/app_events.dart';
import 'package:sophie/services/task_events.dart';

class TaskAlreadyDoneEvent extends TaskEvent {
  final String taskId;

  TaskAlreadyDoneEvent({required this.taskId});

  @override
  String get type => 'task_already_done';

  @override
  Map<String, dynamic> toJson() {
    return {...super.toJson(), 'taskId': taskId};
  }

  factory TaskAlreadyDoneEvent.fromJson(Map<String, dynamic> m) {
    return TaskAlreadyDoneEvent(taskId: m['taskId'] as String);
  }

  @override
  Future<void> onApply(
    BuildContext context,
    List<Task> tasks,
    Function setState,
  ) async {
    await AlertNotifications.cancelForTask(taskId);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await AppEventBus.instance.emit(AppSyncEvent());

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Task is already marked as done.')),
        );
      }
    });
  }
}
