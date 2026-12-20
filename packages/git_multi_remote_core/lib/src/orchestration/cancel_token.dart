/// Cancellation primitives shared across core operations.
library;

import 'dart:async';

/// Thrown when an operation observes a cancelled [CancelToken].
class OperationCancelledException implements Exception {
  OperationCancelledException([this.message = 'Operation cancelled']);

  final String message;

  @override
  String toString() => 'OperationCancelledException: $message';
}

/// Cooperative cancellation token.
///
/// Token ownership belongs to the caller. Calling [cancel] is idempotent.
class CancelToken {
  final Completer<void> _completer = Completer<void>();
  final Set<void Function()> _listeners = <void Function()>{};
  bool _cancelled = false;
  Object? _reason;

  /// Whether cancellation has been requested.
  bool get isCancelled => _cancelled;

  /// Optional cancellation reason supplied to [cancel].
  Object? get reason => _reason;

  /// Completes when the token becomes cancelled.
  Future<void> get whenCancelled => _completer.future;

  /// Request cancellation and notify registered listeners.
  void cancel([Object? reason]) {
    if (_cancelled) return;
    _cancelled = true;
    _reason = reason;
    for (final listener in List<void Function()>.of(_listeners)) {
      try {
        listener();
      } catch (_) {
        // Listener failures must never prevent other listeners or callers.
      }
    }
    _listeners.clear();
    _completer.complete();
  }

  /// Register [listener] and return a disposer. Invoked immediately when the
  /// token is already cancelled.
  void Function() onCancel(void Function() listener) {
    if (_cancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () {
      _listeners.remove(listener);
    };
  }

  /// Throws [OperationCancelledException] when cancelled.
  void throwIfCancelled() {
    if (_cancelled) {
      throw OperationCancelledException(
        _reason == null ? 'Operation cancelled' : 'Operation cancelled: $_reason',
      );
    }
  }
}
