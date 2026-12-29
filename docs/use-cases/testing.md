# Testing with record capture and deterministic time

logsmith has no public mock type and no `testing.dart` utility. Tests use the same public API that applications use: `CallbackLogger` for immutable `Record` capture, `SilentLogger` when only validation matters, handwritten controlled-inheritance fakes when a test needs a custom destination, and `ManualTimeSource` for deterministic timer and repeat-coalescing behavior. All of these are exported from `package:logsmith/logsmith_core.dart` (and re-exported by `package:logsmith/logsmith.dart`).

```dart
import 'package:logsmith/logsmith_core.dart';

void main() {
  final records = <Record>[];
  final log = CallbackLogger(records.add, name: 'service');

  log.info('invoice created', attrs: {'invoice_id': 42});

  if (records.single.level != Level.info ||
      records.single.message != 'invoice created' ||
      records.single.attrs['invoice_id'] != 42) {
    throw StateError('unexpected record: ${records.single}');
  }
}
```

`example/testing_records.dart` is a runnable, compile-checked version of the capture and deterministic-time patterns below.

## Capture immutable records with CallbackLogger

`CallbackLogger` receives each `Record` after shared record construction. It is the simplest test seam for asserting level, message, logger name, attrs, error, stack trace, caller, and isolate metadata:

```dart
final records = <Record>[];
final log = CallbackLogger(records.add, name: 'service').withAttrs({
  'service': 'billing',
});

log.info('invoice created', attrs: {'invoice_id': 42});
```

- `Record` is fixed and immutable. `record.attrs` is an unmodifiable normalized snapshot, nested maps and lists are snapshots too, and mutating the original input map after the call does not change captured records.
- `record.copyWith(...)` returns a new `Record` without mutating the original; it is useful when a test wants to derive an expected value.
- Explicit null attrs remain present and are distinct from absent keys. Assert `containsKey` when that distinction matters.
- When an error is supplied without a stack trace, built-in loggers capture `StackTrace.current`. Assert `record.error` and `record.stackTrace` separately from the message.
- Callback failures are contained and reported through `onError` or the fallback diagnostic path; they never escape `log`. A test that wants to observe those failures can supply `onError`.

For serialized-output assertions, wrap a `StringBuffer` in `SinkLogger` and parse complete frames with the concrete serializer from `package:logsmith/serialization.dart`, or assert on `CallbackLogger` records and serialize only the records you need. `SinkLogger` writes exactly one complete frame per accepted record with a single sink write.

## Validate without output with SilentLogger

`SilentLogger` is a null-object logger: it accepts and validates events, snapshots attrs, and honors `withAttrs`, but writes nothing. Use it when a test only needs to prove that a code path accepts valid attrs or rejects invalid ones:

```dart
final quiet = SilentLogger(name: 'disabled');
quiet.info('accepted and validated');
// Invalid attr values still throw ArgumentError.
```

It has no lifecycle, error hook, or enable switch. Use `RuntimeController` with `enabled = false` when a test needs the disabled state, filtering, or pause/replay behavior.

## Deterministic time with ManualTimeSource

Timers, visual scopes on timer-capable pipelines, and repeat coalescing measure elapsed time and schedule single-shot callbacks through an explicit `TimeSource`. `SystemTimeSource` is the production default: it reads real monotonic elapsed time and schedules through platform timers. `ManualTimeSource` is the test default: its clock starts at `Duration.zero`, scheduling never fires on its own, and time moves only when a test calls `advance`:

```dart
final time = ManualTimeSource();
final fired = <String>[];
time.schedule(const Duration(milliseconds: 10), () => fired.add('first'));
time.schedule(const Duration(milliseconds: 5), () => fired.add('second'));

time.advance(const Duration(milliseconds: 10));
// fired == ['second', 'first']
```

- `advance` runs due callbacks in due-time order, breaking ties by scheduling order, including callbacks scheduled by other due callbacks.
- `Duration.zero` runs callbacks already due at the current time without moving time. A negative duration throws `ArgumentError` and leaves time and pending callbacks untouched.
- Cancellation is idempotent and harmless after the callback ran. A callback that is already due but has not yet run can still be cancelled.
- If a callback throws, remaining due callbacks still run and time still reaches the target; the first error is rethrown with its original stack trace after all due callbacks have had their turn. The failing callback is not retried.
- Calling `advance` re-entrantly from inside a scheduled callback throws `StateError`.
- Time sources do not own wall-clock `Record.time`. Record timestamps remain governed by the logging pipeline; for example, records replayed from a paused `ControlledLogger` receive replay-time timestamps.

Use one `ManualTimeSource` for the logger family you are testing so measured durations and windows share the same deterministic clock:

```dart
final time = ManualTimeSource();
final records = <Record>[];
final controller = RuntimeController(timeSource: time)
  ..repeatPolicy = const RepeatCoalescingPolicy(
    window: Duration(seconds: 5),
    passThrough: 1,
  );
final log = TimerLogger(
  ControlledLogger(
    CallbackLogger(records.add, name: 'worker'),
    controller: controller,
  ),
  timeSource: time,
);

final handle = log.startTimer('load');
time.advance(const Duration(milliseconds: 12));
handle.end();

log.warning('disk almost full');
log.warning('disk almost full');
time.advance(const Duration(seconds: 5)); // Emits the repeat summary.
```

- `TimerLogger(..., timeSource: time)` makes named timer and scoped operation durations deterministic.
- A `ScopeLogger` on a timer-capable pipeline uses that timer family's `TimeSource`; pipelines without timer capability use a system monotonic source.
- `RuntimeController(timeSource: time)` makes repeat-coalescing inactivity windows deterministic. `ManualTimeSource.advance` runs the scheduled burst-expiry callback and emits the `logsmith.repeat` summary.
- Assert typed `Duration` values in records (for example `logsmith.timer.duration` or `logsmith.scope.duration`) instead of rendered text. Structured output keeps integer microseconds; terminal text renders adaptive compact durations.

See [Timers](timers.md), [Visual scopes](scopes.md), and [Runtime control](runtime-control.md) for the full lifecycle and record schema.

## Handwritten controlled-inheritance fakes

When a test needs a destination or consumer behavior that `CallbackLogger` or `SinkLogger` cannot express, extend the `Logger` base class directly. Controlled inheritance remains the deepest custom extension seam and carries the same responsibilities in tests as in production: validate and snapshot attrs, derive immutably with `withAttrs`, capture stack traces for errors, contain output failures, and share state across derivations. `example/custom_logger.dart` shows a small custom destination; `docs/use-cases/composition-custom.md` documents the contract.

## Related guides and examples

- `example/testing_records.dart` — runnable record capture, `SilentLogger`, and deterministic timer/repeat assertions.
- `example/manual_time_source.dart` — runnable monotonic time and cancellable scheduling.
- `example/runtime_controller.dart` — filtering, pause/replay, repeat coalescing, counters, and hooks.
- `example/timers.dart` — named timers and scoped operations with deterministic durations.
- [Composition and custom loggers](composition-custom.md) — `CallbackLogger`, `SilentLogger`, and controlled inheritance.
- [Platform support and portable imports](platform.md) — `logsmith_core.dart` for portable tests and applications.
