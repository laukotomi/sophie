import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:flutter/foundation.dart';
import 'package:sophie/events/task_already_done_event.dart';
import 'package:sophie/events/task_set_done_event.dart';
import 'package:sophie/events/task_snooze_notification_event.dart';
import 'package:sophie/services/alert_notifications.dart';
import 'package:sophie/services/alerts.dart';
import 'package:sophie/services/backend.dart';
import 'package:sophie/services/notification_events.dart';
import 'package:sophie/services/storage.dart';

@pragma('vm:entry-point')
class AlertActions {
  static const _dismissActionKey = 'DISMISS_ALARM';
  static const _doneActionKey = 'SET_DONE';
  static const _snoozeActionKey = 'SNOOZE';

  @pragma('vm:entry-point')
  static Future<void> onNotificationAction(ReceivedAction action) async {
    final alarmId = int.tryParse(action.payload?['alarmId'] ?? '');
    final taskId = action.payload?['taskId'];
    if (alarmId == null || taskId == null || action.body == null) return;

    await Storage.init();
    await Alerts.init();
    await Alerts.cancelByAlarmId(alarmId);

    if (action.buttonKeyPressed == _dismissActionKey) {
      await Storage.removeTaskAlert(taskId, alarmId);
      return;
    }

    if (await isTaskAlreadyDone(taskId)) {
      await AlertNotifications.cancelForTask(taskId);
      await NotificationEventBus.instance.sendTaskEvent(
        TaskAlreadyDoneEvent(taskId: taskId),
      );
      return;
    }

    switch (action.buttonKeyPressed) {
      case _doneActionKey:
        await AlertNotifications.cancelForTask(taskId);
        await NotificationEventBus.instance.sendTaskEvent(
          TaskSetDoneEvent(doneAt: DateTime.now(), taskId: taskId),
        );

        break;

      case _snoozeActionKey:
        await NotificationEventBus.instance.sendTaskEvent(
          TaskSnoozeNotificationEvent(
            taskId: taskId,
            alarmId: alarmId,
            body: action.body!,
          ),
        );
        break;
    }
  }

  @pragma('vm:entry-point')
  static Future<void> onNotificationDisplayed(
    ReceivedNotification notification,
  ) async {
    final alarmId = int.tryParse(notification.payload?['alarmId'] ?? '');
    final taskId = notification.payload?['taskId'];
    if (alarmId == null || taskId == null) return;

    await Storage.init();
    await Alerts.init();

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

  @pragma('vm:entry-point')
  static Future<void> onNotificationDismiss(ReceivedAction action) async {
    await Alerts.init();
    final manualRepeat = action.payload?['manualRepeat'] == 'true';

    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: action.id!,
        channelKey: action.channelKey!,
        title: action.title!,
        body: action.body,
        payload: action.payload,
        autoDismissible: action.autoDismissible!,
        wakeUpScreen: action.wakeUpScreen!,
        category: action.category!,
        actionType: action.actionType!,
      ),
      actionButtons: getActionButtons(manualRepeat),
    );
  }

  static List<NotificationActionButton> getActionButtons(bool manualRepeat) {
    return [
      NotificationActionButton(
        key: _dismissActionKey,
        label: 'Dismiss',
        actionType: ActionType.SilentAction,
        autoDismissible: false,
      ),
      NotificationActionButton(
        key: _doneActionKey,
        label: manualRepeat ? 'Set done..' : 'Set done',
        actionType: ActionType.Default,
        autoDismissible: false,
      ),
      NotificationActionButton(
        key: _snoozeActionKey,
        label: 'Snooze..',
        actionType: ActionType.Default,
        autoDismissible: false,
      ),
    ];
  }

  static Future<bool> isTaskAlreadyDone(String taskId) async {
    final task = Storage.getDashboardData()!.tasks.firstWhere(
      (t) => t.id == taskId,
    );
    if (task.collaborators.isNotEmpty &&
        Storage.csrfToken != null &&
        Storage.serverUrl != null &&
        !Storage.offlineMode) {
      final backendClient = await BackendClient.create(
        baseUrl: Storage.serverUrl!,
        csrfToken: Storage.csrfToken,
        timeout: const Duration(seconds: 4),
      );
      try {
        final isDoneAlready = await backendClient.task.isTaskDone(taskId);
        return isDoneAlready;
      } catch (e) {
        if (!kDebugMode) {
          debugPrint('Error checking if task is done: $e');
        }
      }
    }

    return false;
  }
}
