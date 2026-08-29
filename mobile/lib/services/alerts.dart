import 'dart:io';

import 'package:alarm/alarm.dart';
import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sophie/models/alert.dart';
import 'package:sophie/models/scheduled_notification.dart';
import 'package:sophie/models/settings.dart';
import 'package:sophie/services/alert_actions.dart';

class Alerts {
  static const _silentNotificationKey = 'task_silent_notifications';
  static const _gentleNotificationKey = 'task_gentle_notifications';
  static Future? _initFuture;

  static Future init() async {
    return _initFuture ??= _initialize();
  }

  static Future _initialize() async {
    await _initAwesomeNotifications();
    await Alarm.init();
  }

  static Future<(bool notificationGranted, bool alarmGranted)>
  _requestPermissions(List<AlertType> alertTypes) async {
    final notificationStatus = await Permission.notification.request();
    if (Platform.isAndroid) {
      await Permission.scheduleExactAlarm.request();
      if (alertTypes.contains(AlertType.alarm)) {
        final alarmStatus = await Permission.ignoreBatteryOptimizations
            .request();
        return (notificationStatus.isGranted, alarmStatus.isGranted);
      }
    }

    return (notificationStatus.isGranted, false);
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
    required bool manualRepeat,
    required bool muted,
  }) async {
    final (notificationGranted, alarmGranted) = await _requestPermissions(
      alertTypes,
    );
    await cancelByAlarmId(alarmId);

    if (alertTypes.contains(AlertType.alarm) && !muted && alarmGranted) {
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

    if ((alertTypes.contains(AlertType.gentle) ||
            alertTypes.contains(AlertType.silent)) &&
        notificationGranted) {
      await AwesomeNotifications().createNotification(
        content: NotificationContent(
          id: alarmId,
          channelKey: alertTypes.contains(AlertType.gentle)
              ? _gentleNotificationKey
              : _silentNotificationKey,
          title: 'Sophie',
          body: text,
          payload: {
            'alarmId': '$alarmId',
            'taskId': taskId,
            'manualRepeat': manualRepeat.toString(),
          },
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
        actionButtons: AlertActions.getActionButtons(manualRepeat),
      );
    }

    return ScheduledNotification(
      id: alarmId,
      scheduledDateTime: fireAt,
      body: text,
      muted: muted,
      taskId: taskId,
      manualRepeat: manualRepeat,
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
      onActionReceivedMethod: AlertActions.onNotificationAction,
      onDismissActionReceivedMethod: AlertActions.onNotificationDismiss,
      onNotificationDisplayedMethod: AlertActions.onNotificationDisplayed,
    );
  }
}
