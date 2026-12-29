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
- Pending repeat bursts resolve at lifecycle boundaries even while the controller stays paused: their summaries are delivered directly (subject to then-current filtering) before the inner `flush()` or `close()` runs, matching how buffered records are replayed at lifecycle boundaries. Pending repeat expiration callbacks are cancelled, and no summaries are emitted after `close()`.
- Inner loggers without `flush()` or `close()` are skipped.
- Inner lifecycle failures propagate to the caller after buffered records have been replayed and pending repeat state has been resolved. Per-record delivery failures during normal or replayed delivery are contained and reported through fallback diagnostics.
- Records logged after `close()` are dropped and reported through the fallback diagnostic path rather than thrown back into application code. They are not counted as filtered, replayed, or coalesced, and they do not update repeat state.
- Closing a controlled logger detaches it from its controller; a controller shared by other compositions keeps controlling and replaying those compositions. Closing or flushing one composition resolves only that pipeline family's pending repeat state.

## Counters and hooks

`controller.counters` returns an immutable `RuntimeControlCounters` snapshot with these exact counts:

| Counter | Meaning |
| --- | --- |
| `filtered` | Events suppressed by the disabled state or minimum-level filtering, whether at admission or at replay time. A repeat summary suppressed by filtering also counts here. |
| `replayDropped` | Buffered events dropped from a full replay buffer, oldest first. |
| `replayed` | Buffered events delivered during replay. Records filtered at replay time are counted as `filtered`, not `replayed`. A repeat summary buffered while paused is a buffered event for this accounting. |
| `coalesced` | Repetitions suppressed by repeat coalescing, including repetitions suppressed when buffered records replay. |

Optional per-record hooks are mutable controller properties with the signature `void Function(Record record)`:

```dart
controller.onFiltered = (record) { /* suppressed by filtering */ };
controller.onReplayDropped = (record) { /* dropped from a full buffer */ };
controller.onReplayed = (record) { /* delivered during replay */ };
controller.onCoalesced = (record) { /* suppressed repetition */ };
```

- Hook records use the inner logger name and the effective attrs known to the controlled pipeline: call-site attrs merged over persistent attrs applied through `ControlledLogger.withAttrs`. Persistent attrs applied directly to the inner logger before wrapping remain hidden from the controlled pipeline.
- `onFiltered` and `onReplayed` receive decision-time records; `onReplayDropped` receives the buffered snapshot with its acceptance-time timestamp.
- Hook failures are contained and reported through fallback diagnostics. A failing hook never prevents filtering, replay, delivery, or accounting from completing.

## Derivation and composition

- `withAttrs` returns a derived `ControlledLogger` that shares the same controller, replay state, repeat-burst state, and lifecycle while adding persistent attrs. Buffered events replayed from a derived logger still reach that derived inner logger, so persistent attrs are preserved. Persistent attrs applied through `withAttrs` are tracked by the controlled pipeline so they participate in repeat identity, hook snapshots, and summaries.
- Independent compositions can use independent controllers, either by constructing separate `ControlledLogger`s without a controller or by supplying separate controllers explicitly.
- One controller may be shared across separate compositions. `pause()` and `resume()` then hold and replay every attached composition, and counters and hooks aggregate across them. Per-composition replay capacity, ordering, and repeat-burst state are preserved: each composition and its `withAttrs` derivatives form one controlled pipeline family with its own pending repeat burst, while flush/close on one family does not resolve another family's burst.
- Persistent attrs applied directly to the inner logger before it is wrapped in `ControlledLogger` are invisible to the controlled pipeline. Repeat identity, hook snapshots, and summaries therefore use only attrs the pipeline can see; delivered and summary records still include hidden inner persistent attrs through normal inner-logger merging.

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

Repeat coalescing activates only when a `RepeatCoalescingPolicy` is assigned to `controller.repeatPolicy`; the default is `null`, so composing a controlled logger suppresses nothing:

```dart
controller.repeatPolicy = const RepeatCoalescingPolicy(
  window: Duration(seconds: 5),
  passThrough: 3,
);
```

### Policy validation and edge cases

- Assigning a policy validates it and throws `ArgumentError` for `passThrough < 1` or a negative `window`; a rejected assignment leaves the previous policy unchanged.
- `passThrough` counts total consecutive occurrences including the first. An allowance of `1` emits only the first copy, and the second consecutive matching occurrence is the first suppressed one. An allowance of `3` emits three copies; the fourth consecutive matching occurrence is the first suppressed one. `passThrough` `0` and negative values are rejected because they would suppress distinct first occurrences.
- `window` is a sliding inactivity window. Each matching repeat — whether delivered within the allowance or suppressed — cancels and reschedules at most one pending expiration callback for the burst through the controller's `TimeSource`.
- A zero `window` is deterministic and inert: every occurrence is its own burst, no repetition is suppressed, and no summary is emitted.
- Replacing or clearing `repeatPolicy` ends an active burst at its next admission, scheduled expiry, or lifecycle boundary; each burst keeps the policy that started it, so its summary reports that policy's `window` and `pass_through`.
- `RuntimeController(timeSource: ...)` injects the monotonic clock and scheduling capability used for repeat windows. Production code uses `SystemTimeSource`; tests inject `ManualTimeSource` so windows advance deterministically. Expiration callbacks contain their own failures so advancing deterministic time does not throw.

### Repeat identity

- The default repeat identity covers logger name, level, message, normalized attrs, and error runtime type/message where available. Timestamp, caller, stack trace, and isolate metadata do not participate.
- Attr identity is normalized: map key order is ignored recursively at every nesting level, while list order, explicit nulls, and normalized value types remain significant. `info` and `success` are distinct levels even though they share the same numeric severity.
- A caller-supplied `key` overrides the default identity when it returns a non-null string; that string alone is the repeat identity for the record. Returning `null` falls back to the default identity for that record. Exceptions thrown by `key` are contained, reported through fallback diagnostics, and fall back to the default identity.
- The `key` callback receives a snapshot record carrying the effective attrs known to the controlled pipeline. Persistent attrs applied through `ControlledLogger.withAttrs` participate in identity; persistent attrs applied directly to the inner logger before wrapping remain hidden and are a documented residual limitation.

### Burst lifetime and suppression

- A burst ends on quiet-window expiry, when a different effective event arrives (the prior summary is resolved before the new event is processed), or at a `flush()`/`close()` lifecycle boundary. Pending expiration callbacks are cancelled when a burst ends early or when the controlled logger closes.
- Filtered events (disabled state or minimum-level filtering) do not update repeat state: they neither extend nor end a burst and never start one. Distinct events are never rate-limited, so every new effective identity is delivered on its first occurrence.
- Repetitions beyond the pass-through allowance are suppressed, increment `coalesced`, and are reported to `onCoalesced`; hook failures are contained and reported through fallback diagnostics.
- A burst that suppressed nothing emits no summary. A burst that suppressed at least one repetition emits one summary when it ends.

### Burst summary

- The summary uses the burst's first admitted occurrence as its representative: it keeps that record's level, original message unchanged (no text suffix is appended), error, and stack trace, and delivers through that occurrence's inner logger — respecting the derived inner logger for `withAttrs` derivations.
- Summary attrs are the representative's effective attrs merged with structured `logsmith.repeat` facts using snake_case keys: `suppressed` (number of suppressed repetitions), `window` (typed `Duration` inactivity window), and `pass_through` (configured allowance). Caller attrs cannot overwrite the reserved `logsmith.repeat` structure: it is replaced with the authoritative facts map, while unrelated caller keys and other `logsmith` siblings are preserved.
- The summary is subject to then-current `enabled` and `minimumLevel` filtering at emission time. A filtered summary increments `filtered` and is reported to `onFiltered` without delivery.
- The summary does not itself participate in repeat coalescing: it never starts or extends a burst, is never suppressed as a repetition, and never increments `coalesced`.
- Summary delivery failures are contained and reported through fallback diagnostics; they never escape into application code or deterministic time advancement.
- When the pipeline is paused at quiet-window expiry, the summary enters the bounded pause buffer as a validated event. It is then replayed in order on `resume()` and filtered or delivered at replay time, consistent with pause meaning "hold delivery" rather than "freeze filtering". As a buffered event it participates in replay capacity/overflow, `replayed`, and `onReplayed` accounting. When `flush()` or `close()` resolves pending repeat state, pending summaries are delivered directly before delegating inner lifecycle, even while the controller remains paused.

## Related guides

- [Composition and custom loggers](composition-custom.md) covers `CompositeLogger`, `AsyncLogger`, `CallbackLogger`, and `SilentLogger`, and explains why generic filtering belongs to runtime control rather than a handwritten logger.
- [Testing with record capture and deterministic time](testing.md) covers `ManualTimeSource` and record capture for deterministic runtime-control tests.
- [Platform support and portable imports](platform.md) explains the `logsmith_core.dart` import.
- [Migrating from v2 to v3](../migration-v2-to-v3.md) covers replacing handwritten filtering and ad-hoc repeat handling with runtime control.
- `example/runtime_controller.dart` is a runnable, compile-checked tour of filtering, pause/replay, repeat coalescing, counters, hooks, and compositional placement.
- `example/manual_time_source.dart` shows deterministic monotonic time and cancellable scheduling for timer and repeat-coalescing tests.
- `example/migration/runtime_control_filtering.dart` and `example/migration/repeat_coalescing.dart` are compile-checked migration examples.
