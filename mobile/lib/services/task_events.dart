import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:sophie/events/task_already_done_event.dart';
import 'package:sophie/events/task_deleted_event.dart';
import 'package:sophie/events/task_group_deleted_event.dart';
import 'package:sophie/events/task_saved_event.dart';
import 'package:sophie/events/task_set_done_event.dart';
import 'package:sophie/events/task_snooze_notification_event.dart';
import 'package:sophie/models/task.dart';
import 'package:sophie/services/base_event.dart';
import 'package:sophie/services/storage.dart';

abstract class TaskEvent extends BaseEvent<Task> {
  static TaskEvent fromJson(Map<String, dynamic> json) {
    final event = switch (json['type'] as String) {
      'task_already_done' => TaskAlreadyDoneEvent.fromJson(json),
      'task_deleted' => TaskDeletedEvent.fromJson(json),
      'task_group_deleted' => TaskGroupDeletedEvent.fromJson(json),
      'task_saved' => TaskSavedEvent.fromJson(json),
      'task_set_done' => TaskSetDoneEvent.fromJson(json),
      'task_snooze_notification' => TaskSnoozeNotificationEvent.fromJson(json),
      _ => throw ArgumentError('Unknown event type: ${json['type']}'),
    };

    BaseEvent.fromJson(event, json);
    return event;
  }
}

class TaskEventBus extends BaseEventBus<TaskEvent> {
  static final TaskEventBus instance = TaskEventBus._();
  static const portName = 'notification-actions';
  ReceivePort? _port;
  bool _initialized = false;

  TaskEventBus._() : super(Storage.taskEvents);

  bool get initialized => _initialized;

  @override
  EventSubscription<TaskEvent> listen(
    Future<void> Function(TaskEvent) handler,
  ) {
    final eventSubscription = super.listen(handler);

    if (_port == null && !kIsWeb) {
      _port = ReceivePort();

      IsolateNameServer.registerPortWithName(_port!.sendPort, portName);

      final streamSubscription = _port!.listen((serializedData) async {
        await handler(
          TaskEvent.fromJson(serializedData as Map<String, dynamic>),
        );
      });

      eventSubscription.addStreamSubscription(streamSubscription);
    }

    _initialized = true;
    return eventSubscription;
  }

  @override
  Future<void> emit(TaskEvent event) {
    // UI isolate
    if (_initialized) {
      return super.emit(event);
    }

    final sendPort = IsolateNameServer.lookupPortByName(portName);
    if (sendPort != null) {
      sendPort.send(event.toJson());
    }

    return Future.value();
  }
}
