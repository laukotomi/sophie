import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:sophie/services/task_events.dart';

class NotificationEventBus {
  static final NotificationEventBus instance = NotificationEventBus._();
  static const portName = 'notification-actions';
  Future<void> Function(TaskEvent)? _handler;
  ReceivePort? _port;
  StreamSubscription? _streamSubscription;

  NotificationEventBus._();

  void listen(Future<void> Function(TaskEvent) handler) {
    if (_streamSubscription == null && !kIsWeb) {
      _port = ReceivePort();
      _handler = handler;

      IsolateNameServer.registerPortWithName(_port!.sendPort, portName);

      _streamSubscription = _port!.listen((serializedData) async {
        await handler(
          TaskEvent.fromJson(serializedData as Map<String, dynamic>),
        );
      });
    }
  }

  Future<bool> emit(TaskEvent event) async {
    if (_handler != null) {
      await _handler!(event);
      return true;
    }

    for (var i = 0; i < 4; i++) {
      final sendPort = IsolateNameServer.lookupPortByName(portName);
      if (sendPort != null) {
        sendPort.send(event.toJson());
        return true;
      }

      await Future.delayed(const Duration(seconds: 1));
    }

    return false;
  }

  Future<void> dispose() async {
    await _streamSubscription?.cancel();
    _streamSubscription = null;
    _port?.close();
    _port = null;
    IsolateNameServer.removePortNameMapping(portName);
    _handler = null;
  }
}
