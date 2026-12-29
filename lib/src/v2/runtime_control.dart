import 'dart:collection';

import '../attr.dart';
import '../level.dart';
import 'fallback_diagnostics.dart';
import 'logger.dart';
import 'record.dart';
import 'time_source.dart';

/// Observer hook invoked for one controlled record decision.
///
/// Hooks are optional, mutable controller properties. A hook runs on the
/// logging call path or the replay path and should return quickly. Exceptions
/// thrown by a hook are contained and reported through the fallback
/// diagnostic path rather than escaping into application code.
typedef RuntimeControlHook = void Function(Record record);

/// Immutable snapshot of runtime-control accounting counters.
///
/// Counters are read from [RuntimeController.counters]; each read returns a
/// new snapshot that does not change as later events are processed.
final class RuntimeControlCounters {
  /// Creates an immutable counter snapshot.
  const RuntimeControlCounters({
    required this.filtered,
    required this.replayDropped,
    required this.replayed,
    required this.coalesced,
  });

  /// Events suppressed by the disabled state or minimum-level filtering, at
  /// admission or at replay time.
  final int filtered;

  /// Buffered events dropped from a full replay buffer, oldest first.
  final int replayDropped;

  /// Buffered events delivered during replay.
  ///
  /// Buffered events filtered at replay time count as [filtered] rather than
  /// [replayed].
  final int replayed;

  /// Repetitions suppressed by repeat coalescing.
  final int coalesced;

  @override
  bool operator ==(Object other) =>
      other is RuntimeControlCounters &&
      other.filtered == filtered &&
      other.replayDropped == replayDropped &&
      other.replayed == replayed &&
      other.coalesced == coalesced;

  @override
  int get hashCode => Object.hash(filtered, replayDropped, replayed, coalesced);

  @override
  String toString() =>
      'RuntimeControlCounters(filtered: $filtered, '
      'replayDropped: $replayDropped, replayed: $replayed, '
      'coalesced: $coalesced)';
}

/// Configuration for repeated-event coalescing.
///
/// A policy activates repeat coalescing only when assigned to
/// [RuntimeController.repeatPolicy]; the default controller state has no
/// policy and therefore suppresses nothing. [window] is a sliding inactivity
/// window, [passThrough] counts total consecutive occurrences including the
/// first, and [key] may override the default repeat identity.
final class RepeatCoalescingPolicy {
  /// Creates an immutable repeat-coalescing policy.
  const RepeatCoalescingPolicy({
    required this.window,
    required this.passThrough,
    this.key,
  });

  /// Sliding inactivity window that bounds one repeat burst.
  final Duration window;

  /// Number of consecutive occurrences emitted before repetitions are
  /// suppressed, including the first occurrence.
  final int passThrough;

  /// Optional caller-supplied repeat identity override.
  final String? Function(Record record)? key;
}

/// Explicit mutable runtime control state for one controlled pipeline.
///
/// A controller owns admission state ([minimumLevel], [enabled], [paused],
/// and [repeatPolicy]), accounting counters, and optional per-record hooks.
/// It is passed to [ControlledLogger] at composition time; there is no hidden
/// global or zone-based control plane.
///
/// Defaults suppress nothing: [minimumLevel] is [Level.trace], [enabled] is
/// true, [paused] is false, and [repeatPolicy] is null.
///
/// A controller keeps attached controlled compositions available for replay
/// until they are closed. Closing a controlled logger detaches it while a
/// controller shared with other compositions keeps governing the rest.
final class RuntimeController {
  /// Creates a controller with allow-all defaults.
  ///
  /// [timeSource] is the monotonic clock and scheduling capability shared with
  /// repeat coalescing. Production code omits it and uses [SystemTimeSource];
  /// tests inject [ManualTimeSource] for deterministic windows.
  RuntimeController({TimeSource? timeSource})
    : _timeSource = timeSource ?? SystemTimeSource();

  final TimeSource _timeSource;
  final List<_ControlledLoggerState> _states = [];

  /// Inclusive numeric minimum severity admitted by this controller.
  ///
  /// Defaults to [Level.trace], which admits every built-in level. Because
  /// filtering is numeric, [Level.info] and [Level.success] cannot be
  /// distinguished.
  Level minimumLevel = Level.trace;

  /// Whether admission is enabled.
  ///
  /// Defaults to true. When false, every event is suppressed and counted as
  /// filtered, including [Level.fatal].
  bool enabled = true;

  /// Repeat-coalescing configuration; null disables repeat coalescing.
  RepeatCoalescingPolicy? repeatPolicy;

  bool _paused = false;

  /// Whether delivery is paused into the bounded replay buffer.
  ///
  /// Defaults to false. While paused, validated and snapshotted events enter
  /// the bounded replay buffer instead of being delivered; filtering and
  /// repeat decisions are evaluated at replay time.
  bool get paused => _paused;

  /// Optional hook invoked when an event is filtered out.
  RuntimeControlHook? onFiltered;

  /// Optional hook invoked when replay-buffer overflow drops the oldest event.
  RuntimeControlHook? onReplayDropped;

  /// Optional hook invoked when a buffered event is replayed.
  RuntimeControlHook? onReplayed;

  /// Optional hook invoked when a repetition is coalesced.
  RuntimeControlHook? onCoalesced;

  int _filtered = 0;
  int _replayDropped = 0;
  int _replayed = 0;
  final int _coalesced = 0;

  /// Returns an immutable snapshot of this controller's counters.
  RuntimeControlCounters get counters => RuntimeControlCounters(
    filtered: _filtered,
    replayDropped: _replayDropped,
    replayed: _replayed,
    coalesced: _coalesced,
  );

  /// The monotonic time source shared with repeat coalescing.
  TimeSource get timeSource => _timeSource;

  /// Pauses delivery into the bounded replay buffer.
  ///
  /// Events accepted while paused are validated, snapshotted, and buffered
  /// instead of delivered. Calling [pause] while already paused is harmless.
  void pause() {
    _paused = true;
  }

  /// Replays buffered events in order, then resumes direct delivery.
  ///
  /// Each buffered event is evaluated against controller state at replay time,
  /// and replayed records receive replay-time timestamps. Calling [resume]
  /// while not paused is harmless.
  void resume() {
    if (!_paused) return;
    _paused = false;
    for (final state in List<_ControlledLoggerState>.of(_states)) {
      state._drainBuffer();
    }
  }

  void _attach(_ControlledLoggerState state) {
    _states.add(state);
  }

  void _detach(_ControlledLoggerState state) {
    _states.remove(state);
  }

  // Resolves pending repeat-burst state at a lifecycle boundary. Ticket 06
  // implements burst tracking and summary emission here.
  void _resolveRepeatState() {}

  void _reportReplayDropped(Record snapshot) {
    _replayDropped++;
    if (onReplayDropped != null) {
      _invokeHook(onReplayDropped, snapshot, 'onReplayDropped');
    }
  }

  void _admit(_ControlledEvent event, {required bool replayed}) {
    if (!enabled || event.level.value < minimumLevel.value) {
      _filtered++;
      if (onFiltered != null) {
        _invokeHook(onFiltered, event._snapshot(), 'onFiltered');
      }
      return;
    }
    // Repeat coalescing decision point: ticket 06 tracks repeat bursts here,
    // increments `coalesced`, invokes `onCoalesced`, and returns before
    // delivery for a suppressed repetition.
    if (replayed) {
      _replayed++;
      if (onReplayed != null) {
        _invokeHook(onReplayed, event._snapshot(), 'onReplayed');
      }
    }
    _deliver(event);
  }

  void _deliver(_ControlledEvent event) {
    try {
      event.target.log(
        event.level,
        event.message,
        attrs: event.attrs,
        error: event.error,
        stackTrace: event.stackTrace,
      );
    } catch (failure) {
      writeFallbackDiagnostic(
        'logsmith: controlled logger output failed: $failure',
      );
    }
  }

  void _invokeHook(RuntimeControlHook? hook, Record record, String hookName) {
    if (hook == null) return;
    try {
      hook(record);
    } catch (failure) {
      writeFallbackDiagnostic('logsmith: $hookName hook failed: $failure');
    }
  }
}

final class _ControlledEvent {
  const _ControlledEvent({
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

  Record _snapshot() => Record(
    time: DateTime.now(),
    level: level,
    message: message,
    attrs: attrs,
    name: target.name,
    error: error,
    stackTrace: stackTrace,
  );
}

final class _ControlledLoggerState {
  _ControlledLoggerState(this.root, this.controller, this.capacity) {
    controller._attach(this);
  }

  final Logger root;
  final RuntimeController controller;
  final int capacity;
  final Queue<_BufferedEvent> _buffer = Queue();
  bool _closed = false;

  void _accept(_ControlledEvent event) {
    if (_closed) {
      writeFallbackDiagnostic(
        'logsmith: record dropped — controlled logger is closed',
      );
      return;
    }
    if (controller.paused) {
      _bufferEvent(event);
      return;
    }
    controller._admit(event, replayed: false);
  }

  void _bufferEvent(_ControlledEvent event) {
    if (_buffer.length >= capacity) {
      final dropped = _buffer.removeFirst();
      controller._reportReplayDropped(dropped.snapshot);
    }
    _buffer.addLast(_BufferedEvent(event, event._snapshot()));
  }

  void _drainBuffer() {
    if (_buffer.isEmpty) return;
    final pending = List<_BufferedEvent>.of(_buffer);
    _buffer.clear();
    for (final buffered in pending) {
      controller._admit(buffered.event, replayed: true);
    }
  }

  Future<void> flush() async {
    _resolveBeforeLifecycle();
    await _invokeInnerLifecycle(flush: true);
  }

  Future<void> close() async {
    if (_closed) return;
    _resolveBeforeLifecycle();
    _closed = true;
    controller._detach(this);
    await _invokeInnerLifecycle(flush: false);
  }

  void _resolveBeforeLifecycle() {
    _drainBuffer();
    controller._resolveRepeatState();
  }

  Future<void> _invokeInnerLifecycle({required bool flush}) async {
    try {
      final result = flush
          ? (root as dynamic).flush()
          : (root as dynamic).close();
      if (result is Future) await result;
    } on NoSuchMethodError {
      return;
    }
  }
}

final class _BufferedEvent {
  const _BufferedEvent(this.event, this.snapshot);

  final _ControlledEvent event;
  final Record snapshot;
}

/// A logger that applies a [RuntimeController] to an inner logger.
///
/// Events pass through the controller before delivery to the inner logger.
/// With default controller state nothing is suppressed: every validated event
/// is delivered unchanged. While paused, validated and snapshotted events are
/// buffered and re-evaluated against controller state when they replay.
///
/// Filtered, replayed, and overflow-dropped events are visible through
/// [RuntimeController.counters] and the controller's optional hooks. Attrs are
/// validated at the call boundary even when an event is filtered, disabled, or
/// paused. Output failures from the inner logger and hook failures are
/// contained and reported through fallback diagnostics.
///
/// ```dart
/// final controller = RuntimeController();
/// final log = ControlledLogger(destination, controller: controller);
///
/// controller.minimumLevel = Level.warning;
/// log.info('filtered');
/// log.warning('delivered');
/// ```
final class ControlledLogger extends Logger {
  /// Creates a controlled wrapper around [inner].
  ///
  /// When [controller] is omitted, this logger creates and owns a controller
  /// with allow-all defaults. [replayCapacity] bounds the paused replay buffer
  /// and must be positive. Derived loggers returned by [withAttrs] share the
  /// same controller and replay state; independent compositions can use
  /// independent controllers.
  factory ControlledLogger(
    Logger inner, {
    RuntimeController? controller,
    int replayCapacity = 1024,
  }) {
    if (replayCapacity < 1) {
      throw ArgumentError.value(
        replayCapacity,
        'replayCapacity',
        'must be positive',
      );
    }
    final effectiveController = controller ?? RuntimeController();
    return ControlledLogger._(
      inner,
      _ControlledLoggerState(inner, effectiveController, replayCapacity),
    );
  }

  ControlledLogger._(Logger inner, this._state)
    : _inner = inner,
      super(name: inner.name);

  final Logger _inner;
  final _ControlledLoggerState _state;

  /// The controller governing this logger's pipeline.
  ///
  /// This is the supplied controller, or the controller this logger created
  /// when none was supplied. Derived loggers return the same controller.
  RuntimeController get controller => _state.controller;

  /// Validates and snapshots the event, then admits or suppresses it through
  /// the controller.
  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    final snapshot = Map<String, Object?>.unmodifiable(normalizeAttrs(attrs));
    _state._accept(
      _ControlledEvent(
        target: _inner,
        level: level,
        message: message,
        attrs: snapshot,
        error: error,
        stackTrace: error != null && stackTrace == null
            ? StackTrace.current
            : stackTrace,
      ),
    );
  }

  /// Replays buffered records according to then-current controls, resolves
  /// pending repeat state, then flushes the inner logger when it exposes
  /// equivalent lifecycle behavior.
  ///
  /// Flushing does not implicitly resume future paused operation: while the
  /// controller remains paused, later events continue to enter the replay
  /// buffer. Inner lifecycle failures propagate after buffered records have
  /// been replayed.
  Future<void> flush() => _state.flush();

  /// Replays buffered records according to then-current controls, resolves
  /// pending repeat state, then closes the inner logger when it exposes
  /// equivalent lifecycle behavior.
  ///
  /// This method is idempotent. Records logged after close are dropped and
  /// reported through the fallback diagnostic path rather than thrown back to
  /// the caller. Inner close failures propagate after buffered records have
  /// been replayed and the controlled logger is marked closed.
  Future<void> close() => _state.close();

  /// Returns a derived controlled logger sharing this logger's controller,
  /// replay state, and lifecycle while adding persistent [attrs].
  @override
  ControlledLogger withAttrs(Map<String, Object?> attrs) {
    final snapshot = Map<String, Object?>.unmodifiable(normalizeAttrs(attrs));
    return ControlledLogger._(_inner.withAttrs(snapshot), _state);
  }
}
