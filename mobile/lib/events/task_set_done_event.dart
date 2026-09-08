import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:rrule/rrule.dart';
import 'package:sophie/events/app_navigate_to_screen_event.dart';
import 'package:sophie/events/task_saved_event.dart';
import 'package:sophie/events/task_already_done_event.dart';
import 'package:sophie/main.dart';
import 'package:sophie/models/app_screen.dart';
import 'package:sophie/models/task.dart';
import 'package:sophie/services/alert_notifications.dart';
import 'package:sophie/services/app_events.dart';
import 'package:sophie/services/backend_task.dart';
import 'package:sophie/services/storage.dart';
import 'package:sophie/services/task_events.dart';
import 'package:sophie/utils/task_utils.dart';
import 'package:sophie/utils/time_utils.dart';

class TaskSetDoneEvent extends TaskEvent {
  final String taskId;
  final DateTime? doneAt;
  TaskSavedEvent? nextTaskEvent;

  TaskSetDoneEvent({
    required this.taskId,
    required this.doneAt,
    this.nextTaskEvent,
  });

  @override
  String get type => 'task_set_done';

  @override
  Map<String, dynamic> toJson() {
    return {
      ...super.toJson(),
      'taskId': taskId,
      'doneAt': doneAt?.toIso8601String(),
      'nextTaskEvent': nextTaskEvent?.toJson(),
    };
  }

  factory TaskSetDoneEvent.fromJson(Map<String, dynamic> m) {
    return TaskSetDoneEvent(
      taskId: m['taskId'] as String,
      doneAt: m['doneAt'] != null
          ? DateTime.parse(m['doneAt'] as String)
          : null,
      nextTaskEvent: m['nextTaskEvent'] != null
          ? TaskSavedEvent.fromJson(m['nextTaskEvent'] as Map<String, dynamic>)
          : null,
    );
  }

  @override
  Future<void> onApply(
    BuildContext context,
    List<Task> tasks,
    Function setState,
  ) async {
    final task = tasks.firstWhere((t) => t.id == taskId);
    await AppEventBus.instance.emit(AppNavigateToScreenEvent(AppScreen.tasks));

    if (!kIsWeb) {
      if (doneAt != null) {
        await AlertNotifications.cancelForTask(task.id);
      } else {
        await AlertNotifications.scheduleAlertsForTask(task);
      }
    }

    DateTime? nextDueAt;
    if (doneAt != null) {
      if (task.collaborators.isNotEmpty && !Storage.offlineMode) {
        final isDoneAlready = await getIt<BackendTask>().isTaskDone(taskId);
        if (isDoneAlready) {
          await TaskEventBus.instance.emit(
            TaskAlreadyDoneEvent(taskId: taskId),
          );
          return;
        }
      }

      if (task.manualRepeat) {
        if (!context.mounted) return;
        nextDueAt = await TimeUtils.pickDateAndTime(
          'Pick next due date',
          context,
          DateTime.now(),
        );
      } else if (task.rrule != null && task.dueAt != null) {
        nextDueAt = getNextDueAt(task);
      }
    }

    setState(() {
      task.doneAt = doneAt;
      task.updatedAt = DateTime.now();
      TaskUtils.sortTasks(tasks);
    });

    if (nextDueAt != null) {
      final existsAlready = tasks.any(
        (t) =>
            t.dueAt == nextDueAt && t.recurringGroupId == task.recurringGroupId,
      );

      if (!existsAlready) {
        nextTaskEvent = TaskSavedEvent(
          alerts: task.alerts.where((a) => a.isRelative).toList(),
          collaboratorIds: task.collaborators,
          color: task.color,
          dueAt: nextDueAt,
          rrule: task.rrule,
          text: task.text,
          recurringGroupId: task.recurringGroupId,
          manualRepeat: task.manualRepeat,
          taskId: null,
          isOwner: task.isOwner,
        );

        if (!context.mounted) return;
        await nextTaskEvent!.apply(context, tasks, setState);
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Next occurrence scheduled in ${TimeUtils.formatTimeUntil(nextDueAt)}.',
            ),
          ),
        );
      }
    }
  }

  @override
  Future<void> onSync(List<Task> tasks, Function setState) async {
    try {
      await getIt<BackendTask>().setTaskDone(taskId, doneAt);
    } on TaskAlreadyDoneException {
      await TaskEventBus.instance.emit(TaskAlreadyDoneEvent(taskId: taskId));
      return;
    }
    await nextTaskEvent?.sync(tasks, setState);
  }

  DateTime? getNextDueAt(Task task) {
    final rrule = RecurrenceRule.fromString(task.rrule!);

    final startFakeUtc = DateTime.utc(
      task.dueAt!.year,
      task.dueAt!.month,
      task.dueAt!.day,
      task.dueAt!.hour,
      task.dueAt!.minute,
    );

    final nextDueAtUtc = rrule
        .getInstances(start: startFakeUtc, after: startFakeUtc)
        .firstOrNull;

    if (nextDueAtUtc != null) {
      final nextDueAt = DateTime(
        nextDueAtUtc.year,
        nextDueAtUtc.month,
        nextDueAtUtc.day,
        nextDueAtUtc.hour,
        nextDueAtUtc.minute,
      );

      return nextDueAt;
    }

    return null;
  }
}
