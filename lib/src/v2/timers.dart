import 'dart:async';

import '../attr.dart';
import '../level.dart';
import 'fallback_diagnostics.dart';
import 'logger.dart';
import 'time_source.dart';

const _logsmithKey = 'logsmith';
const _timerKey = 'timer';

/// Shared timer-family state owned by one [TimerLogger] root.
///
/// A timer family owns the monotonic [timeSource], the deterministic instance
/// ID sequence, and the active named-timer registry. [TimerLogger.withAttrs]
/// derivatives share the same family, while independent [TimerLogger]
/// pipelines have independent families.
final class TimerFamily {
  /// Creates a timer family backed by [timeSource].
  TimerFamily(this.timeSource);

  /// Monotonic time source shared by every timer in this family.
  final TimeSource timeSource;

  final Map<String, List<NamedTimer>> _activeByLabel =
      <String, List<NamedTimer>>{};
  int _nextSequence = 0;

  /// Allocates the next deterministic opaque timer instance ID.
  ///
  /// IDs are `timer-<n>` values with a one-based sequence unique within this
  /// family. The `timer-` prefix keeps timer IDs distinct from visual-scope
  /// IDs in the same pipeline.
  String allocateId() => 'timer-${++_nextSequence}';

  void addActive(NamedTimer timer) {
    (_activeByLabel[timer.label] ??= <NamedTimer>[]).add(timer);
  }

  void removeActive(NamedTimer timer) {
    final active = _activeByLabel[timer.label];
    if (active == null) return;
    active.remove(timer);
    if (active.isEmpty) _activeByLabel.remove(timer.label);
  }

  NamedTimer? mostRecentActive(String label) {
    final active = _activeByLabel[label];
    if (active == null || active.isEmpty) return null;
    return active.last;
  }
}

/// Internal capability seam implemented by timer-enabled loggers.
///
/// This interface is deliberately not exported from the public libraries. A
/// logger that wraps a timer-capable pipeline and must preserve timer behavior
/// implements this interface and returns a [TimerBinding] whose emitter is the
/// wrapper itself, so lifecycle records flow through the wrapper's attrs and
/// delivery rules. Loggers without timer capability return `null`, and the
/// public [TimerOperations] extension throws a documented [StateError].
abstract interface class TimerCapability {
  /// Returns the timer binding for this logger, or `null` when this logger has
  /// no timer capability.
  TimerBinding? get timerBinding;
}

/// Returns the timer binding for [logger], or `null` when [logger] is not
/// timer-capable.
///
/// Wrappers that delegate timer capability use this helper to inspect their
/// inner logger and then bind a new [TimerBinding] with themselves as the
/// emitter.
TimerBinding? timerBindingOf(Logger logger) {
  final capability = logger is TimerCapability
      ? logger as TimerCapability
      : null;
  return capability?.timerBinding;
}

/// Timer operations bound to one emitting logger and shared family state.
///
/// A binding pairs a [TimerFamily] with the [emitter] logger used for
/// lifecycle records. The emitting logger contributes its persistent attrs and
/// delivery pipeline, while the family contributes identity, label lookup, and
/// monotonic time.
final class TimerBinding {
  /// Creates a binding over [family] that emits records through [emitter].
  TimerBinding(this.family, this.emitter);

  /// The shared timer family.
  final TimerFamily family;

  /// The logger that emits timer lifecycle records.
  final Logger emitter;

  /// Starts a named timer and emits its `start` lifecycle record.
  ///
  /// [attrs] are snapshotted and validated before the timer is registered, and
  /// carry forward to the terminal record. Returns a [TimerHandle] for explicit
  /// termination. Starting the same [label] again creates a distinct timer
  /// instance; label convenience targets the most recent active match.
  TimerHandle startTimer(
    String label, {
    Map<String, Object?> attrs = const {},
  }) {
    final startAttrs = _snapshotCallerAttrs(attrs);
    final timer = NamedTimer(
      family: family,
      binding: this,
      id: family.allocateId(),
      label: label,
      startedAt: family.timeSource.monotonicNow(),
      startAttrs: startAttrs,
    );
    family.addActive(timer);
    try {
      _emitStart(timer);
    } catch (_) {
      timer.abandon();
      rethrow;
    }
    return timer.handle;
  }

  /// Ends the most recent active named timer matching [label].
  ///
  /// Throws [StateError] when no active timer matches [label]. Supplying an
  /// [error] makes the outcome `failure` and attaches the error and optional
  /// [stackTrace] as ordinary record metadata; otherwise the outcome is
  /// `success`.
  void endTimer(
    String label, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    _requireActive(label)
        .end(attrs: attrs, error: error, stackTrace: stackTrace);
  }

  /// Cancels the most recent active named timer matching [label].
  ///
  /// Throws [StateError] when no active timer matches [label]. Cancellation is
  /// an explicit `cancelled` outcome and never cancels application work.
  void cancelTimer(String label, {Map<String, Object?> attrs = const {}}) {
    _requireActive(label).cancel(attrs: attrs);
  }

  /// Starts a root scoped operation timer and emits its `start` record.
  ///
  /// [attrs] are snapshotted and validated before timer state changes, and
  /// carry forward to the terminal record. Returns a [TimerHandle] for explicit
  /// termination. Scoped operation records carry the ordered `path`, one-based
  /// `depth`, and a `parent_id` when nested.
  TimerHandle startOperation(
    String label, {
    Map<String, Object?> attrs = const {},
  }) => _startOperation(label, attrs: attrs, parent: null);

  /// Measures a root synchronous operation with [label].
  ///
  /// The operation ends when [body] returns; a `Future` returned from [body]
  /// is only a returned value, so the operation ends immediately. Thrown errors
  /// are recorded as a failure and rethrown unchanged, and automatic lifecycle
  /// emission is contained.
  T time<T>(
    String label,
    T Function(MeasurementContext measure) body, {
    Map<String, Object?> attrs = const {},
  }) => _runLexical(label, body, attrs: attrs, parent: null);

  /// Measures a root asynchronous operation with [label].
  ///
  /// The operation ends when the returned future settles. Failures are
  /// recorded and complete unchanged, and automatic lifecycle emission is
  /// contained.
  Future<T> timeAsync<T>(
    String label,
    Future<T> Function(MeasurementContext measure) body, {
    Map<String, Object?> attrs = const {},
  }) => _runLexicalAsync(label, body, attrs: attrs, parent: null);

  TimerHandle _startOperation(
    String label, {
    required Map<String, Object?> attrs,
    required _OperationTimer? parent,
  }) => _beginOperation(
    label,
    attrs: attrs,
    parent: parent,
    containEmission: false,
  ).handle;

  T _runLexical<T>(
    String label,
    T Function(MeasurementContext measure) body, {
    required Map<String, Object?> attrs,
    required _OperationTimer? parent,
  }) {
    final operation = _beginOperation(
      label,
      attrs: attrs,
      parent: parent,
      containEmission: true,
    );
    final context = MeasurementContext._(operation);
    final T result;
    try {
      result = body(context);
    } catch (error, stackTrace) {
      operation._endContained(error: error, stackTrace: stackTrace);
      Error.throwWithStackTrace(error, stackTrace);
    }
    operation._endContained();
    return result;
  }

  Future<T> _runLexicalAsync<T>(
    String label,
    Future<T> Function(MeasurementContext measure) body, {
    required Map<String, Object?> attrs,
    required _OperationTimer? parent,
  }) {
    final operation = _beginOperation(
      label,
      attrs: attrs,
      parent: parent,
      containEmission: true,
    );
    final context = MeasurementContext._(operation);
    final Future<T> pending;
    try {
      pending = body(context);
    } catch (error, stackTrace) {
      operation._endContained(error: error, stackTrace: stackTrace);
      return Future<T>.error(error, stackTrace);
    }
    return pending.then<T>(
      (value) {
        operation._endContained();
        return value;
      },
      onError: (Object error, StackTrace stackTrace) {
        operation._endContained(error: error, stackTrace: stackTrace);
        Error.throwWithStackTrace(error, stackTrace);
      },
    );
  }

  _OperationTimer _beginOperation(
    String label, {
    required Map<String, Object?> attrs,
    required _OperationTimer? parent,
    required bool containEmission,
  }) {
    final startAttrs = _snapshotCallerAttrs(attrs);
    final path = List<String>.unmodifiable(<String>[...?parent?.path, label]);
    final operation = _OperationTimer(
      binding: this,
      id: family.allocateId(),
      label: label,
      startedAt: family.timeSource.monotonicNow(),
      startAttrs: startAttrs,
      parentId: parent?.id,
      path: path,
      depth: path.length,
    );
    if (containEmission) {
      operation._emitStartContained();
    } else {
      operation._emitStart();
    }
    return operation;
  }

  NamedTimer _requireActive(String label) {
    final timer = family.mostRecentActive(label);
    if (timer == null) {
      throw StateError('logsmith: no active timer for label "$label"');
    }
    return timer;
  }

  void _emitStart(NamedTimer timer) {
    final attrs = mergeAttrs(timer.startAttrs, {
      _logsmithKey: {
        _timerKey: {'id': timer.id, 'label': timer.label, 'phase': 'start'},
      },
    });
    emitter.log(Level.info, 'timer started: ${timer.label}', attrs: attrs);
  }

  void _emitEnd({
    required String id,
    required String label,
    required Map<String, Object?> startAttrs,
    required Map<String, Object?> terminalAttrs,
    required _TimerOutcome outcome,
    required Duration duration,
    required Object? error,
    required StackTrace? stackTrace,
  }) {
    final callerAttrs = mergeAttrs(startAttrs, terminalAttrs);
    final attrs = mergeAttrs(callerAttrs, {
      _logsmithKey: {
        _timerKey: {
          'id': id,
          'label': label,
          'phase': 'end',
          'outcome': outcome.wireName,
          'duration': duration,
        },
      },
    });
    emitter.log(
      outcome.level,
      '${outcome.messagePrefix}: $label',
      attrs: attrs,
      error: error,
      stackTrace: stackTrace,
    );
  }

  void _emitOperationStart(_OperationTimer operation) {
    final attrs = mergeAttrs(operation.startAttrs, {
      _logsmithKey: {_timerKey: operation._payload(phase: 'start')},
    });
    emitter.log(
      Level.info,
      'operation started: ${operation.label}',
      attrs: attrs,
    );
  }

  void _emitOperationEnd({
    required _OperationTimer operation,
    required Map<String, Object?> terminalAttrs,
    required _OperationOutcome outcome,
    required Duration duration,
    Object? error,
    StackTrace? stackTrace,
  }) {
    final callerAttrs = mergeAttrs(operation.startAttrs, terminalAttrs);
    final attrs = mergeAttrs(callerAttrs, {
      _logsmithKey: {
        _timerKey: operation._payload(
          phase: 'end',
          outcome: outcome,
          duration: duration,
        ),
      },
    });
    emitter.log(
      outcome.level,
      '${outcome.messagePrefix}: ${operation.label}',
      attrs: attrs,
      error: error,
      stackTrace: stackTrace,
    );
  }
}

/// A timer-enabled logger adapter.
///
/// `TimerLogger` wraps any [Logger] and owns timer-family state: the label
/// registry, deterministic opaque instance IDs, monotonic start times, and the
/// injected [TimeSource]. Timer capability is not part of the base [Logger]
/// interface; timer operations are exposed through the [TimerOperations]
/// extension and throw a documented [StateError] when a pipeline has no
/// timer-capable adapter.
///
/// Canonical composition places the timer adapter outside delivery control:
/// measurement happens before control or asynchronous delivery, while the
/// emitted lifecycle records remain ordinary records for the inner pipeline.
/// Ending or cancelling computes the duration and terminal outcome
/// synchronously before the record enters delivery, so `AsyncLogger` can delay
/// or reorder delivery but cannot change a measured duration.
///
/// [withAttrs] returns a derived [TimerLogger] that shares the same timer
/// family while deriving the inner logger. Independent `TimerLogger` pipelines
/// have independent ID sequences, label registries, and time sources.
///
/// Named timers emit `logsmith.timer` lifecycle records:
///
/// - start: `id`, `label`, and `phase: 'start'` at [Level.info];
/// - end: the same identity fields plus `phase: 'end'`, `outcome`
///   (`success`, `failure`, or `cancelled`), and typed `duration`.
///
/// Successful ends use [Level.success], failures use [Level.error], and
/// cancellations use [Level.warning]. Start attrs carry forward and terminal
/// attrs deep-merge over them; the reserved `logsmith` payload cannot be
/// overwritten by caller attrs.
///
/// There is no timeout, hidden finalization, or close-time cancellation.
/// Active timers remain active until an explicit end or cancel, and closing or
/// flushing this adapter does not end, cancel, or finalize them.
///
/// ```dart
/// import 'package:logsmith/logsmith_core.dart';
///
/// void main() {
///   final log = TimerLogger(CallbackLogger((record) {
///     // Handle ordinary and timer lifecycle records.
///   }, name: 'checkout'));
///
///   final handle = log.startTimer('load', attrs: {'route': '/orders'});
///   handle.end(attrs: {'rows': 3});
/// }
/// ```
final class TimerLogger extends Logger implements TimerCapability {
  /// Creates a timer adapter around [inner].
  ///
  /// [timeSource] defaults to [SystemTimeSource]; tests inject
  /// [ManualTimeSource] for deterministic measurement. The optional [name] is
  /// this adapter's logger name and defaults to the inner logger's name.
  TimerLogger(Logger inner, {TimeSource? timeSource, String? name})
    : this._(
        inner,
        TimerFamily(timeSource ?? SystemTimeSource()),
        name: name ?? inner.name,
      );

  TimerLogger._(this._inner, this._family, {super.name});

  final Logger _inner;
  final TimerFamily _family;

  /// Internal timer capability bound to this logger instance.
  @override
  TimerBinding get timerBinding => TimerBinding(_family, this);

  /// Forwards ordinary records to the inner logger unchanged.
  ///
  /// Timer lifecycle records are ordinary records for the inner pipeline, so
  /// level filtering, pause/replay, repeat coalescing, and asynchronous
  /// delivery apply to them normally. Suppressed delivery does not alter timer
  /// state, and paused delivery never pauses measured operation time.
  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    _inner.log(
      level,
      message,
      attrs: attrs,
      error: error,
      stackTrace: stackTrace,
    );
  }

  /// Returns a derived timer logger sharing this timer family.
  ///
  /// Persistent [attrs] are applied to the derived inner logger, so lifecycle
  /// records started through the derived logger carry those attrs. Timer IDs,
  /// the active label registry, and the time source remain shared with this
  /// family.
  @override
  TimerLogger withAttrs(Map<String, Object?> attrs) =>
      TimerLogger._(_inner.withAttrs(attrs), _family, name: name);

  /// Flushes the inner logger when it exposes equivalent lifecycle behavior.
  ///
  /// Flushing never ends or cancels active timers.
  Future<void> flush() =>
      _forwardLifecycle((inner) => (inner as dynamic).flush() as Object?);

  /// Closes the inner logger when it exposes equivalent lifecycle behavior.
  ///
  /// Closing never ends or cancels active timers. Late lifecycle logging after
  /// close follows the inner logger's close semantics.
  Future<void> close() =>
      _forwardLifecycle((inner) => (inner as dynamic).close() as Object?);

  Future<void> _forwardLifecycle(Object? Function(Logger inner) invoke) async {
    try {
      final result = invoke(_inner);
      if (result is Future) await result;
    } on NoSuchMethodError {
      return;
    }
  }
}

typedef _TimerEndCallback = void Function(
  Map<String, Object?> attrs,
  Object? error,
  StackTrace? stackTrace,
);
typedef _TimerCancelCallback = void Function(Map<String, Object?> attrs);

/// Handle for one started timer instance.
///
/// A handle finalizes only its own timer instance, regardless of label
/// duplicates or newer active timers with the same label. The first terminal
/// call wins: later [end] or [cancel] calls on the same handle are harmless
/// no-ops and emit no additional records.
final class TimerHandle {
  TimerHandle._({required this._onEnd, required this._onCancel});

  final _TimerEndCallback _onEnd;
  final _TimerCancelCallback _onCancel;

  /// Ends this timer with outcome `success`, or `failure` when [error] is
  /// supplied.
  ///
  /// Supplying an [error] attaches it and the optional [stackTrace] as normal
  /// record error/stack metadata. [attrs] deep-merge over start attrs. Later
  /// calls after a terminal outcome are no-ops.
  void end({
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    _onEnd(attrs, error, stackTrace);
  }

  /// Cancels this timer with the explicit `cancelled` outcome.
  ///
  /// Cancellation finalizes only the measurement record and never cancels
  /// application work. [attrs] deep-merge over start attrs. Later calls after
  /// a terminal outcome are no-ops.
  void cancel({Map<String, Object?> attrs = const {}}) {
    _onCancel(attrs);
  }
}

/// Measurement context for starting nested scoped operation timers.
///
/// A measurement context is supplied to the lexical [TimerOperations.time] and
/// [TimerOperations.timeAsync] callbacks. It starts nested child operations
/// whose lifecycle records carry `parent_id`, the ordered `path`, and one-based
/// `depth`. It is not a [Logger]: ordinary records logged while an operation is
/// active remain ordinary records and are not members of the measured
/// operation.
///
/// A context is valid only while its parent operation is active: until the
/// synchronous callback returns, or until the asynchronous callback's returned
/// future settles. Using a context after its parent operation has ended throws
/// [StateError].
final class MeasurementContext {
  MeasurementContext._(this._operation);

  final _OperationTimer _operation;

  /// Starts a nested child operation timer and emits its `start` record.
  ///
  /// The child record carries this operation's `id` as `parent_id`, the
  /// ordered `path` from the root operation to the child, and one-based
  /// `depth`. [attrs] are snapshotted and validated before timer state changes,
  /// and carry forward to the terminal record.
  ///
  /// Throws [StateError] when this context's parent operation has already
  /// ended.
  TimerHandle startOperation(
    String label, {
    Map<String, Object?> attrs = const {},
  }) {
    _ensureActive();
    return _operation.binding._startOperation(
      label,
      attrs: attrs,
      parent: _operation,
    );
  }

  /// Measures a nested synchronous child operation with [label].
  ///
  /// The callback receives a [MeasurementContext] for this child operation and
  /// the child ends when the callback returns. A `Future` returned from the
  /// callback is only a returned value; the child ends immediately. Thrown
  /// errors are recorded as a failure and rethrown unchanged. Automatic
  /// lifecycle emission is contained so logging failure cannot replace the
  /// callback result or mask its error.
  ///
  /// Throws [StateError] when this context's parent operation has already
  /// ended.
  T time<T>(
    String label,
    T Function(MeasurementContext measure) body, {
    Map<String, Object?> attrs = const {},
  }) {
    _ensureActive();
    return _operation.binding._runLexical(
      label,
      body,
      attrs: attrs,
      parent: _operation,
    );
  }

  /// Measures a nested asynchronous child operation with [label].
  ///
  /// The callback receives a [MeasurementContext] for this child operation and
  /// the child ends when the returned future settles. Failures are recorded and
  /// complete unchanged. Automatic lifecycle emission is contained so logging
  /// failure cannot replace the callback result or mask its error.
  ///
  /// Throws [StateError] when this context's parent operation has already
  /// ended.
  Future<T> timeAsync<T>(
    String label,
    Future<T> Function(MeasurementContext measure) body, {
    Map<String, Object?> attrs = const {},
  }) {
    _ensureActive();
    return _operation.binding._runLexicalAsync(
      label,
      body,
      attrs: attrs,
      parent: _operation,
    );
  }

  void _ensureActive() {
    if (_operation.isTerminal) {
      throw StateError(
        'logsmith: measurement context is no longer active; '
        'the parent operation has already ended',
      );
    }
  }
}

/// Timer operations for timer-capable logger pipelines.
///
/// These extension methods are available on every [Logger], but they require
/// a timer-capable pipeline, normally a [TimerLogger] or a wrapper that
/// delegates timer capability to one. Calling them on a pipeline with no timer
/// capability throws a [StateError].
///
/// Named timers support handles and label convenience; scoped operations
/// support manual handles plus lexical [time] and [timeAsync] forms whose
/// callbacks receive a [MeasurementContext] for starting nested operations.
///
/// Label convenience methods (`endTimer` and `cancelTimer`) target the most
/// recent active timer with the matching label. Duplicate labels are allowed
/// and disambiguated by timer instance; after the newest matching timer
/// completes, label lookup falls back to an older active duplicate. Ending or
/// cancelling an unknown or inactive label throws [StateError] as programmer
/// misuse.
extension TimerOperations on Logger {
  /// Starts a named timer with [label] and emits its `start` record.
  ///
  /// [attrs] are snapshotted and carry forward to the terminal record.
  ///
  /// Throws [StateError] when this logger pipeline has no timer capability.
  TimerHandle startTimer(
    String label, {
    Map<String, Object?> attrs = const {},
  }) => _requireTimerBinding(this).startTimer(label, attrs: attrs);

  /// Ends the most recent active timer matching [label].
  ///
  /// [attrs] deep-merge over the timer's start attrs. Supplying an [error]
  /// makes the outcome `failure`; otherwise it is `success`.
  ///
  /// Throws [StateError] when this pipeline has no timer capability or when no
  /// active timer matches [label].
  void endTimer(
    String label, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) =>
      _requireTimerBinding(this)
          .endTimer(label, attrs: attrs, error: error, stackTrace: stackTrace);

  /// Cancels the most recent active timer matching [label].
  ///
  /// [attrs] deep-merge over the timer's start attrs.
  ///
  /// Throws [StateError] when this pipeline has no timer capability or when no
  /// active timer matches [label].
  void cancelTimer(String label, {Map<String, Object?> attrs = const {}}) =>
      _requireTimerBinding(this).cancelTimer(label, attrs: attrs);

  /// Starts a root scoped operation timer with [label] and emits its `start`
  /// record.
  ///
  /// [attrs] are snapshotted and carry forward to the terminal record.
  /// Operation records carry the ordered `path`, one-based `depth`, and a
  /// `parent_id` when nested. Use a [MeasurementContext] to start nested child
  /// operations.
  ///
  /// Throws [StateError] when this logger pipeline has no timer capability.
  TimerHandle startOperation(
    String label, {
    Map<String, Object?> attrs = const {},
  }) => _requireTimerBinding(this).startOperation(label, attrs: attrs);

  /// Measures a synchronous operation with [label] and returns the callback
  /// result unchanged.
  ///
  /// The operation ends when [body] returns; a `Future` returned from [body]
  /// is only a returned value, so the operation ends immediately. Thrown errors
  /// are recorded as a failure and rethrown unchanged. Automatic lifecycle
  /// emission is contained so logging failure cannot replace the callback
  /// result or mask its error. The callback receives a [MeasurementContext]
  /// for starting nested child operations.
  ///
  /// Throws [StateError] when this logger pipeline has no timer capability.
  T time<T>(
    String label,
    T Function(MeasurementContext measure) body, {
    Map<String, Object?> attrs = const {},
  }) => _requireTimerBinding(this).time(label, body, attrs: attrs);

  /// Measures an asynchronous operation with [label] and completes with the
  /// callback result unchanged.
  ///
  /// The operation ends when the returned future settles. Failures are
  /// recorded as a failure and complete unchanged. Automatic lifecycle
  /// emission is contained so logging failure cannot replace the callback
  /// result or mask its error. The callback receives a [MeasurementContext]
  /// for starting nested child operations.
  ///
  /// Throws [StateError] when this logger pipeline has no timer capability.
  Future<T> timeAsync<T>(
    String label,
    Future<T> Function(MeasurementContext measure) body, {
    Map<String, Object?> attrs = const {},
  }) => _requireTimerBinding(this).timeAsync(label, body, attrs: attrs);
}

TimerBinding _requireTimerBinding(Logger logger) {
  final binding = timerBindingOf(logger);
  if (binding == null) {
    throw StateError(
      'logsmith: timer operations require a timer-capable logger pipeline; '
      'wrap the destination in TimerLogger',
    );
  }
  return binding;
}

Map<String, Object?> _snapshotCallerAttrs(Map<String, Object?> attrs) {
  final normalized = normalizeAttrs(attrs);
  normalized.remove(_logsmithKey);
  return Map<String, Object?>.unmodifiable(normalized);
}

enum _TimerOutcome {
  success('success', Level.success, 'timer completed'),
  failure('failure', Level.error, 'timer failed'),
  cancelled('cancelled', Level.warning, 'timer cancelled');

  const _TimerOutcome(this.wireName, this.level, this.messagePrefix);

  final String wireName;
  final Level level;
  final String messagePrefix;
}

enum _OperationOutcome {
  success('success', Level.success, 'operation completed'),
  failure('failure', Level.error, 'operation failed'),
  cancelled('cancelled', Level.warning, 'operation cancelled');

  const _OperationOutcome(this.wireName, this.level, this.messagePrefix);

  final String wireName;
  final Level level;
  final String messagePrefix;
}

final class NamedTimer {
  NamedTimer({
    required this.family,
    required this.binding,
    required this.id,
    required this.label,
    required this.startedAt,
    required this.startAttrs,
  });

  final TimerFamily family;
  final TimerBinding binding;
  final String id;
  final String label;
  final Duration startedAt;
  final Map<String, Object?> startAttrs;
  bool _terminal = false;

  TimerHandle get handle => TimerHandle._(
    onEnd: (attrs, error, stackTrace) =>
        end(attrs: attrs, error: error, stackTrace: stackTrace),
    onCancel: (attrs) => cancel(attrs: attrs),
  );

  void end({
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (_terminal) return;
    final terminalAttrs = _snapshotCallerAttrs(attrs);
    final duration = family.timeSource.monotonicNow() - startedAt;
    final outcome = error == null
        ? _TimerOutcome.success
        : _TimerOutcome.failure;
    _finish(
      terminalAttrs: terminalAttrs,
      outcome: outcome,
      duration: duration,
      error: error,
      stackTrace: stackTrace,
    );
  }

  void cancel({Map<String, Object?> attrs = const {}}) {
    if (_terminal) return;
    final terminalAttrs = _snapshotCallerAttrs(attrs);
    final duration = family.timeSource.monotonicNow() - startedAt;
    _finish(
      terminalAttrs: terminalAttrs,
      outcome: _TimerOutcome.cancelled,
      duration: duration,
    );
  }

  void abandon() {
    _terminal = true;
    family.removeActive(this);
  }

  void _finish({
    required Map<String, Object?> terminalAttrs,
    required _TimerOutcome outcome,
    required Duration duration,
    Object? error,
    StackTrace? stackTrace,
  }) {
    _terminal = true;
    family.removeActive(this);
    binding._emitEnd(
      id: id,
      label: label,
      startAttrs: startAttrs,
      terminalAttrs: terminalAttrs,
      outcome: outcome,
      duration: duration,
      error: error,
      stackTrace: stackTrace,
    );
  }
}

final class _OperationTimer {
  _OperationTimer({
    required this.binding,
    required this.id,
    required this.label,
    required this.startedAt,
    required this.startAttrs,
    required this.parentId,
    required this.path,
    required this.depth,
  });

  final TimerBinding binding;
  final String id;
  final String label;
  final Duration startedAt;
  final Map<String, Object?> startAttrs;
  final String? parentId;
  final List<String> path;
  final int depth;
  bool _terminal = false;

  TimerFamily get family => binding.family;

  bool get isTerminal => _terminal;

  TimerHandle get handle => TimerHandle._(
    onEnd: (attrs, error, stackTrace) =>
        end(attrs: attrs, error: error, stackTrace: stackTrace),
    onCancel: (attrs) => cancel(attrs: attrs),
  );

  Map<String, Object?> _payload({
    required String phase,
    _OperationOutcome? outcome,
    Duration? duration,
  }) => <String, Object?>{
    'id': id,
    'label': label,
    'phase': phase,
    'parent_id': ?parentId,
    'path': path,
    'depth': depth,
    'outcome': ?outcome?.wireName,
    'duration': ?duration,
  };

  void _emitStart() {
    binding._emitOperationStart(this);
  }

  void _emitStartContained() {
    try {
      binding._emitOperationStart(this);
    } catch (failure) {
      writeFallbackDiagnostic(
        'logsmith: operation timer start failed: $failure',
      );
    }
  }

  void end({
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (_terminal) return;
    final terminalAttrs = _snapshotCallerAttrs(attrs);
    final duration = family.timeSource.monotonicNow() - startedAt;
    final outcome = error == null
        ? _OperationOutcome.success
        : _OperationOutcome.failure;
    _finish(
      terminalAttrs: terminalAttrs,
      outcome: outcome,
      duration: duration,
      error: error,
      stackTrace: stackTrace,
      contained: false,
    );
  }

  void cancel({Map<String, Object?> attrs = const {}}) {
    if (_terminal) return;
    final terminalAttrs = _snapshotCallerAttrs(attrs);
    final duration = family.timeSource.monotonicNow() - startedAt;
    _finish(
      terminalAttrs: terminalAttrs,
      outcome: _OperationOutcome.cancelled,
      duration: duration,
      contained: false,
    );
  }

  void _endContained({Object? error, StackTrace? stackTrace}) {
    if (_terminal) return;
    final duration = family.timeSource.monotonicNow() - startedAt;
    final outcome = error == null
        ? _OperationOutcome.success
        : _OperationOutcome.failure;
    _finish(
      terminalAttrs: const <String, Object?>{},
      outcome: outcome,
      duration: duration,
      error: error,
      stackTrace: stackTrace,
      contained: true,
    );
  }

  void _finish({
    required Map<String, Object?> terminalAttrs,
    required _OperationOutcome outcome,
    required Duration duration,
    Object? error,
    StackTrace? stackTrace,
    required bool contained,
  }) {
    _terminal = true;
    void emit() => binding._emitOperationEnd(
      operation: this,
      terminalAttrs: terminalAttrs,
      outcome: outcome,
      duration: duration,
      error: error,
      stackTrace: stackTrace,
    );
    if (contained) {
      try {
        emit();
      } catch (failure) {
        writeFallbackDiagnostic(
          'logsmith: operation timer end failed: $failure',
        );
      }
    } else {
      emit();
    }
  }
}
