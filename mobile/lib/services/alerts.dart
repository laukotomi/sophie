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

  static Future<void> init() async {
    return _initFuture ??= _initialize();
  }

  static Future<void> _initialize() async {
    await _initAwesomeNotifications();
    await Alarm.init();
  }

  static Future<(bool notificationGranted, bool alarmGranted)>
  requestPermissions(List<AlertType> alertTypes) async {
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

  static Future<void> clear() async {
    await Alarm.stopAll();
    await AwesomeNotifications().cancelAll();
  }

  static Future<void> setAlertAt({
    required ScheduledNotification notification,
    required Settings settings,
  }) async {
    final alertTypes = _getAlertTypeList(notification.alertType);

    final (notificationGranted, alarmGranted) = await requestPermissions(
      alertTypes,
    );
    await cancelByAlarmId(notification.id);
    notification.active = false;

    if (alertTypes.contains(AlertType.alarm) &&
        !notification.muted &&
        alarmGranted) {
      await scheduleAlarm(
        notification.id,
        notification.scheduledDateTime,
        notification.body,
        settings.alarmVolume,
        settings.alarmSound,
      );
    }

    if ((alertTypes.contains(AlertType.gentle) ||
            alertTypes.contains(AlertType.silent)) &&
        notificationGranted) {
      await AwesomeNotifications().createNotification(
        content: NotificationContent(
          id: _awesomeNotificationId(notification.id),
          channelKey:
              alertTypes.contains(AlertType.gentle) && !notification.muted
              ? _gentleNotificationKey
              : _silentNotificationKey,
          title: 'Sophie',
          body: notification.body,
          payload: {
            'alarmId': '${notification.id}',
            'taskId': notification.taskId,
            'manualRepeat': notification.manualRepeat.toString(),
          },
          autoDismissible: false,
          wakeUpScreen: true,
          category: NotificationCategory.Reminder,
          actionType: ActionType.DisabledAction,
        ),
        schedule: NotificationCalendar.fromDate(
          date: notification.scheduledDateTime,
          allowWhileIdle: true,
          preciseAlarm: true,
        ),
        actionButtons: AlertActions.getActionButtons(notification.manualRepeat),
      );
    }
  }

  static Future<void> cancelByAlarmId(
    int alarmId, {
    AlertType? alertType,
  }) async {
    try {
      if (alertType == null || alertType == AlertType.alarm) {
        await Alarm.stop(alarmId);
      }
    } catch (_) {
      // Ignore errors if the alarm was already stopped or dismissed.
    }

    try {
      if (alertType == null || alertType != AlertType.alarm) {
        await AwesomeNotifications().cancel(_awesomeNotificationId(alarmId));
      }
    } catch (_) {
      // Ignore errors if the notification was already dismissed.
    }
  }

  static Future<void> scheduleAlarm(
    int alarmId,
    DateTime scheduledDateTime,
    String body,
    double volume,
    AlarmSound alarmSound,
  ) async {
    final alarmSettings = AlarmSettings(
      id: alarmId,
      dateTime: scheduledDateTime,
      assetAudioPath: alarmSound.path,
      loopAudio: true,
      vibrate: false,
      warningNotificationOnKill: Platform.isIOS,
      androidFullScreenIntent: true,
      volumeSettings: VolumeSettings.fade(
        volume: volume,
        fadeDuration: Duration(seconds: 5),
        volumeEnforced: true,
        showSystemUI: false,
      ),
      notificationSettings: NotificationSettings(
        title: 'Sophie',
        body: body,
        stopButton: 'Stop the alarm',
        icon: 'notification_icon',
        iconColor: Color(0xff862778),
        androidStopAlarmOnDismiss: true,
        keepNotificationAfterAlarmEnds: false,
      ),
    );

    await Alarm.set(alarmSettings: alarmSettings);
  }

  static Future<void> _initAwesomeNotifications() async {
    await AwesomeNotifications().initialize(null, [
      NotificationChannel(
        channelGroupKey: 'sophie_tasks',
        channelKey: _silentNotificationKey,
        channelName: 'Silent task notifications',
        channelDescription: 'Notifications for active task alarms',
        importance: NotificationImportance.Low,
        playSound: false,
        enableVibration: false,
      ),
      NotificationChannel(
        channelGroupKey: 'sophie_tasks',
        channelKey: _gentleNotificationKey,
        channelName: 'Gentle task notifications',
        channelDescription: 'Vibrating notifications for active task alarms',
        importance: NotificationImportance.High,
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

  static List<AlertType> _getAlertTypeList(AlertType type) {
    return switch (type) {
      AlertType.alarm => [AlertType.alarm, AlertType.silent],
      AlertType.gentle => [AlertType.gentle],
      AlertType.silent => [AlertType.silent],
    };
  }

  static int _awesomeNotificationId(int alarmId) => 0x40000000 | alarmId;
}
