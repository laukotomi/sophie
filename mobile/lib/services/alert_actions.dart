import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:sophie/events/task_notification_dismiss_event.dart';
import 'package:sophie/events/task_notification_displayed_event.dart';
import 'package:sophie/events/task_set_done_event.dart';
import 'package:sophie/events/task_snooze_notification_event.dart';
import 'package:sophie/services/alerts.dart';
import 'package:sophie/services/task_events.dart';

@pragma('vm:entry-point')
class AlertActions {
  static const _dismissActionKey = 'DISMISS_ALARM';
  static const _doneActionKey = 'SET_DONE';
  static const _snoozeActionKey = 'SNOOZE';

  @pragma('vm:entry-point')
  static Future<void> onNotificationAction(ReceivedAction action) async {
    if (DateTime.now().difference(action.actionDate!).inSeconds > 5) {
      return;
    }

    final alarmId = int.tryParse(action.payload?['alarmId'] ?? '');
    final taskId = action.payload?['taskId'];
    if (alarmId == null || taskId == null || action.body == null) return;

    switch (action.buttonKeyPressed) {
      case _dismissActionKey:
        await TaskEventBus.instance.emit(
          TaskNotificationDismissEvent(taskId: taskId, alarmId: alarmId),
        );
        break;

      case _doneActionKey:
        await TaskEventBus.instance.emit(
          TaskSetDoneEvent(doneAt: DateTime.now(), taskId: taskId),
        );
        break;

      case _snoozeActionKey:
        await TaskEventBus.instance.emit(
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

    await TaskEventBus.instance.emit(
      TaskNotificationDisplayedEvent(taskId: taskId, alarmId: alarmId),
    );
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
}
