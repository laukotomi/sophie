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

      final notification = await Alerts.setAlertAt(
        alarmId: alarmId,
        fireAt: fireAt,
        taskId: task.id,
        text: text,
        settings: settings,
        alertTypes: _getAlertTypeList(alert.type),
        manualRepeat: task.manualRepeat,
        muted: muted,
      );

      notification.alertType = alert.type;
      notification.rescheduled = rescheduledAt != null;
      notifications.add(notification);
    }

    if (notifications.isNotEmpty && save) {
      await Storage.setTaskAlerts(task.id, notifications);
    }

    return notifications;
  }

  // Called when snoozing an alarm
  static Future rescheduleAlarm(
    int alarmId,
    String taskId,
    DateTime fireAt,
  ) async {
    final alert = Storage.getScheduledNotification(taskId, alarmId);
    if (alert == null) {
      throw Exception('No alert found for taskId=$taskId, alarmId=$alarmId');
    }

    await Alerts.cancelByAlarmId(
      alarmId,
      alertTypes: _getAlertTypeList(alert.alertType),
    );
    final settings = Storage.getSettings() ?? Settings();

    final muted =
        Storage.mutedUntil != null && !fireAt.isAfter(Storage.mutedUntil!);

    final notification = await Alerts.setAlertAt(
      alarmId: alarmId,
      fireAt: fireAt,
      taskId: taskId,
      text: alert.body,
      settings: settings,
      alertTypes: _getAlertTypeList(alert.alertType),
      manualRepeat: alert.manualRepeat,
      muted: muted,
    );

    notification.rescheduled = true;
    notification.active = false;
    await Storage.updateTaskAlerts([notification]);
  }

  static Future refreshNotifications(List<Task> freshTasks) async {
    final alerts = Storage.getAllScheduledNotifications();

    Map<int, DateTime> rescheduledAlarms = {
      for (final a in alerts.where((a) => a.rescheduled))
        a.id: a.scheduledDateTime,
    };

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

  static Future cancelForTask(String taskId, {bool save = true}) async {
    final alerts = Storage.getTaskAlerts(taskId);
    for (final alert in alerts) {
      await Alerts.cancelByAlarmId(
        alert.id,
        alertTypes: _getAlertTypeList(alert.alertType),
      );
    }
    if (save) await Storage.removeTaskAlerts(taskId);
  }

  static Future cancelAlarm(ScheduledNotification alarm) async {
    await Alerts.cancelByAlarmId(
      alarm.id,
      alertTypes: _getAlertTypeList(alarm.alertType),
    );
    await Storage.removeTaskAlert(alarm.taskId, alarm.id);
  }

  static Future muteUntil(DateTime until) async {
    final alerts = Storage.getAllScheduledNotifications();
    final settings = Storage.getSettings() ?? Settings();
    List<ScheduledNotification> updated = [];

    for (final alert in alerts) {
      if (alert.muted ||
          alert.alertType == AlertType.silent ||
          alert.scheduledDateTime.isAfter(until)) {
        continue;
      }

      await Alerts.cancelByAlarmId(
        alert.id,
        alertTypes: _getAlertTypeList(alert.alertType),
      );
      await Alerts.setAlertAt(
        alarmId: alert.id,
        fireAt: alert.scheduledDateTime,
        taskId: alert.taskId,
        text: alert.body,
        settings: settings,
        alertTypes: [AlertType.silent],
        manualRepeat: alert.manualRepeat,
        muted: true,
      );
      alert.muted = true;
      updated.add(alert);
    }

    if (updated.isNotEmpty) {
      await Storage.updateTaskAlerts(updated);
    }
  }

  static Future cancelMute() async {
    final alerts = Storage.getAllScheduledNotifications();
    final settings = Storage.getSettings() ?? Settings();
    List<ScheduledNotification> updated = [];

    for (final alert in alerts) {
      if (!alert.muted || alert.alertType == AlertType.silent) continue;

      await Alerts.cancelByAlarmId(alert.id, alertTypes: [AlertType.silent]);
      await Alerts.setAlertAt(
        alarmId: alert.id,
        fireAt: alert.scheduledDateTime,
        taskId: alert.taskId,
        text: alert.body,
        settings: settings,
        alertTypes: _getAlertTypeList(alert.alertType),
        manualRepeat: alert.manualRepeat,
        muted: false,
      );

      alert.muted = false;
      updated.add(alert);
    }

    if (updated.isNotEmpty) {
      await Storage.updateTaskAlerts(updated);
    }
  }

  static List<AlertType> _getAlertTypeList(AlertType type) {
    return switch (type) {
      AlertType.alarm => [AlertType.alarm, AlertType.silent],
      AlertType.gentle => [AlertType.gentle],
      AlertType.silent => [AlertType.silent],
    };
  }

  static List<Alert> _getSharedTaskAlerts(Task task) {
    return [Alert.relative(const Duration(minutes: 30), AlertType.gentle)];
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
    for (final c in taskId.codeUnits) {
      h = (((h << 5) + h) ^ c) & 0x7FFFFFFF;
    }
    return h + alertIndex;
  }
}
