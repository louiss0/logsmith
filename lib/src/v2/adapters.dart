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
///
/// The callback receives the delivery failure and its stack trace. Exceptions
/// thrown by the callback are contained and reported through the fallback
/// diagnostic path rather than escaping into application logging code.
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
///
/// Events are normally queued and drained in a later microtask; no isolate or
/// background thread is created. When the queue is full, the oldest event is
/// dropped and reported. Fatal events drain the queue synchronously so
/// process-crash paths do not depend on a later microtask. Derived loggers
/// returned by [withAttrs] share the same queue and lifecycle.
final class AsyncLogger extends Logger {
  /// Creates an asynchronous wrapper with a bounded queue of [capacity].
  ///
  /// [capacity] must be positive. Delivery failures and dropped events are
  /// reported to [onError]; without a hook they are written to the fallback
  /// diagnostic path.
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

  /// Validates and snapshots the event, then enqueues it for the inner logger.
  ///
  /// Fatal events drain synchronously. Events logged after [close] are dropped
  /// and reported rather than thrown back to the caller.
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
  ///
  /// Events enqueued after this call begins are not covered by the returned
  /// future unless they are drained by a later flush or close.
  Future<void> flush() async => _state.drainSync();

  /// Drains the queue, stops accepting events, and closes the inner logger
  /// when it exposes equivalent lifecycle behavior.
  ///
  /// This method is idempotent. Subsequent log calls drop their events and
  /// report the drop through the configured error path.
  Future<void> close() => _state.close();

  /// Returns a derived asynchronous logger sharing this logger's queue.
  ///
  /// Closing any derived logger closes the shared asynchronous lifecycle.
  @override
  AsyncLogger withAttrs(Map<String, Object?> attrs) {
    final snapshot = Map<String, Object?>.unmodifiable(normalizeAttrs(attrs));
    return AsyncLogger._(_inner.withAttrs(snapshot), _state);
  }
}

/// Called when callback output fails.
///
/// Exceptions thrown by this hook are contained and reported through the
/// fallback diagnostic path rather than escaping into application code.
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
///
/// Use this when logging is optional or disabled by configuration but call
/// sites should still behave as though a real logger is present. Validation
/// errors for unsupported attr values still surface normally.
final class SilentLogger extends Logger {
  /// Creates a silent logger.
  ///
  /// The optional logger [name] is retained as record metadata even though no
  /// output is written.
  SilentLogger({super.name}) : _core = LoggerCore();

  SilentLogger._(this._core, {super.name});

  final LoggerCore _core;

  /// Validates and snapshots the event without producing output.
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

  /// Returns a silent logger carrying additional persistent attrs.
  @override
  SilentLogger withAttrs(Map<String, Object?> attrs) =>
      SilentLogger._(_core.derive(attrs), name: name);
}

/// A custom-output logger that delivers each immutable [Record] to user
/// callback code.
///
/// The callback runs synchronously on the logging call path. Exceptions it
/// throws are contained and reported to the configured error hook or the
/// fallback diagnostic path, so callback failures do not escape into the
/// application operation being logged.
final class CallbackLogger extends Logger {
  /// Creates a callback logger.
  ///
  /// [callback] receives the fully constructed immutable record. [onError]
  /// observes callback failures; callback hooks should return quickly because
  /// they run on the logging call path.
  factory CallbackLogger(
    void Function(Record record) callback, {
    String? name,
    CallbackErrorHandler? onError,
  }) => CallbackLogger._(callback, LoggerCore(), name: name, onError: onError);

  CallbackLogger._(this._callback, this._core, {super.name, this._onError});

  final void Function(Record record) _callback;
  final LoggerCore _core;
  final CallbackErrorHandler? _onError;

  /// Builds the immutable record and synchronously invokes the callback.
  ///
  /// Callback exceptions are contained and reported through the configured
  /// error path.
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

  /// Returns a callback logger carrying additional persistent attrs.
  @override
  CallbackLogger withAttrs(Map<String, Object?> attrs) => CallbackLogger._(
    _callback,
    _core.derive(attrs),
    name: name,
    onError: _onError,
  );
}

/// A logger that forwards each event to multiple child loggers in order.
///
/// Child failures are contained so one destination does not prevent later
/// destinations from receiving the same event. [withAttrs] derives every
/// child. Lifecycle methods call equivalent child lifecycle methods when
/// those methods exist and rethrow the first lifecycle failure after all
/// children have been given a chance to complete.
///
/// ```dart
/// import 'dart:io';
/// import 'package:logsmith/logsmith.dart';
///
/// Future<void> main() async {
///   Directory('logs').createSync(recursive: true);
///   final log = CompositeLogger([
///     TerminalLogger.singleLine(name: 'checkout'),
///     FileLogger('logs/checkout.jsonl'),
///   ]);
///
///   log.info('payment captured', attrs: {'order_id': 'ord-7341'});
///   await log.close();
/// }
/// ```
final class CompositeLogger extends Logger {
  /// Creates a composite over a non-empty list of child [loggers].
  ///
  /// The list is copied into an immutable snapshot. Passing an empty list
  /// throws [ArgumentError].
  CompositeLogger(List<Logger> loggers)
    : _loggers = List.unmodifiable(loggers) {
    if (_loggers.isEmpty) {
      throw ArgumentError.value(loggers, 'loggers', 'must not be empty');
    }
  }

  CompositeLogger._(List<Logger> loggers)
    : _loggers = List.unmodifiable(loggers);

  final List<Logger> _loggers;

  /// Validates and snapshots the event, then forwards it to children in order.
  ///
  /// A child failure is reported through the fallback diagnostic path and does
  /// not prevent later children from receiving the event.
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

  /// Returns a composite whose children each carry the additional attrs.
  @override
  CompositeLogger withAttrs(Map<String, Object?> attrs) {
    final snapshot = Map<String, Object?>.unmodifiable(normalizeAttrs(attrs));
    return CompositeLogger._([
      for (final child in _loggers) child.withAttrs(snapshot),
    ]);
  }

  /// Flushes every child exposing equivalent lifecycle behavior.
  ///
  /// Children without a `flush` method are ignored. All flush operations are
  /// attempted; the first failure, if any, is rethrown after they settle.
  Future<void> flush() => _attemptLifecycle((child) => child.flush());

  /// Closes every child exposing equivalent lifecycle behavior.
  ///
  /// Children without a `close` method are ignored. All close operations are
  /// attempted; the first failure, if any, is rethrown after they settle.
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
