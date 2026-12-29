# Timers

`TimerLogger` measures named work and emits structured lifecycle records. It is a portable adapter exported from `package:logsmith/logsmith_core.dart` (and re-exported by `package:logsmith/logsmith.dart`). Timer capability is deliberately not part of the base `Logger` interface: the adapter wraps any logger and owns the timer family's label registry, deterministic instance IDs, monotonic start times, and injected `TimeSource`.

```dart
import 'package:logsmith/logsmith_core.dart';

void main() {
  final time = ManualTimeSource();
  final log = TimerLogger(
    CallbackLogger((record) {
      // Handle ordinary and timer lifecycle records.
    }, name: 'checkout'),
    timeSource: time,
  );

  final handle = log.startTimer('load', attrs: {'route': '/orders'});
  time.advance(const Duration(microseconds: 12500));
  handle.end(attrs: {'rows': 3});

  log.startTimer('parse');
  time.advance(const Duration(milliseconds: 1400));
  log.endTimer('parse', error: FormatException('malformed payload'));
}
```

`example/timers.dart` is a runnable, compile-checked version of this example.

## Construction and composition

```dart
final timed = TimerLogger(
  destination,
  timeSource: SystemTimeSource(),
  name: 'checkout',
);
```

- `TimerLogger(inner, {timeSource, name})` wraps any `Logger`. `timeSource` defaults to `SystemTimeSource`; tests inject `ManualTimeSource` for deterministic measurement. `name` is the adapter's logger name and defaults to the inner logger's name.
- Canonical composition places the timer adapter outside delivery control and asynchronous delivery, conceptually `timed(control(async(destination)))`: measurement happens before control or async delivery, while emitted lifecycle records remain ordinary records for the inner pipeline.
- `TimerLogger` forwards ordinary records to the inner logger unchanged. `flush()` and `close()` forward to equivalent inner lifecycle methods when they exist.

## Named timers

Timer operations are exposed by the `TimerOperations` extension methods on `Logger`:

```dart
final handle = log.startTimer('load', attrs: {'route': '/orders'});
handle.end(attrs: {'rows': 3});

log.startTimer('sync');
log.cancelTimer('sync', attrs: {'reason': 'superseded'});

log.startTimer('fetch');
log.endTimer('fetch', error: error, stackTrace: stackTrace);
```

- `startTimer(label, {attrs})` starts a named timer, emits its `start` record, and returns a `TimerHandle`.
- `TimerHandle.end({attrs, error, stackTrace})` and `TimerHandle.cancel({attrs})` finalize only that timer instance.
- `endTimer(label, {attrs, error, stackTrace})` and `cancelTimer(label, {attrs})` are label convenience methods. They target the most recent active timer with the matching label.
- Duplicate labels are allowed and disambiguated by timer instance. After the newest matching timer completes, label lookup falls back to an older active duplicate.
- Ending or cancelling an unknown or inactive label throws `StateError` as programmer misuse. Calling `startTimer`, `endTimer`, or `cancelTimer` on a pipeline with no timer capability also throws a documented `StateError`.

## Outcomes and severity

Manual end defaults to the `success` outcome. Supplying an error object makes the terminal outcome `failure` and attaches the error and optional stack trace as ordinary `Record` error/stack metadata. Cancellation is a separate explicit `cancelled` outcome.

The first terminal outcome wins. Later `end` or `cancel` calls on the same handle are harmless no-ops and emit no additional records. Timer lifecycle severity is semantic:

| Lifecycle | Level | Default message |
| --- | --- | --- |
| start | `Level.info` | `timer started: <label>` |
| successful end | `Level.success` | `timer completed: <label>` |
| failure end | `Level.error` | `timer failed: <label>` |
| cancelled end | `Level.warning` | `timer cancelled: <label>` |

There is no timeout, hidden finalization, close-time cancellation, or cancellation of application work. Active timers remain active until an explicit end or cancel; `flush` and `close` never end or cancel them. Cancellation finalizes only the measurement record. Late lifecycle logging after close follows the inner logger's close semantics.

## Record schema

Timer facts live under the reserved nested attr object `logsmith.timer`:

- both lifecycle records carry `id`, `label`, and `phase` (`start` or `end`);
- end records additionally carry `outcome` (`success`, `failure`, or `cancelled`) and typed `duration`;
- end records repeat all identity fields so each terminal record is self-contained even when asynchronous delivery drops, filters, or reorders the start record.

Timer IDs are opaque deterministic sequence values unique within one timer family: `timer-1`, `timer-2`, and so on. The `timer-` prefix keeps timer IDs distinct from visual-scope IDs. IDs are correlation identities for one composed output pipeline, not globally unique across independent pipelines or process runs.

Start attrs carry forward to the terminal record. Terminal end/cancel attrs deep-merge over start attrs using the same recursive map rules as other attr layers. The reserved `logsmith` payload cannot be overwritten by caller attrs.

## Time sources, delivery, and durations

`TimeSource` exposes monotonic elapsed time plus single-shot cancellable scheduling. Production uses `SystemTimeSource`; `ManualTimeSource` advances time only when a test or example calls `advance`, so measured durations are deterministic. Time sources do not own wall-clock `Record.time`; record timestamps remain governed by the existing logging pipeline.

Ending or cancelling a timer computes the duration and terminal outcome synchronously before the immutable completion record enters delivery. `AsyncLogger` may delay or reorder delivery, but it never changes a measured duration. Timer lifecycle records are ordinary records for level filtering, pause/replay, and repeat coalescing: suppressed or dropped lifecycle records do not change timer state, and paused delivery never pauses measured operation time. Because instance IDs participate in normalized attrs, otherwise identical timer records do not repeat-coalesce by default.

Records keep typed `Duration` values. Structured and machine formats retain integer microseconds. Terminal text renders durations as adaptive compact text:

- integer microseconds below 1 ms: `842µs`;
- milliseconds below 1 s: `12ms`, `12.5ms`;
- seconds below 1 min: `1.4s`;
- the largest two units for longer durations: `2m 3s`, `1h 4m`.

Fractions use at most three decimal places with trailing zeros removed. Extra precision is truncated rather than rounded, and negative durations are prefixed with `-`.

## Families, derivation, and capability delegation

- `withAttrs` returns a derived `TimerLogger` that shares the same timer family while deriving the inner logger. Persistent attrs on the derived logger apply to lifecycle records started through it; IDs, the active label registry, and the time source remain shared.
- Independent `TimerLogger` pipelines have independent ID sequences, label registries, and time sources.
- Wrappers that must preserve timer behavior, such as grouping and scope loggers, delegate timer capability when their inner logger has it. Lifecycle records then flow through the wrapper's ordinary record path. A wrapper whose inner pipeline has no timer capability still throws `StateError` for timer operations.

There is no hidden global timer registry or zone-based timer propagation. Timer ownership is explicit through the composed adapter.
