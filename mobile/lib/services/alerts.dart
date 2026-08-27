import 'dart:io';

import 'package:alarm/alarm.dart';
import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sophie/events/task_set_done_event.dart';
import 'package:sophie/main.dart';
import 'package:sophie/models/alert.dart';
import 'package:sophie/models/scheduled_notification.dart';
import 'package:sophie/models/settings.dart';
import 'package:sophie/screens/snooze_picker_screen.dart';
import 'package:sophie/services/alert_notifications.dart';
import 'package:sophie/services/storage.dart';
import 'package:sophie/services/task_events.dart';

class Alerts {
  static const _silentNotificationKey = 'task_silent_notifications';
  static const _gentleNotificationKey = 'task_gentle_notifications';
  static const _stopActionKey = 'STOP_ALARM';
  static const _doneActionKey = 'MARK_DONE';
  static const _snoozeActionKey = 'SNOOZE';
  static Future? _initFuture;

  static Future init() async {
    return _initFuture ??= _initialize();
  }

  static Future _initialize() async {
    await _initAwesomeNotifications();
    await Alarm.init();
  }

  static Future requestPermissions() async {
    await Permission.notification.request();
    if (Platform.isAndroid) {
      await Permission.scheduleExactAlarm.request();
      await Permission.ignoreBatteryOptimizations.request();
    }
  }

  static Future clear() async {
    await Alarm.stopAll();
    await AwesomeNotifications().cancelAll();
  }

  static Future<ScheduledNotification> setAlertAt({
    required int alarmId,
    required DateTime fireAt,
    required String taskId,
    required String text,
    required Settings settings,
    required List<AlertType> alertTypes,
    required bool muted,
  }) async {
    await cancelByAlarmId(alarmId);

    if (alertTypes.contains(AlertType.alarm) && !muted) {
      final alarmSettings = AlarmSettings(
        id: alarmId,
        dateTime: fireAt,
        assetAudioPath: settings.alarmSound.path,
        loopAudio: true,
        vibrate: false,
        warningNotificationOnKill: Platform.isIOS,
        androidFullScreenIntent: false,
        volumeSettings: VolumeSettings.fade(
          volume: settings.alarmVolume,
          fadeDuration: Duration(seconds: 5),
          volumeEnforced: false,
        ),
        notificationSettings: NotificationSettings(
          title: 'Sophie',
          body: text,
          stopButton: 'Stop the alarm',
          icon: 'notification_icon',
          iconColor: Color(0xff862778),
        ),
      );

      await Alarm.set(alarmSettings: alarmSettings);
    }

    if (alertTypes.contains(AlertType.gentle) ||
        alertTypes.contains(AlertType.silent)) {
      await AwesomeNotifications().createNotification(
        content: NotificationContent(
          id: alarmId,
          channelKey: alertTypes.contains(AlertType.gentle)
              ? _gentleNotificationKey
              : _silentNotificationKey,
          title: 'Sophie',
          body: text,
          payload: {'alarmId': '$alarmId', 'taskId': taskId},
          autoDismissible: false,
          wakeUpScreen: true,
          category: NotificationCategory.Reminder,
          actionType: ActionType.DisabledAction,
        ),
        schedule: NotificationCalendar.fromDate(
          date: fireAt.add(Duration(seconds: 1)),
          allowWhileIdle: true,
          preciseAlarm: true,
        ),
        actionButtons: [
          NotificationActionButton(key: _stopActionKey, label: 'Stop'),
          NotificationActionButton(key: _doneActionKey, label: 'Mark done'),
          NotificationActionButton(key: _snoozeActionKey, label: 'Snooze..'),
        ],
      );
    }

    return ScheduledNotification(
      id: alarmId,
      scheduledDateTime: fireAt,
      body: text,
      muted: muted,
      taskId: taskId,
    );
  }

  static Future cancelByAlarmId(
    int alarmId, {
    List<AlertType> alertTypes = const [
      AlertType.alarm,
      AlertType.gentle,
      AlertType.silent,
    ],
  }) async {
    try {
      if (alertTypes.contains(AlertType.alarm)) {
        await Alarm.stop(alarmId);
      }
    } catch (_) {
      // Ignore errors if the alarm was already stopped or dismissed.
    }

    try {
      if (alertTypes.contains(AlertType.gentle) ||
          alertTypes.contains(AlertType.silent)) {
        await AwesomeNotifications().cancel(alarmId);
      }
    } catch (_) {
      // Ignore errors if the notification was already dismissed.
    }
  }

  static Future _initAwesomeNotifications() async {
    await AwesomeNotifications().initialize(null, [
      NotificationChannel(
        channelGroupKey: 'sophie_tasks',
        channelKey: _silentNotificationKey,
        channelName: 'Silent task notifications',
        channelDescription: 'Notifications for active task alarms',
        importance: NotificationImportance.Max,
        playSound: false,
        enableVibration: false,
      ),
      NotificationChannel(
        channelGroupKey: 'sophie_tasks',
        channelKey: _gentleNotificationKey,
        channelName: 'Gentle task notifications',
        channelDescription: 'Vibrating notifications for active task alarms',
        importance: NotificationImportance.Max,
        playSound: true,
        enableVibration: true,
        onlyAlertOnce: true,
      ),
    ]);

    await AwesomeNotifications().setListeners(
      onActionReceivedMethod: _onNotificationAction,
      onDismissActionReceivedMethod: _onNotificationDismiss,
    );
  }

  @pragma('vm:entry-point')
  static Future _onNotificationAction(ReceivedAction action) async {
    final alarmId = int.tryParse(action.payload?['alarmId'] ?? '');
    final taskId = action.payload?['taskId'];
    if (alarmId == null || taskId == null || action.body == null) return;

    await Storage.init();
    await Alerts.init();
    await cancelByAlarmId(alarmId);

    switch (action.buttonKeyPressed) {
      case _stopActionKey:
        await Storage.removeTaskAlert(taskId, alarmId);
        break;

      case _snoozeActionKey:
        await Storage.addSnoozePending(alarmId, taskId, action.body!);
        await navigatorKey.currentState?.push(
          MaterialPageRoute(
            builder: (_) => SnoozePickerScreen(
              alarmId: alarmId,
              taskId: taskId,
              body: action.body!,
            ),
          ),
        );
        break;

      case _doneActionKey:
        await AlertNotifications.cancelForTask(taskId);
        await TaskEventBus.instance.emit(
          TaskSetDoneEvent(doneAt: DateTime.now(), taskId: taskId),
        );

        break;
    }
  }

  static Future _onNotificationDismiss(ReceivedAction action) async {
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
      actionButtons: [
        NotificationActionButton(key: _stopActionKey, label: 'Stop'),
        NotificationActionButton(key: _doneActionKey, label: 'Mark done'),
        NotificationActionButton(key: _snoozeActionKey, label: 'Snooze..'),
      ],
    );
  }
}
