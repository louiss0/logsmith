import 'dart:collection';

import '../attr.dart';
import '../level.dart';
import 'fallback_diagnostics.dart';
import 'logger.dart';
import 'record.dart';
import 'repeat_identity.dart';
import 'reserved_attrs.dart';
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
  ///
  /// A repeat-burst summary suppressed by then-current filtering also counts
  /// here.
  final int filtered;

  /// Buffered events dropped from a full replay buffer, oldest first.
  final int replayDropped;

  /// Buffered events delivered during replay.
  ///
  /// Buffered events filtered at replay time count as [filtered] rather than
  /// [replayed]. A repeat-burst summary buffered while paused is a buffered
  /// event for this accounting.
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
///
/// Values are validated with [ArgumentError] when assigned to
/// [RuntimeController.repeatPolicy]:
///
/// - [passThrough] must be at least 1; an allowance of 1 emits only the first
///   occurrence of a burst, and the second consecutive matching occurrence is
///   the first suppressed one. An allowance of 0 is rejected because it would
///   suppress distinct first occurrences.
/// - [window] must not be negative. A zero window disables coalescing: every
///   occurrence is its own burst, no repetition is suppressed, and no summary
///   is emitted.
final class RepeatCoalescingPolicy {
  /// Creates an immutable repeat-coalescing policy.
  const RepeatCoalescingPolicy({
    required this.window,
    required this.passThrough,
    this.key,
  });

  /// Sliding inactivity window that bounds one repeat burst.
  ///
  /// Each matching repeat extends the burst by cancelling and rescheduling at
  /// most one pending expiration callback through the controller's
  /// [TimeSource].
  final Duration window;

  /// Number of consecutive occurrences emitted before repetitions are
  /// suppressed, including the first occurrence.
  final int passThrough;

  /// Optional caller-supplied repeat identity override.
  ///
  /// The callback receives a snapshot record carrying the effective attrs
  /// known to the controlled pipeline and returns a repeat identity string. A
  /// non-null result replaces the default identity for that record; returning
  /// `null` falls back to the default identity. Exceptions thrown by [key] are
  /// contained and reported through fallback diagnostics, and that record
  /// also falls back to the default identity.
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
///
/// Repeat-burst state belongs to one controlled pipeline family: a
/// [ControlledLogger] and its [ControlledLogger.withAttrs] derivatives share
/// bursts, while separate compositions attached to the same controller keep
/// independent burst state. Counters and hooks aggregate on the controller.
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

  RepeatCoalescingPolicy? _repeatPolicy;

  /// Repeat-coalescing configuration; null disables repeat coalescing.
  ///
  /// Assigning a policy validates it and throws [ArgumentError] for a negative
  /// [RepeatCoalescingPolicy.window] or a [RepeatCoalescingPolicy.passThrough]
  /// below 1. Replacing or clearing a policy ends active bursts at their next
  /// admission, scheduled expiry, or lifecycle boundary; each burst keeps the
  /// policy that started it.
  RepeatCoalescingPolicy? get repeatPolicy => _repeatPolicy;

  /// Sets the repeat-coalescing policy after validating it.
  set repeatPolicy(RepeatCoalescingPolicy? policy) {
    if (policy != null) {
      if (policy.passThrough < 1) {
        throw ArgumentError.value(
          policy.passThrough,
          'passThrough',
          'must be at least 1',
        );
      }
      if (policy.window.isNegative) {
        throw ArgumentError.value(
          policy.window,
          'window',
          'must not be negative',
        );
      }
    }
    _repeatPolicy = policy;
  }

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
  int _coalesced = 0;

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
  /// Pausing does not stop the repeat quiet window: a burst that expires while
  /// paused produces a summary that enters the pause buffer for replay.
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

  void _reportFiltered(_ControlledEvent event) {
    _filtered++;
    if (onFiltered != null) {
      _invokeHook(onFiltered, event._snapshot(), 'onFiltered');
    }
  }

  void _reportReplayDropped(Record snapshot) {
    _replayDropped++;
    if (onReplayDropped != null) {
      _invokeHook(onReplayDropped, snapshot, 'onReplayDropped');
    }
  }

  void _reportCoalesced(Record snapshot) {
    _coalesced++;
    if (onCoalesced != null) {
      _invokeHook(onCoalesced, snapshot, 'onCoalesced');
    }
  }

  void _admit(
    _ControlledLoggerState state,
    _ControlledEvent event, {
    required bool replayed,
  }) {
    if (!enabled || event.level.value < minimumLevel.value) {
      _reportFiltered(event);
      return;
    }
    if (!event.isSummary) {
      final suppressed = state._evaluateRepeat(this, event, _repeatPolicy);
      if (suppressed) return;
    }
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
    required this.effectiveAttrs,
    required this.error,
    required this.stackTrace,
    this.isSummary = false,
  });

  final Logger target;
  final Level level;
  final String message;

  /// Call-site attrs forwarded to [target] for ordinary delivery.
  final Map<String, Object?> attrs;

  /// Effective attrs known to the controlled pipeline: persistent attrs
  /// applied through [ControlledLogger.withAttrs] merged under call-site
  /// attrs. Used for repeat identity, hook snapshots, and summaries.
  final Map<String, Object?> effectiveAttrs;

  final Object? error;
  final StackTrace? stackTrace;
  final bool isSummary;

  Record _snapshot() => Record(
    time: DateTime.now(),
    level: level,
    message: message,
    attrs: effectiveAttrs,
    name: target.name,
    error: error,
    stackTrace: stackTrace,
  );
}

final class _RepeatBurst {
  _RepeatBurst({
    required this.identity,
    required this.policy,
    required this.representative,
  });

  final String identity;
  final RepeatCoalescingPolicy policy;

  /// First admitted occurrence of the burst. The burst summary uses this
  /// record's level, message, effective attrs, error, and stack trace, and
  /// delivers through its target inner logger.
  final _ControlledEvent representative;

  int occurrences = 1;
  int suppressed = 0;
  Duration lastActivity = Duration.zero;
  ScheduledCallback? timer;
  int expiryGeneration = 0;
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
  bool _resolvingLifecycle = false;
  _RepeatBurst? _burst;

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
    controller._admit(this, event, replayed: false);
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
      controller._admit(this, buffered.event, replayed: true);
    }
  }

  bool _evaluateRepeat(
    RuntimeController controller,
    _ControlledEvent event,
    RepeatCoalescingPolicy? policy,
  ) {
    final now = controller.timeSource.monotonicNow();
    var burst = _burst;
    if (burst != null) {
      final policyChanged = policy == null || !identical(burst.policy, policy);
      final expired =
          !policyChanged && now - burst.lastActivity >= burst.policy.window;
      if (policyChanged || expired) {
        _burst = null;
        _finishBurst(controller, burst);
        burst = null;
      }
    }
    if (policy == null) return false;

    final identity = _repeatIdentity(policy, event);
    if (burst != null && burst.identity == identity) {
      burst.occurrences++;
      burst.lastActivity = now;
      if (policy.window > Duration.zero) {
        _scheduleBurstExpiry(controller, burst);
      }
      if (burst.occurrences <= policy.passThrough) {
        return false;
      }
      burst.suppressed++;
      controller._reportCoalesced(event._snapshot());
      return true;
    }
    if (burst != null) {
      _burst = null;
      _finishBurst(controller, burst);
    }
    final started = _RepeatBurst(
      identity: identity,
      policy: policy,
      representative: event,
    )..lastActivity = now;
    _burst = started;
    if (policy.window > Duration.zero) {
      _scheduleBurstExpiry(controller, started);
    }
    return false;
  }

  void _scheduleBurstExpiry(RuntimeController controller, _RepeatBurst burst) {
    burst.timer?.cancel();
    final generation = ++burst.expiryGeneration;
    burst.timer = controller.timeSource.schedule(burst.policy.window, () {
      _onBurstExpiry(controller, burst, generation);
    });
  }

  void _onBurstExpiry(
    RuntimeController controller,
    _RepeatBurst burst,
    int generation,
  ) {
    try {
      if (_closed ||
          !identical(_burst, burst) ||
          burst.expiryGeneration != generation) {
        return;
      }
      _burst = null;
      burst.timer = null;
      _emitSummary(controller, burst);
    } catch (failure) {
      writeFallbackDiagnostic('logsmith: repeat summary failed: $failure');
    }
  }

  void _finishBurst(RuntimeController controller, _RepeatBurst burst) {
    burst.timer?.cancel();
    burst.timer = null;
    burst.expiryGeneration++;
    _emitSummary(controller, burst);
  }

  void _resolveRepeatState() {
    final burst = _burst;
    if (burst == null) return;
    _burst = null;
    _finishBurst(controller, burst);
  }

  void _discardRepeatState() {
    final burst = _burst;
    if (burst == null) return;
    _burst = null;
    burst.timer?.cancel();
    burst.timer = null;
    burst.expiryGeneration++;
  }

  void _emitSummary(RuntimeController controller, _RepeatBurst burst) {
    if (burst.suppressed == 0) return;
    final representative = burst.representative;
    final summaryAttrs = _summaryAttrs(representative.effectiveAttrs, burst);
    final summary = _ControlledEvent(
      target: representative.target,
      level: representative.level,
      message: representative.message,
      attrs: summaryAttrs,
      effectiveAttrs: summaryAttrs,
      error: representative.error,
      stackTrace: representative.stackTrace,
      isSummary: true,
    );
    if (controller.paused && !_resolvingLifecycle) {
      _bufferEvent(summary);
    } else {
      controller._admit(this, summary, replayed: false);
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
    _discardRepeatState();
    controller._detach(this);
    await _invokeInnerLifecycle(flush: false);
  }

  void _resolveBeforeLifecycle() {
    final wasResolving = _resolvingLifecycle;
    _resolvingLifecycle = true;
    try {
      _drainBuffer();
      _resolveRepeatState();
    } finally {
      _resolvingLifecycle = wasResolving;
    }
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

Map<String, Object?> _summaryAttrs(
  Map<String, Object?> base,
  _RepeatBurst burst,
) {
  final existing = base[logsmithAttrKey];
  final logsmith = <String, Object?>{
    if (existing is Map<String, Object?>) ...existing,
    logsmithRepeatAttrKey: <String, Object?>{
      'suppressed': burst.suppressed,
      'window': burst.policy.window,
      'pass_through': burst.policy.passThrough,
    },
  };
  return Map<String, Object?>.unmodifiable(
    normalizeAttrs({...base, logsmithAttrKey: logsmith}),
  );
}

String _repeatIdentity(RepeatCoalescingPolicy policy, _ControlledEvent event) {
  final snapshot = event._snapshot();
  final key = policy.key;
  if (key != null) {
    try {
      final custom = key(snapshot);
      if (custom != null) return 'k:$custom';
    } catch (failure) {
      writeFallbackDiagnostic('logsmith: repeat key failed: $failure');
    }
  }
  return defaultRepeatIdentity(snapshot);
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
  /// same controller, replay state, repeat-burst state, and lifecycle while
  /// adding persistent attrs; independent compositions can use independent
  /// controllers.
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
      const <String, Object?>{},
    );
  }

  ControlledLogger._(Logger inner, this._state, this._persistentAttrs)
    : _inner = inner,
      super(name: inner.name);

  final Logger _inner;
  final _ControlledLoggerState _state;

  /// Persistent attrs applied through [ControlledLogger.withAttrs].
  ///
  /// Persistent attrs applied directly to [inner] before wrapping remain
  /// hidden from the controlled pipeline.
  final Map<String, Object?> _persistentAttrs;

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
        effectiveAttrs: mergeAttrs(_persistentAttrs, snapshot),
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
  /// been replayed and pending repeat state has been resolved.
  Future<void> flush() => _state.flush();

  /// Replays buffered records according to then-current controls, resolves
  /// pending repeat state, then closes the inner logger when it exposes
  /// equivalent lifecycle behavior.
  ///
  /// This method is idempotent. Records logged after close are dropped and
  /// reported through the fallback diagnostic path rather than thrown back to
  /// the caller. Inner close failures propagate after buffered records have
  /// been replayed, pending repeat state has been resolved, and the controlled
  /// logger is marked closed.
  Future<void> close() => _state.close();

  /// Returns a derived controlled logger sharing this logger's controller,
  /// replay state, repeat-burst state, and lifecycle while adding persistent
  /// [attrs].
  @override
  ControlledLogger withAttrs(Map<String, Object?> attrs) {
    final snapshot = Map<String, Object?>.unmodifiable(normalizeAttrs(attrs));
    return ControlledLogger._(
      _inner.withAttrs(snapshot),
      _state,
      mergeAttrs(_persistentAttrs, snapshot),
    );
  }
}
