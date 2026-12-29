import 'dart:async';

/// Monotonic elapsed time and single-shot cancellable scheduling.
///
/// A time source is the explicit clock capability shared by timers and
/// runtime repeat coalescing. Production code uses [SystemTimeSource]; tests
/// inject [ManualTimeSource] so due callbacks run only when the test advances
/// deterministic time.
///
/// A time source deliberately does not own wall-clock `DateTime` generation or
/// `Record.time`. Record timestamps remain governed by the logging pipeline,
/// while this capability measures elapsed durations and schedules single-shot
/// callbacks.
abstract interface class TimeSource {
  /// Returns monotonic elapsed time.
  ///
  /// The value never decreases for a given time source. [ManualTimeSource]
  /// starts at [Duration.zero]; [SystemTimeSource] reads a process-local
  /// monotonic clock with an arbitrary origin.
  Duration monotonicNow();

  /// Schedules [callback] to run once after [delay] elapses.
  ///
  /// A negative [delay] is treated as [Duration.zero], matching platform
  /// timer behavior, so the callback becomes due immediately.
  ///
  /// The returned [ScheduledCallback] is the only cancellation handle. A
  /// callback that is already due but has not yet run can still be cancelled.
  /// Cancel-and-reschedule is the intended pattern for sliding windows: callers
  /// keep at most one pending callback and replace it as new activity arrives.
  ScheduledCallback schedule(Duration delay, void Function() callback);
}

/// Handle for one scheduled single-shot callback.
///
/// Cancellation is idempotent: cancelling more than once, or cancelling after
/// the callback has already run, is a harmless no-op.
abstract interface class ScheduledCallback {
  /// Prevents the callback from running if it has not already run.
  void cancel();
}

/// [TimeSource] backed by real monotonic time and platform timers.
///
/// [monotonicNow] reads an elapsed-time stopwatch started when this source was
/// constructed. [schedule] uses `dart:async` `Timer`, so it works on native and
/// web runtimes. Negative delays are clamped to [Duration.zero].
///
/// ```dart
/// final time = SystemTimeSource();
/// final started = time.monotonicNow();
/// final handle = time.schedule(
///   const Duration(seconds: 5),
///   () => print('five seconds elapsed'),
/// );
/// // Later, when the deadline no longer matters:
/// handle.cancel();
/// ```
final class SystemTimeSource implements TimeSource {
  /// Creates a system time source whose monotonic clock starts at zero.
  SystemTimeSource() : _stopwatch = Stopwatch()..start();

  final Stopwatch _stopwatch;

  @override
  Duration monotonicNow() => _stopwatch.elapsed;

  @override
  ScheduledCallback schedule(Duration delay, void Function() callback) {
    final effectiveDelay = delay.isNegative ? Duration.zero : delay;
    return _TimerScheduledCallback(Timer(effectiveDelay, callback));
  }
}

final class _TimerScheduledCallback implements ScheduledCallback {
  _TimerScheduledCallback(this._timer);

  Timer? _timer;

  @override
  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}

/// Deterministic [TimeSource] whose time only moves when [advance] is called.
///
/// This source is intended for tests and examples that need deterministic timer
/// measurement or repeat-coalescing windows. [monotonicNow] starts at
/// [Duration.zero]. Scheduling does not run callbacks on its own: callbacks
/// become due at their scheduled time and run during [advance], in due-time
/// order with ties broken by scheduling order.
///
/// ```dart
/// final time = ManualTimeSource();
/// final fired = <String>[];
/// time.schedule(const Duration(milliseconds: 10), () => fired.add('first'));
/// time.schedule(const Duration(milliseconds: 5), () => fired.add('second'));
///
/// time.advance(const Duration(milliseconds: 10));
/// // fired == ['second', 'first']
/// ```
final class ManualTimeSource implements TimeSource {
  /// Creates a manual time source at [Duration.zero] with no pending callbacks.
  ManualTimeSource();

  Duration _now = Duration.zero;
  final List<_ManualScheduledCallback> _pending = <_ManualScheduledCallback>[];
  bool _advancing = false;

  @override
  Duration monotonicNow() => _now;

  @override
  ScheduledCallback schedule(Duration delay, void Function() callback) {
    final effectiveDelay = delay.isNegative ? Duration.zero : delay;
    final entry = _ManualScheduledCallback(
      this,
      dueAt: _now + effectiveDelay,
      callback: callback,
    );
    _insert(entry);
    return entry;
  }

  /// Advances deterministic time by [duration] and runs every callback that
  /// becomes due, including callbacks scheduled by other due callbacks.
  ///
  /// Callbacks run in due-time order; callbacks due at the same instant run in
  /// the order they were scheduled. While a callback runs, [monotonicNow]
  /// reports that callback's due time, so work scheduled from inside a callback
  /// is measured from the moment the callback became due. When [advance]
  /// returns normally, [monotonicNow] equals the previous time plus [duration].
  ///
  /// [duration] must not be negative; a negative value throws [ArgumentError]
  /// and leaves time and pending callbacks untouched. [Duration.zero] runs
  /// callbacks already due at the current time without moving time.
  ///
  /// A callback scheduled with a zero or negative delay during [advance] is due
  /// at the current callback's due time and therefore also runs during the same
  /// [advance] call if it is at or before the target time.
  ///
  /// If a callback throws, the remaining due callbacks still run and time still
  /// reaches the target; the first error is rethrown with its original stack
  /// trace after all due callbacks have had their turn. The failing callback is
  /// not retried.
  ///
  /// Calling [advance] re-entrantly from inside a scheduled callback throws
  /// [StateError].
  void advance(Duration duration) {
    if (duration.isNegative) {
      throw ArgumentError.value(duration, 'duration', 'must not be negative');
    }
    if (_advancing) {
      throw StateError(
        'logsmith: ManualTimeSource.advance cannot be called while a '
        'scheduled callback is running',
      );
    }

    _advancing = true;
    final target = _now + duration;
    Object? firstError;
    StackTrace? firstStackTrace;
    var hasError = false;
    try {
      while (_pending.isNotEmpty && _pending.first.dueAt <= target) {
        final entry = _pending.removeAt(0);
        _now = entry.dueAt;
        try {
          entry.callback();
        } catch (error, stackTrace) {
          if (!hasError) {
            firstError = error;
            firstStackTrace = stackTrace;
            hasError = true;
          }
        }
      }
      _now = target;
    } finally {
      _advancing = false;
    }

    if (hasError) {
      Error.throwWithStackTrace(firstError as Object, firstStackTrace!);
    }
  }

  void _insert(_ManualScheduledCallback entry) {
    var index = _pending.length;
    while (index > 0 && _pending[index - 1].dueAt > entry.dueAt) {
      index--;
    }
    _pending.insert(index, entry);
  }

  void _cancel(_ManualScheduledCallback entry) {
    _pending.remove(entry);
  }
}

final class _ManualScheduledCallback implements ScheduledCallback {
  _ManualScheduledCallback(
    this._source, {
    required this.dueAt,
    required this.callback,
  });

  final ManualTimeSource _source;
  final Duration dueAt;
  final void Function() callback;
  bool _cancelled = false;

  @override
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _source._cancel(this);
  }
}
