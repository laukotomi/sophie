import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:sophie/services/storage.dart';
import 'package:sophie/services/task_events.dart';

class NotificationEventBus {
  static const portName = 'notification-actions';
  ReceivePort? _port;
  StreamSubscription<Object?>? _subscription;

  static final NotificationEventBus instance = NotificationEventBus._();
  NotificationEventBus._();

  void register(Future<void> Function() drain) {
    if (_subscription != null) return;

    final port = ReceivePort();
    _port = port;
    IsolateNameServer.removePortNameMapping(portName);
    IsolateNameServer.registerPortWithName(port.sendPort, portName);

    _subscription = port.listen((_) {
      unawaited(drain());
    });
  }

  Future<void> sendTaskEvent(TaskEvent event) async {
    await Storage.taskEvents.addOrUpdateEvent(event);
    IsolateNameServer.lookupPortByName(portName)?.send(null);
  }

  void unregister() {
    IsolateNameServer.removePortNameMapping(portName);
    final subscription = _subscription;
    _subscription = null;
    _port?.close();
    _port = null;
    unawaited(subscription?.cancel());
  }
}
