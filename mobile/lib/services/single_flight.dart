class SingleFlight {
  Future<void>? _current;

  Future<void> run(Future<void> Function() action) {
    final current = _current;
    if (current != null) return current;

    final future = action();
    _current = future;
    future.whenComplete(() {
      if (identical(_current, future)) {
        _current = null;
      }
    });
    return future;
  }
}
