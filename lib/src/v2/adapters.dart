import 'dart:async';
import 'dart:collection';
import 'dart:io';

import '../attr.dart';
import '../level.dart';
import 'logger.dart';
import 'logger_core.dart';
import 'record.dart';

final _diagnosticSinkKey = Object();

/// Runs [body] with adapter fallback diagnostics redirected to a test sink.
///
/// This is an internal test seam: adapter fallback diagnostics normally go to
/// stderr, and that destination is not part of the public logging interface.
R runWithAdapterDiagnosticSink<R>({
  required StringSink diagnosticSink,
  required R Function() body,
}) => runZoned(body, zoneValues: {_diagnosticSinkKey: diagnosticSink});

void _writeFallbackDiagnostic(String message) {
  final zoned = Zone.current[_diagnosticSinkKey];
  final target = zoned is StringSink ? zoned : stderr;
  try {
    target.writeln(message);
  } catch (_) {
    // Output failures never escape the logging call.
  }
}

/// Called when asynchronous delivery fails or an event is dropped.
typedef AsyncErrorHandler = void Function(Object error, StackTrace stackTrace);

void _reportAsyncFailure(
  AsyncErrorHandler? onError,
  Object error,
  StackTrace stackTrace,
) {
  final hook = onError;
  if (hook != null) {
    try {
      hook(error, stackTrace);
    } catch (hookError) {
      _writeFallbackDiagnostic(
        'logsmith: async output failed: $error; '
        'onError hook failed: $hookError',
      );
    }
    return;
  }
  _writeFallbackDiagnostic('logsmith: async output failed: $error');
}

final class _AsyncLogEvent {
  const _AsyncLogEvent({
    required this.target,
    required this.level,
    required this.message,
    required this.attrs,
    required this.error,
    required this.stackTrace,
  });

  final Logger target;
  final Level level;
  final String message;
  final Map<String, Object?> attrs;
  final Object? error;
  final StackTrace? stackTrace;
}

final class _AsyncLoggerState {
  _AsyncLoggerState(this.root, {required this.capacity, required this.onError});

  final Logger root;
  final int capacity;
  final AsyncErrorHandler? onError;
  final Queue<_AsyncLogEvent> queue = Queue();
  bool drainScheduled = false;
  bool closed = false;

  void enqueue(_AsyncLogEvent event) {
    try {
      if (closed) {
        _reportAsyncFailure(
          onError,
          StateError('logsmith: record dropped — async logger is closed'),
          StackTrace.current,
        );
        return;
      }
      if (queue.length >= capacity) {
        queue.removeFirst();
        _reportAsyncFailure(
          onError,
          StateError('logsmith: queue full — dropped oldest record'),
          StackTrace.current,
        );
      }
      queue.addLast(event);
      if (event.level >= Level.fatal) {
        drainSync();
      } else {
        scheduleDrain();
      }
    } catch (failure, stackTrace) {
      _reportAsyncFailure(onError, failure, stackTrace);
    }
  }

  void scheduleDrain() {
    if (drainScheduled) return;
    drainScheduled = true;
    scheduleMicrotask(() {
      drainScheduled = false;
      drainSync();
    });
  }

  void drainSync() {
    while (queue.isNotEmpty) {
      final event = queue.removeFirst();
      try {
        event.target.log(
          event.level,
          event.message,
          attrs: event.attrs,
          error: event.error,
          stackTrace: event.stackTrace,
        );
      } catch (failure, stackTrace) {
        _reportAsyncFailure(onError, failure, stackTrace);
      }
    }
  }

  Future<void> close() async {
    if (closed) return;
    drainSync();
    closed = true;
    try {
      final result = (root as dynamic).close();
      if (result is Future) await result;
    } on NoSuchMethodError {
      return;
    } catch (failure, stackTrace) {
      _reportAsyncFailure(onError, failure, stackTrace);
    }
  }
}

/// A bounded asynchronous delivery wrapper around another logger.
final class AsyncLogger extends Logger {
  /// Creates an asynchronous wrapper with a bounded queue of [capacity].
  factory AsyncLogger(
    Logger inner, {
    int capacity = 1024,
    AsyncErrorHandler? onError,
  }) {
    if (capacity < 1) {
      throw ArgumentError.value(capacity, 'capacity', 'must be positive');
    }
    return AsyncLogger._(
      inner,
      _AsyncLoggerState(inner, capacity: capacity, onError: onError),
    );
  }

  AsyncLogger._(Logger inner, this._state)
    : _inner = inner,
      super(name: inner.name);

  final Logger _inner;
  final _AsyncLoggerState _state;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    final snapshot = Map<String, Object?>.unmodifiable(normalizeAttrs(attrs));
    final effectiveStackTrace = error != null && stackTrace == null
        ? StackTrace.current
        : stackTrace;
    _state.enqueue(
      _AsyncLogEvent(
        target: _inner,
        level: level,
        message: message,
        attrs: snapshot,
        error: error,
        stackTrace: effectiveStackTrace,
      ),
    );
  }

  /// Drains all currently queued events to the inner logger.
  Future<void> flush() async => _state.drainSync();

  /// Drains the queue, stops accepting events, and closes the inner logger
  /// when it exposes equivalent lifecycle behavior.
  Future<void> close() => _state.close();

  @override
  AsyncLogger withAttrs(Map<String, Object?> attrs) {
    final snapshot = Map<String, Object?>.unmodifiable(normalizeAttrs(attrs));
    return AsyncLogger._(_inner.withAttrs(snapshot), _state);
  }
}

/// Called when callback output fails.
typedef CallbackErrorHandler = void Function(
  Object error,
  StackTrace stackTrace,
);

void _reportCallbackFailure(
  CallbackErrorHandler? onError,
  Object error,
  StackTrace stackTrace,
) {
  final hook = onError;
  if (hook != null) {
    try {
      hook(error, stackTrace);
    } catch (hookError) {
      _writeFallbackDiagnostic(
        'logsmith: callback output failed: $error; '
        'onError hook failed: $hookError',
      );
    }
    return;
  }
  _writeFallbackDiagnostic('logsmith: callback output failed: $error');
}

/// A null-object logger that validates events without producing output.
final class SilentLogger extends Logger {
  /// Creates a silent logger.
  SilentLogger({super.name}) : _core = LoggerCore();

  SilentLogger._(this._core, {super.name});

  final LoggerCore _core;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    _core.buildRecord(
      name: name,
      level: level,
      message: message,
      attrs: attrs,
      error: error,
      stackTrace: stackTrace,
    );
  }

  @override
  SilentLogger withAttrs(Map<String, Object?> attrs) =>
      SilentLogger._(_core.derive(attrs), name: name);
}

/// A custom-output logger that delivers each record to user callback code.
final class CallbackLogger extends Logger {
  /// Creates a callback logger.
  factory CallbackLogger(
    void Function(Record record) callback, {
    String? name,
    CallbackErrorHandler? onError,
  }) => CallbackLogger._(callback, LoggerCore(), name: name, onError: onError);

  CallbackLogger._(this._callback, this._core, {super.name, this._onError});

  final void Function(Record record) _callback;
  final LoggerCore _core;
  final CallbackErrorHandler? _onError;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    final record = _core.buildRecord(
      name: name,
      level: level,
      message: message,
      attrs: attrs,
      error: error,
      stackTrace: stackTrace,
    );
    try {
      _callback(record);
    } catch (failure, failureStack) {
      _reportCallbackFailure(_onError, failure, failureStack);
    }
  }

  @override
  CallbackLogger withAttrs(Map<String, Object?> attrs) => CallbackLogger._(
    _callback,
    _core.derive(attrs),
    name: name,
    onError: _onError,
  );
}

/// A logger that forwards each event to multiple child loggers in order.
final class CompositeLogger extends Logger {
  /// Creates a composite over a non-empty list of child [loggers].
  CompositeLogger(List<Logger> loggers)
    : _loggers = List.unmodifiable(loggers) {
    if (_loggers.isEmpty) {
      throw ArgumentError.value(loggers, 'loggers', 'must not be empty');
    }
  }

  CompositeLogger._(List<Logger> loggers)
    : _loggers = List.unmodifiable(loggers);

  final List<Logger> _loggers;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    final snapshot = Map<String, Object?>.unmodifiable(normalizeAttrs(attrs));
    final effectiveStackTrace = error != null && stackTrace == null
        ? StackTrace.current
        : stackTrace;
    for (final child in _loggers) {
      try {
        child.log(
          level,
          message,
          attrs: snapshot,
          error: error,
          stackTrace: effectiveStackTrace,
        );
      } catch (failure) {
        _writeFallbackDiagnostic(
          'logsmith: composite child output failed: $failure',
        );
      }
    }
  }

  @override
  CompositeLogger withAttrs(Map<String, Object?> attrs) {
    final snapshot = Map<String, Object?>.unmodifiable(normalizeAttrs(attrs));
    return CompositeLogger._([
      for (final child in _loggers) child.withAttrs(snapshot),
    ]);
  }

  /// Flushes every child exposing equivalent lifecycle behavior.
  Future<void> flush() => _attemptLifecycle((child) => child.flush());

  /// Closes every child exposing equivalent lifecycle behavior.
  Future<void> close() => _attemptLifecycle((child) => child.close());

  Future<void> _attemptLifecycle(Object? Function(dynamic child) invoke) async {
    Object? firstFailure;
    StackTrace? firstStackTrace;
    var hasFailure = false;
    final pending = <Future<dynamic>>[];

    void recordFailure(Object failure, StackTrace stackTrace) {
      if (!hasFailure) {
        firstFailure = failure;
        firstStackTrace = stackTrace;
        hasFailure = true;
      }
    }

    for (final child in _loggers) {
      try {
        final result = invoke(child);
        if (result is Future) pending.add(result);
      } on NoSuchMethodError {
        continue;
      } catch (failure, stackTrace) {
        recordFailure(failure, stackTrace);
      }
    }

    for (final future in pending) {
      try {
        await future;
      } catch (failure, stackTrace) {
        recordFailure(failure, stackTrace);
      }
    }

    if (hasFailure) {
      Error.throwWithStackTrace(firstFailure as Object, firstStackTrace!);
    }
  }
}
