import 'package:flutter/foundation.dart';
import 'package:rrule/rrule.dart';
import 'package:sophie/events/task_saved_event.dart';
import 'package:sophie/main.dart';
import 'package:sophie/models/task.dart';
import 'package:sophie/services/alert_notifications.dart';
import 'package:sophie/services/backend_task.dart';
import 'package:sophie/services/task_events.dart';
import 'package:sophie/utils/task_utils.dart';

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
  Future onApply(List<Task> tasks, Function setState) async {
    final task = tasks.firstWhere((t) => t.id == taskId);
    setState(() {
      task.doneAt = doneAt;
      TaskUtils.sortTasks(tasks);
    });

    if (!kIsWeb) {
      if (doneAt != null) {
        await AlertNotifications.cancelForTask(task.id);
      } else {
        await AlertNotifications.scheduleAlertsForTask(task);
      }
    }

    if (doneAt != null && task.rrule != null && task.dueAt != null) {
      final nextDueAt = getNextDueAt(task);

      if (nextDueAt != null) {
        final existsAlready = tasks.any(
          (t) =>
              t.dueAt == nextDueAt &&
              t.recurringGroupId == task.recurringGroupId,
        );

        if (!existsAlready) {
          nextTaskEvent = TaskSavedEvent(
            alerts: task.alerts.where((a) => a.timeBefore != null).toList(),
            collaboratorIds: task.collaborators,
            color: task.color,
            dueAt: nextDueAt,
            rrule: task.rrule,
            text: task.text,
            recurringGroupId: task.recurringGroupId,
            useDoneAtForRecurring: task.useDoneAtForRecurring,
            taskId: null,
          );
          await nextTaskEvent!.apply(tasks, setState);
        }
      }
    }
  }

  @override
  Future onSync(List<Task> tasks, Function setState) async {
    await getIt<BackendTask>().setTaskDone(taskId, doneAt);
    await nextTaskEvent?.sync(tasks, setState);
  }

  DateTime? getNextDueAt(Task task) {
    final rrule = RecurrenceRule.fromString(task.rrule!);

    final startFakeUtc = !task.useDoneAtForRecurring
        ? DateTime.utc(
            task.dueAt!.year,
            task.dueAt!.month,
            task.dueAt!.day,
            task.dueAt!.hour,
            task.dueAt!.minute,
          )
        : DateTime.utc(
            doneAt!.year,
            doneAt!.month,
            doneAt!.day,
            doneAt!.hour,
            doneAt!.minute,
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
