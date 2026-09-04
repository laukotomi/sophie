import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sophie/main.dart';
import 'package:sophie/models/alert.dart';
import 'package:sophie/models/task.dart';
import 'package:sophie/services/alert_notifications.dart';
import 'package:sophie/services/backend_task.dart';
import 'package:sophie/services/task_events.dart';
import 'package:sophie/utils/task_utils.dart';
import 'package:uuid/uuid.dart';
import 'package:collection/collection.dart';

const _uuid = Uuid();

class TaskSavedEvent extends TaskEvent {
  late final bool isNew;
  late final String taskId;
  late final String? recurringGroupId;
  final String text;
  final String? rrule;
  final DateTime? dueAt;
  final String? color;
  final List<String> collaboratorIds;
  final List<Alert> alerts;
  final bool manualRepeat;
  final bool isOwner;

  TaskSavedEvent({
    required String? taskId,
    required this.text,
    required this.rrule,
    required this.dueAt,
    required this.color,
    required this.collaboratorIds,
    required this.alerts,
    required this.manualRepeat,
    required this.isOwner,
    String? recurringGroupId,
    bool? isNew,
  }) {
    this.isNew = isNew ?? taskId == null;
    this.taskId = taskId ?? _uuid.v4();
    this.recurringGroupId = rrule != null || manualRepeat
        ? recurringGroupId ?? this.taskId
        : null;
  }

  @override
  String get type => 'task_saved';

  @override
  Map<String, dynamic> toJson() {
    return {
      ...super.toJson(),
      'taskId': taskId,
      'text': text,
      'rrule': rrule,
      'dueAt': dueAt?.toIso8601String(),
      'color': color,
      'collaboratorIds': collaboratorIds,
      'alerts': alerts.map((a) => a.toJson()).toList(),
      'isNew': isNew,
      'recurringGroupId': recurringGroupId,
      'manualRepeat': manualRepeat,
      'isOwner': isOwner,
    };
  }

  factory TaskSavedEvent.fromJson(Map<String, dynamic> m) {
    return TaskSavedEvent(
      taskId: m['taskId'] as String?,
      text: m['text'] as String,
      rrule: m['rrule'] as String?,
      dueAt: m['dueAt'] != null ? DateTime.parse(m['dueAt'] as String) : null,
      color: m['color'] as String?,
      collaboratorIds: (m['collaboratorIds'] as List<dynamic>)
          .map((id) => id as String)
          .toList(),
      alerts: (m['alerts'] as List<dynamic>)
          .map((a) => Alert.fromJson(a as Map<String, dynamic>))
          .toList(),
      isNew: m['isNew'] as bool,
      recurringGroupId: m['recurringGroupId'] as String?,
      manualRepeat: m['manualRepeat'] as bool? ?? false,
      isOwner: m['isOwner'] as bool? ?? true,
    );
  }

  @override
  Future<void> onApply(
    BuildContext context,
    List<Task> tasks,
    Function setState,
  ) async {
    Task? task;

    if (!isNew) {
      task = tasks.firstWhereOrNull((t) => t.id == taskId);
      if (task == null) {
        return;
      }

      DateTime? doneAt = task.doneAt;
      if (dueAt != null && dueAt!.isAfter(DateTime.now())) {
        doneAt = null;
      }

      setState(() {
        task!
          ..alerts = alerts
          ..collaborators = collaboratorIds
          ..color = color
          ..dueAt = dueAt
          ..rrule = rrule
          ..text = text
          ..recurringGroupId = recurringGroupId
          ..manualRepeat = manualRepeat
          ..doneAt = doneAt
          ..updatedAt = DateTime.now();
      });
    } else {
      setState(() {
        task = Task(
          id: taskId,
          text: text,
          rrule: rrule,
          color: color,
          dueAt: dueAt,
          doneAt: null,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          isOwner: isOwner,
          collaborators: collaboratorIds,
          alerts: alerts,
          recurringGroupId: recurringGroupId,
          manualRepeat: manualRepeat,
        );

        tasks.add(task!);
      });
    }

    if (!kIsWeb) {
      await AlertNotifications.scheduleAlertsForTask(task!);
    }

    setState(() {
      TaskUtils.sortTasks(tasks);
    });
  }

  @override
  Future<void> onSync(List<Task> tasks, Function setState) async {
    await getIt<BackendTask>().saveTask(this);
  }
}
