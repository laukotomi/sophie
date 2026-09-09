import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sophie/events/task_notification_displayed_event.dart';
import 'package:sophie/models/alert.dart';
import 'package:sophie/models/scheduled_notification.dart';
import 'package:sophie/services/storage.dart';

ScheduledNotification _notification({
  required int id,
  required DateTime scheduledDateTime,
  bool active = false,
}) {
  return ScheduledNotification(
    id: id,
    body: 'Task reminder',
    scheduledDateTime: scheduledDateTime,
    muted: false,
    taskId: 'task-1',
    manualRepeat: false,
    alertType: AlertType.silent,
    rescheduled: false,
  );
}

Future<BuildContext> _pumpHostContext(WidgetTester tester) async {
  late BuildContext capturedContext;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          capturedContext = context;
          return const SizedBox();
        },
      ),
    ),
  );
  return capturedContext;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('awesome_notifications'),
          (_) async => null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
          'dev.flutter.pigeon.alarm.AlarmApi.stopAlarm',
          (_) async => const StandardMessageCodec().encodeMessage([]),
        );
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Sophie',
      packageName: 'com.example.sophie',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    await Storage.init();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('awesome_notifications'),
          null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
          'dev.flutter.pigeon.alarm.AlarmApi.stopAlarm',
          null,
        );
  });

  testWidgets(
    'cancels older sibling notification even when it was not marked active',
    (tester) async {
      final context = await _pumpHostContext(tester);
      final older = _notification(
        id: 1,
        scheduledDateTime: DateTime(2026, 1, 1, 8),
      );
      final current = _notification(
        id: 2,
        scheduledDateTime: DateTime(2026, 1, 1, 9),
      );
      final future = _notification(
        id: 3,
        scheduledDateTime: DateTime(2026, 1, 1, 10),
      );
      await Storage.setTaskAlerts('task-1', [older, current, future]);

      await TaskNotificationDisplayedEvent(
        taskId: 'task-1',
        alarmId: current.id,
      ).apply(context, [], (fn) => fn());

      final storedAlerts = Storage.getTaskAlerts('task-1');
      expect(storedAlerts.map((a) => a.id), [current.id, future.id]);
    },
  );

  testWidgets('ignores callbacks for already cancelled notifications', (
    tester,
  ) async {
    final context = await _pumpHostContext(tester);
    final current = _notification(
      id: 2,
      scheduledDateTime: DateTime(2026, 1, 1, 9),
    );
    await Storage.setTaskAlerts('task-1', [current]);

    await TaskNotificationDisplayedEvent(
      taskId: 'task-1',
      alarmId: 1,
    ).apply(context, [], (fn) => fn());

    expect(Storage.getTaskAlerts('task-1').map((a) => a.id), [current.id]);
  });
}
