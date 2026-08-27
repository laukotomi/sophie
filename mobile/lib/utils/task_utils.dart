import 'package:flutter/material.dart';
import 'package:sophie/models/alert.dart';
import 'package:sophie/models/task.dart';

class TaskUtils {
  static void sortTasks(List<Task> tasks) {
    tasks.sort((a, b) {
      if (a.doneAt != null && b.doneAt == null) return 1;
      if (a.doneAt == null && b.doneAt != null) return -1;
      if (a.doneAt != null && b.doneAt != null) {
        return b.doneAt!.compareTo(a.doneAt!);
      }

      if (a.dueAt == null && b.dueAt != null) return -1;
      if (a.dueAt != null && b.dueAt == null) return 1;
      if (a.dueAt != null && b.dueAt != null) {
        final dueDiff = a.dueAt!.compareTo(b.dueAt!);
        if (dueDiff != 0) return dueDiff;
      }
      return b.createdAt.compareTo(a.createdAt);
    });
  }

  static IconData getAlertTypeIcon(AlertType type) => switch (type) {
    AlertType.alarm => Icons.alarm,
    AlertType.gentle => Icons.notifications_active,
    AlertType.silent => Icons.volume_off,
  };
}
