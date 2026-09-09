import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:flutter/material.dart';
import 'package:sophie/events/task_notification_dismiss_event.dart';
import 'package:sophie/events/task_notification_displayed_event.dart';
import 'package:sophie/events/task_set_done_event.dart';
import 'package:sophie/events/task_snooze_notification_event.dart';
import 'package:sophie/services/alerts.dart';
import 'package:sophie/services/notification_events.dart';
import 'package:sophie/services/storage.dart';

@pragma('vm:entry-point')
class AlertActions {
  static const _dismissActionKey = 'DISMISS_ALARM';
  static const _doneActionKey = 'SET_DONE';
  static const _snoozeActionKey = 'SNOOZE';

  @pragma('vm:entry-point')
  static Future<void> onNotificationAction(ReceivedAction action) async {
    if (DateTime.now().difference(action.actionDate!).inSeconds > 10) {
      return;
    }

    final alarmId = int.tryParse(action.payload?['alarmId'] ?? '');
    final taskId = action.payload?['taskId'];
    if (alarmId == null || taskId == null || action.body == null) return;

    switch (action.buttonKeyPressed) {
      case _dismissActionKey:
        final dismissEvent = TaskNotificationDismissEvent(
          taskId: taskId,
          alarmId: alarmId,
        );
        if (!await NotificationEventBus.instance.emit(dismissEvent)) {
          // If the app is not running it is safe to use these services
          await Alerts.init();
          await Storage.init();
          await dismissEvent.apply(const _DetachedBuildContext(), [], (_) {});
        }

        break;

      case _doneActionKey:
        await NotificationEventBus.instance.emit(
          TaskSetDoneEvent(doneAt: DateTime.now(), taskId: taskId),
        );
        break;

      case _snoozeActionKey:
        await NotificationEventBus.instance.emit(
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

    final event = TaskNotificationDisplayedEvent(
      taskId: taskId,
      alarmId: alarmId,
    );
    if (!await NotificationEventBus.instance.emit(event)) {
      // If the app is not running it is safe to use these services
      await Alerts.init();
      await Storage.init();
      await event.apply(const _DetachedBuildContext(), [], (_) {});
    }
  }

  @pragma('vm:entry-point')
  static Future<void> onNotificationDismiss(ReceivedAction action) async {
    await Alerts.init();
    final manualRepeat = action.payload?['manualRepeat'] == 'true';

    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: action.id!,
        channelKey: action.channelKey!,
        icon: Alerts.notificationIcon,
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
}

/// Stand-in BuildContext for applying events when there is no widget tree
/// (e.g. background isolate). Reports unmounted so mounted-checks bail out.
class _DetachedBuildContext implements BuildContext {
  const _DetachedBuildContext();

  @override
  bool get mounted => false;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('No BuildContext available in this isolate');
}
