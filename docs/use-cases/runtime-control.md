# Runtime control: filtering, pause/replay, and repeat coalescing

Runtime control is explicit imperative control plus composition. There is no hidden global, zone-based, or process-wide control plane, and use-case loggers do not gain mutable runtime-control properties. A `RuntimeController` holds the mutable state for one controlled pipeline, and a `ControlledLogger` applies that state around an inner logger.

Both types are exported from `package:logsmith/logsmith_core.dart` and `package:logsmith/logsmith.dart`.

```dart
final controller = RuntimeController();
final log = ControlledLogger(destination, controller: controller);

controller.minimumLevel = Level.warning;
controller.pause();
controller.resume();
controller.enabled = false;
```

## Allow-all defaults

Composing a controlled logger does not suppress anything by default:

- `minimumLevel` is `Level.trace`;
- `enabled` is `true`;
- `paused` is `false`;
- `repeatPolicy` is `null`, so repeat coalescing is disabled.

When `ControlledLogger` is constructed without a `controller`, it creates and owns one with those defaults. Read it back through the `controller` getter:

```dart
final log = ControlledLogger(destination);
log.controller.minimumLevel = Level.warning;
```

## Minimum-level filtering and the disabled state

- Filtering is inclusive and numeric: an event is admitted when its level value is greater than or equal to `minimumLevel.value`.
- Because `Level.info` and `Level.success` both have value `0`, a numeric threshold cannot distinguish them. Raising `minimumLevel` to `Level.success` still admits `Level.info` records.
- `enabled = false` suppresses every event, including `Level.fatal`. Emergency delivery requires deliberate composition outside the controlled pipeline.
- Attrs are validated and snapshotted at the call boundary even when the event is filtered, disabled, or paused.

Filtered events increment the `filtered` counter and are reported to the optional `onFiltered` hook. They do not participate in repeat coalescing.

## Pause and bounded replay

```dart
controller.pause();
log.info('buffered, not delivered');
log.warning('also buffered');

controller.resume(); // Replays buffered records in order.
```

- While paused, validated and snapshotted events enter a bounded replay buffer first. The snapshot covers level, message, normalized attrs, error, and a stack trace captured at acceptance time.
- Filtering and repeat decisions happen at replay time, using controller state at that moment. Pause means "hold delivery", not "freeze filtering": changing `minimumLevel`, `enabled`, or `repeatPolicy` while paused affects buffered records when they replay.
- Replay capacity is configurable with `ControlledLogger(..., replayCapacity: n)` and defaults to 1024. Capacity must be positive.
- Overflow drops the oldest buffered event. Each drop increments `replayDropped` and is reported to `onReplayDropped`.
- `resume()` replays buffered records in order. Each replayed record is delivered through the inner logger, so it receives a replay-time timestamp rather than its acceptance-time timestamp. This matches the existing compositional delivery-time limitation; timers still measure operation duration independently of delivery.
- `resume()` when not paused is harmless, and `pause()` when already paused is harmless.

## Lifecycle

- `flush()` replays currently buffered records according to then-current controls, resolves pending repeat state, then delegates to the inner logger's `flush()` when it exposes equivalent lifecycle behavior. It does not implicitly resume future paused operation: while the controller remains paused, later events continue to enter the replay buffer.
- `close()` performs the same replay and repeat resolution before closing the inner logger when it exposes equivalent lifecycle behavior. It is idempotent and closes the shared inner lifecycle once, including when called through a derived logger.
- Inner loggers without `flush()` or `close()` are skipped.
- Inner lifecycle failures propagate to the caller after buffered records have been replayed. Per-record delivery failures during normal or replayed delivery are contained and reported through fallback diagnostics.
- Records logged after `close()` are dropped and reported through the fallback diagnostic path rather than thrown back into application code. They are not counted as filtered, replayed, or coalesced.
- Closing a controlled logger detaches it from its controller; a controller shared by other compositions keeps controlling and replaying those compositions.

## Counters and hooks

`controller.counters` returns an immutable `RuntimeControlCounters` snapshot with these exact counts:

| Counter | Meaning |
| --- | --- |
| `filtered` | Events suppressed by the disabled state or minimum-level filtering, whether at admission or at replay time. |
| `replayDropped` | Buffered events dropped from a full replay buffer, oldest first. |
| `replayed` | Buffered events delivered during replay. Records filtered at replay time are counted as `filtered`, not `replayed`. |
| `coalesced` | Repetitions suppressed by repeat coalescing. |

Optional per-record hooks are mutable controller properties with the signature `void Function(Record record)`:

```dart
controller.onFiltered = (record) { /* suppressed by filtering */ };
controller.onReplayDropped = (record) { /* dropped from a full buffer */ };
controller.onReplayed = (record) { /* delivered during replay */ };
controller.onCoalesced = (record) { /* suppressed repetition */ };
```

- Hook records use the inner logger name and the call-site attrs captured at acceptance. They do not include persistent attrs held by the inner logger.
- `onFiltered` and `onReplayed` receive decision-time records; `onReplayDropped` receives the buffered snapshot with its acceptance-time timestamp.
- Hook failures are contained and reported through fallback diagnostics. A failing hook never prevents filtering, replay, delivery, or accounting from completing.

## Derivation and composition

- `withAttrs` returns a derived `ControlledLogger` that shares the same controller, replay state, and lifecycle while adding persistent attrs. Buffered events replayed from a derived logger still reach that derived inner logger, so persistent attrs are preserved.
- Independent compositions can use independent controllers, either by constructing separate `ControlledLogger`s without a controller or by supplying separate controllers explicitly.
- One controller may be shared across separate compositions. `pause()` and `resume()` then hold and replay every attached composition, and counters and hooks aggregate across them. Per-composition replay capacity and ordering are preserved.

Adapter placement is compositional and documented rather than hard-coded:

- `ControlledLogger(AsyncLogger(destination), controller: controller)` — control outside async. Filtered and coalesced events never consume asynchronous queue capacity, and paused events are held before the queue. This is the low-cost canonical order.
- `AsyncLogger(ControlledLogger(destination, controller: controller))` — control inside async. Control decisions happen at delivery time, after the asynchronous queue cost.
- `ControlledLogger(CompositeLogger([a, b]), controller: controller)` — wrapping a composite controls the whole fan-out.
- `CompositeLogger([ControlledLogger(a, controller: c1), ControlledLogger(b, controller: c2)])` — wrapping individual composite children gives per-destination controls.

```dart
final log = CompositeLogger([
  ControlledLogger(TerminalLogger.singleLine(name: 'console')),
  ControlledLogger(FileLogger('logs/app.jsonl', name: 'file')),
]);
```

## Repeat coalescing

Repeat coalescing activates only when a `RepeatCoalescingPolicy` is assigned to `controller.repeatPolicy`:

```dart
controller.repeatPolicy = const RepeatCoalescingPolicy(
  window: Duration(seconds: 5),
  passThrough: 3,
);
```

- `window` is a sliding inactivity window. Each matching repeat extends the burst, and the burst ends after the quiet window expires, when a different effective event arrives, or at a `flush()`/`close()` lifecycle boundary.
- `passThrough` counts total consecutive occurrences including the first. An allowance of `3` emits three copies; the fourth consecutive matching occurrence is the first suppressed one.
- `key` may override the default repeat identity. The default identity is logger name, level, message, normalized attrs, and error type/message where available; timestamp, caller, and stack trace do not participate.
- Distinct events are never rate-limited.
- Suppressed repetitions increment `coalesced` and are reported to `onCoalesced`. A burst emits one structured summary at the repeated record's level when it ends, carrying `logsmith.repeat` attrs with `suppressed`, `window`, and `pass_through`. The summary does not itself participate in coalescing and is subject to then-current filtering.
- `RuntimeController(timeSource: ...)` injects the monotonic clock and scheduling capability used by repeat windows. Production code uses `SystemTimeSource`; tests inject `ManualTimeSource` so windows advance deterministically.

## Related guides

- [Composition and custom loggers](composition-custom.md) covers `CompositeLogger`, `AsyncLogger`, `CallbackLogger`, and `SilentLogger`.
- [Platform support and portable imports](platform.md) explains the `logsmith_core.dart` import.
- `example/runtime_controller.dart` is a runnable, compile-checked tour of filtering, pause/replay, counters, hooks, and compositional placement.
