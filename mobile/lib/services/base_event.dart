import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sophie/services/event_storage.dart';

abstract class BaseEvent<T> {
  bool _applied = false;
  bool _synced = false;

  DateTime createdAt = DateTime.now();
  int get eventId => createdAt.millisecondsSinceEpoch;

  String get type;

  Future<bool> apply(
    BuildContext context,
    List<T> items,
    Function setState,
  ) async {
    if (_applied) return false;

    await onApply(context, items, setState);
    _applied = true;
    return true;
  }

  Future<bool> sync(List<T> items, Function setState) async {
    if (_synced) return false;

    await onSync(items, setState);
    _synced = true;
    return true;
  }

  Future<void> onApply(BuildContext context, List<T> items, Function setState);
  Future onSync(List<T> items, Function setState) => Future.value();

  @mustCallSuper
  Map<String, dynamic> toJson() => {
    'createdAt': createdAt.toIso8601String(),
    'type': type,
    'applied': _applied,
    'synced': _synced,
  };

  static void fromJson(BaseEvent event, Map<String, dynamic> json) {
    if (json.containsKey('createdAt')) {
      event.createdAt = DateTime.parse(json['createdAt'] as String);
    }
    event._applied = json['applied'] as bool? ?? false;
    event._synced = json['synced'] as bool? ?? false;
  }
}

abstract class BaseEventBus<T extends BaseEvent> {
  final handlers = <Future<void> Function(T)>[];
  final EventStorage<T> eventStorage;

  BaseEventBus(this.eventStorage);

  EventSubscription<T> listen(Future<void> Function(T) handler) {
    handlers.add(handler);
    WidgetsBinding.instance.addPostFrameCallback((_) => _emitUnappliedEvents());
    return EventSubscription(handlers, handler);
  }

  Future<void> emit(T event) async {
    if (handlers.isEmpty) {
      await eventStorage.addOrUpdateEvent(event);
    } else {
      await Future.wait(handlers.map((h) => h(event)));
    }
  }

  Future<void> _emitUnappliedEvents() async {
    for (final event in eventStorage.getOfflineEvents()) {
      await emit(event);
    }
  }
}

class EventSubscription<T extends BaseEvent> {
  final List<Future<void> Function(T)> _handlers;
  final Future<void> Function(T) _handler;
  StreamSubscription? _streamSubscription;

  EventSubscription(this._handlers, this._handler);

  void addStreamSubscription(StreamSubscription subscription) {
    _streamSubscription = subscription;
  }

  void cancel() {
    _handlers.remove(_handler);
    _streamSubscription?.cancel();
  }
}
