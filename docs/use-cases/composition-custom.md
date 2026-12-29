# Composition, asynchronous delivery, callbacks, and custom loggers

The small composition adapters compose use-case loggers without reintroducing a public handler pipeline. Use the narrowest adapter that expresses the behavior you need.

The adapters in this guide are exported from both `package:logsmith/logsmith_core.dart` and `package:logsmith/logsmith.dart`. Choose the portable core import when application code does not need native destinations; see [Platform support and portable imports](platform.md).

## SilentLogger

`SilentLogger` is the null-object logger:

```dart
final log = SilentLogger(name: 'disabled');
log.info('validated and accepted, but not written');
```

It validates and snapshots attrs like other built-in loggers, honors immutable `withAttrs` derivation, and performs no output or I/O. It is useful for tests and optional logging configuration. It has no lifecycle, capture knobs, error hook, or enable switch.

## CompositeLogger

`CompositeLogger` forwards each event to multiple child loggers in order:

```dart
final log = CompositeLogger([
  TerminalLogger.singleLine(name: 'app'),
  FileLogger('logs/app.jsonl', name: 'app'),
]);

log.warning('visible and persisted');
await log.close();
```

- The child list must be non-empty; an empty list throws `ArgumentError`.
- Nested composites are allowed.
- Events fan out in child order.
- Every child is attempted even when another child fails. Child output failures are contained; they do not prevent later children from receiving the event.
- The composite does not override child names.
- `withAttrs` derives every child and preserves the composite structure.
- `flush()` and `close()` attempt every child exposing equivalent lifecycle behavior. Children such as terminal, silent, and callback loggers have no such lifecycle and are skipped. If lifecycle failures occur, every child is still attempted and the first failure is rethrown after those attempts.

Use composition rather than adding fan-out configuration to each individual logger.

## AsyncLogger

`AsyncLogger` moves delivery to another logger off the logging call path through a bounded queue:

```dart
final log = AsyncLogger(
  FileLogger('logs/app.jsonl'),
  capacity: 1024,
  onError: (error, stackTrace) {
    // Observe queue drops and delivery failures.
  },
);

log.info('accepted quickly');
await log.flush();
await log.close();
```

- `capacity` must be positive; the default is 1024.
- When the queue is full, it will drop the oldest event and reports that drop through `onError` or fallback diagnostics.
- Fatal records drain the queue synchronously before returning.
- `flush()` drains all currently queued events.
- `close()` drains the queue, stops accepting events, and closes the inner logger when it exposes equivalent lifecycle behavior.
- Logging after close drops the event and reports the drop rather than throwing.
- `withAttrs` preserves the inner logger name, capacity, error behavior, and shared delivery state while adding persistent attrs.

`void log` on an async logger means accepted into the queue or otherwise handled by the drop policy. It does not mean the inner destination has written or flushed the event. Use explicit lifecycle boundaries for correctness-sensitive shutdowns.

## CallbackLogger

`CallbackLogger` adapts custom record consumption to the shared `Logger` interface:

```dart
final log = CallbackLogger(
  (record) {
    sendSomewhere(record);
  },
  name: 'exporter',
  onError: (error, stackTrace) {
    // Observe callback failures.
  },
);
```

The callback receives immutable structured `Record` values after shared record construction. Callback exceptions are output failures: they are reported through `onError` or fallback diagnostics and never propagate through `log`. `withAttrs` preserves callback and error behavior while adding persistent attrs.

Use `CallbackLogger` when receiving a `Record` is enough. It is often simpler and safer than implementing a custom logger.

## ControlledLogger and RuntimeController

`ControlledLogger` applies a mutable `RuntimeController` around another logger for runtime minimum-level filtering, disabled delivery, pause/replay, and repeat coalescing:

```dart
final controller = RuntimeController();
final log = ControlledLogger(destination, controller: controller);

controller.minimumLevel = Level.warning;
controller.pause();
controller.resume();
```

With default controller state nothing is suppressed. `withAttrs` shares the same controller and replay state, while independent compositions can use independent controllers. Generic filtering belongs here rather than in a handwritten minimum-level logger; see [Runtime control](runtime-control.md) for pause/replay buffering, lifecycle, counters, hooks, repeat coalescing configuration, and placement around async and composite loggers.

## Controlled inheritance for custom loggers

`Logger` is an `abstract base class`, so external implementations must themselves be `base`, `final`, or `sealed`. Implement the primitive `log` method and immutable `withAttrs` derivation. Level conveniences such as `info` are extension methods that forward to `log`; do not override them as behavior seams.

Use controlled inheritance for a legitimate custom destination or consumer whose behavior is not just filtering. Generic minimum-level filtering, the disabled state, pause/replay, and repeat coalescing belong to `RuntimeController` plus `ControlledLogger`. `example/custom_logger.dart` shows both: runtime filtering around a built-in logger and a small custom destination that follows the contract below.

```dart
final class MemoryLogger extends Logger {
  MemoryLogger({super.name})
    : _persistentAttrs = const {},
      records = <Record>[];

  MemoryLogger._(this._persistentAttrs, this.records, {super.name});

  final Map<String, Object?> _persistentAttrs;
  final List<Record> records;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    records.add(
      Record(
        time: DateTime.now(),
        level: level,
        message: message,
        attrs: {..._persistentAttrs, ...attrs},
        name: name,
        error: error,
        stackTrace: error != null && stackTrace == null
            ? StackTrace.current
            : stackTrace,
      ),
    );
  }

  @override
  MemoryLogger withAttrs(Map<String, Object?> attrs) => MemoryLogger._(
    Map.unmodifiable({..._persistentAttrs, ...attrs}),
    records,
    name: name,
  );
}
```

The snippet merges persistent and call-site attrs shallowly for brevity. A production implementation should apply the universal deep recursive merge rules described below, as `example/custom_logger.dart` does.

Controlled inheritance is the deepest custom extension seam, and with that depth comes responsibility. The base type cannot force an implementation to validate attrs, snapshot inputs, capture errors or metadata, contain output failures, or preserve configuration. A production implementation should follow the built-in logger contract:

- validate, normalize, and snapshot attrs at both `log` and `withAttrs` boundaries;
- preserve explicit null attr values;
- apply zone attrs, earlier persistent attrs, later `withAttrs` attrs, and call-site attrs in that precedence order when those features are supported, merging colliding maps recursively and replacing earlier values for scalars, explicit nulls, and mixed map/non-map collisions;
- capture `StackTrace.current` when an error is supplied without a stack trace;
- contain destination failures instead of letting them escape `log`;
- preserve implementation-specific configuration and shared resources in `withAttrs`;
- narrow the `withAttrs` return type when useful, as the example does.

If those semantics are what you need but only the destination is custom, prefer `CallbackLogger` or `SinkLogger`: they already apply the built-in record construction, error-containment, and framing behavior.

## Choosing an adapter

- Choose `SilentLogger` to disable logging explicitly.
- Choose `CompositeLogger` when one event belongs in multiple destinations.
- Choose `AsyncLogger` when logging-call latency matters more than immediate delivery.
- Choose `CallbackLogger` when custom code only needs immutable records.
- Choose `SinkLogger` when custom code supplies its own text sinks; see [Portable sink output](sink.md).
- Choose `ControlledLogger` with a `RuntimeController` when minimum level, enabled state, paused delivery, or repeat coalescing must change at runtime; see [Runtime control](runtime-control.md).
- Choose controlled inheritance when behavior itself must differ, such as a custom destination or consumer, batching, enriching, or owning a custom lifecycle. Do not write a custom logger just for generic filtering.
