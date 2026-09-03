import 'dart:async';

import 'package:sophie/models/alert.dart';
import 'package:sophie/models/scheduled_notification.dart';
import 'package:sophie/models/settings.dart';
import 'package:sophie/models/task.dart';
import 'package:sophie/services/alerts.dart';
import 'package:sophie/services/storage.dart';
import 'package:sophie/utils/time_utils.dart';

class AlertNotifications {
  static Future<List<ScheduledNotification>> scheduleAlertsForTask(
    Task task, {
    Map<int, DateTime>? rescheduledAlarms,
    bool save = true,
  }) async {
    await cancelForTask(task.id, save: false);

    final alerts = task.isOwner ? task.alerts : _getSharedTaskAlerts(task);

    List<ScheduledNotification> notifications = [];
    final now = DateTime.now();
    final mutedUntil = Storage.mutedUntil;
    final settings = Storage.getSettings() ?? Settings();

    for (var i = 0; i < alerts.length; i++) {
      final alert = alerts[i];
      final alarmId = _notifId(task.id, i);

      final rescheduledAt = rescheduledAlarms?[alarmId];
      final fireAt = rescheduledAt ?? _resolveFireAt(alert, task.dueAt);
      if (fireAt == null || !fireAt.isAfter(now)) continue;

      final muted = mutedUntil != null && !fireAt.isAfter(mutedUntil);
      final text = task.dueAt != null
          ? '${TimeUtils.formatHm(task.dueAt!)} ${task.text}'
          : task.text;

      final notification = ScheduledNotification(
        id: alarmId,
        body: text,
        scheduledDateTime: fireAt,
        muted: muted,
        taskId: task.id,
        manualRepeat: task.manualRepeat,
        alertType: alert.type,
        rescheduled: rescheduledAt != null,
      );

      await Alerts.setAlertAt(notification: notification, settings: settings);
      notifications.add(notification);
    }

    if (notifications.isNotEmpty && save) {
      await Storage.setTaskAlerts(task.id, notifications);
    }

    return notifications;
  }

  // Called when snoozing an alarm
  static Future<void> rescheduleAlarm(
    int alarmId,
    String taskId,
    DateTime fireAt,
  ) async {
    final alert = Storage.getScheduledNotification(taskId, alarmId);
    if (alert == null) {
      throw Exception('No alert found for taskId=$taskId, alarmId=$alarmId');
    }

    await Alerts.cancelByAlarmId(alarmId);
    final settings = Storage.getSettings() ?? Settings();

    alert.muted =
        Storage.mutedUntil != null && !fireAt.isAfter(Storage.mutedUntil!);
    alert.rescheduled = true;
    alert.scheduledDateTime = fireAt;

    await Alerts.setAlertAt(notification: alert, settings: settings);

    await Storage.updateTaskAlerts([alert]);
  }

  static Future<void> refreshNotifications(List<Task> freshTasks) async {
    Map<int, DateTime> rescheduledAlarms = {};

    try {
      final alerts = Storage.getAllScheduledNotifications();

      rescheduledAlarms = {
        for (final a in alerts.where((a) => a.rescheduled))
          a.id: a.scheduledDateTime,
      };
    } catch (_) {
      // If we fail to load the existing alerts, we will just clear all and
      // reschedule from scratch.
    }

    await Alerts.clear();
    Map<String, List<ScheduledNotification>> taskAlertsMap = {};

    // Schedule fresh alarms for all pending tasks.
    for (final task in freshTasks.where(
      (t) => t.doneAt == null && t.alerts.isNotEmpty,
    )) {
      final notifications = await scheduleAlertsForTask(
        task,
        rescheduledAlarms: rescheduledAlarms,
        save: false,
      );

      taskAlertsMap[task.id] = notifications;
    }

    await Storage.setTaskAlertsMap(taskAlertsMap);
  }

  static Future<void> cancelForTask(String taskId, {bool save = true}) async {
    final alerts = Storage.getTaskAlerts(taskId);
    for (final alert in alerts) {
      await Alerts.cancelByAlarmId(alert.id);
    }
    if (save) await Storage.removeTaskAlerts(taskId);
  }

  static Future<void> cancelAlarm(ScheduledNotification alarm) async {
    await Alerts.cancelByAlarmId(alarm.id);
    await Storage.removeTaskAlert(alarm.taskId, alarm.id);
  }

  static Future<void> muteUntil(DateTime until) async {
    final alerts = Storage.getAllScheduledNotifications();
    final settings = Storage.getSettings() ?? Settings();
    List<ScheduledNotification> updated = [];

    for (final alert in alerts) {
      if (alert.muted ||
          alert.alertType == AlertType.silent ||
          alert.scheduledDateTime.isAfter(until)) {
        continue;
      }

      await Alerts.cancelByAlarmId(alert.id);

      alert.muted = true;
      await Alerts.setAlertAt(notification: alert, settings: settings);
      updated.add(alert);
    }

    if (updated.isNotEmpty) {
      await Storage.updateTaskAlerts(updated);
    }
  }

  static Future<void> cancelMute() async {
    final alerts = Storage.getAllScheduledNotifications();
    final settings = Storage.getSettings() ?? Settings();
    List<ScheduledNotification> updated = [];

    for (final alert in alerts) {
      if (!alert.muted || alert.alertType == AlertType.silent) continue;

      await Alerts.cancelByAlarmId(alert.id);
      alert.muted = false;
      await Alerts.setAlertAt(notification: alert, settings: settings);
      updated.add(alert);
    }

    if (updated.isNotEmpty) {
      await Storage.updateTaskAlerts(updated);
    }
  }

  static List<Alert> _getSharedTaskAlerts(Task task) {
    return [Alert.relative(const Duration(minutes: 30), AlertType.silent)];
  }

  /// Resolves the absolute fire time from an alert definition.
  static DateTime? _resolveFireAt(Alert alert, DateTime? dueAt) {
    if (alert.alertAt != null) return alert.alertAt;
    if (alert.timeBefore != null && dueAt != null) {
      return dueAt.subtract(alert.timeBefore!);
    }
    return null;
  }

  /// Returns a stable, non-negative int32 notification ID derived from the
  /// backend task ID and the alert's index within that task. Using the task ID
  /// from the server means IDs are deterministic — no local counter needed.
  /// (Dart's built-in hashCode is NOT stable across restarts, so we use djb2.)
  static int _notifId(String taskId, int alertIndex) {
    var h = 5381;
    for (final c in '$taskId:$alertIndex'.codeUnits) {
      h = (((h << 5) + h) ^ c) & 0x3FFFFFFF;
    }
    return h;
  }
}
