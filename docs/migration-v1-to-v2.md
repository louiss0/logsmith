# Migrating from logsmith v1 to v2

logsmith v2 is an intentionally breaking major-version migration. It replaces the v1 user-assembled `Logger`/`Handler`/sink pipeline with use-case loggers. You choose the destination and format at construction time, then call methods on a shared `Logger` interface.

The primary import is:

```dart
import 'package:logsmith/logsmith.dart';
```

Advanced event-frame serializers are separate:

```dart
import 'package:logsmith/serialization.dart';
```

The v2 examples in this guide are mirrored by compile-checked source files under [`example/migration/`](../example/migration/). The v1 fragments are migration references only; they do not compile against the v2 package.

## Migration tasks

### 1. Replace package-owned and top-level logging

v1 exposed a mutable package default and top-level logging functions:

```dart
// v1
info('started', attrs: {'port': 8080});
defaultLogger.warning('using the package default');
```

v2 has neither. Construct a logger near the composition root and pass it to code that needs logging:

```dart
// v2
final log = TerminalLogger.singleLine(name: 'app');
log.info('started', attrs: {'port': 8080});
```

Application code that should not care about the destination accepts the shared interface:

```dart
void runJob(Logger log) {
  log.info('job started');
}
```

There is no global mutable logger to reset in tests. Pass `SilentLogger`, `CallbackLogger`, or a custom `Logger` implementation instead.

### 2. Replace visual terminal pipeline assembly

v1 selected terminal rendering with `Logger` kind constructors and a text-format `Handler`:

```dart
// v1
const emitter = Emitter();
final terminal = Handler(format: emitter.text);
final log = Logger.singleLine(name: 'api', handlers: [terminal]);
```

v2 folds that pipeline into `TerminalLogger`:

```dart
// v2
final compact = TerminalLogger.singleLine(name: 'api');
final expanded = TerminalLogger.multiline(name: 'worker');
final framed = TerminalLogger.boxed(
  name: 'release',
  borderTheme: BorderTheme.rounded,
);
```

Rendering kind is no longer record data. It is terminal-logger configuration: `.singleLine`, `.multiline`, or `.boxed`.

Adaptive terminal text also moves into the same use case. A v1 adaptive handler such as:

```dart
// v1
final terminal = Handler.adaptiveText(pair: Themes.defaultPair);
final log = Logger.singleLine(handlers: [terminal]);
```

becomes:

```dart
// v2
final log = TerminalLogger.singleLine(
  theme: Themes.catppuccinMocha,
  themeMode: TerminalThemeMode.adaptive,
);
```

`TerminalThemeMode.passive` is the default and avoids active OSC-11 probing. Choose `TerminalThemeMode.adaptive` when v1-style active probing is desired, or `TerminalThemeMode.static` with a specific `Theme` for exact snapshots. Use `TerminalColorMode.always` or `.never` when automatic color detection is not desired.

Explicit variant selection also moves into the constructor. In v1 it was assembled through a formatter closure:

```dart
// v1
final theme = Themes.defaultPair.forVariant(ThemeVariant.dark);
final terminal = Handler(
  format: (record) => const Emitter().text(record, theme: theme),
);
```

```dart
// v2
final log = TerminalLogger.singleLine(
  theme: Themes.catppuccinMocha,
  themeMode: TerminalThemeMode.static,
);
```

Terminal-only width options move from the text formatter to the terminal logger:

```dart
// v1
final terminal = Handler(
  format: (record) => emitter.text(record, maxValueLength: 120),
);
```

```dart
// v2
final log = TerminalLogger.singleLine(
  maxMessageWidth: 120,
  maxValueWidth: 120,
);
```

Structured machine and file formats always retain complete values; widths are terminal-presentation controls only.

### 3. Replace machine stdout/stderr pipeline assembly

v1 machine output usually wired a JSON or logfmt formatter into a handler:

```dart
// v1
final log = Logger.singleLine(
  handlers: [Handler(format: emitter.json)],
);
```

v2 makes the machine use case explicit:

```dart
// v2
final json = MachineLogger(name: 'audit');
final prettyJson = MachineLogger(jsonIndent: 2);
final logfmt = MachineLogger.logfmt();
```

The default machine JSON output is compact JSON Lines. A non-null `jsonIndent` deliberately produces multiline JSON values, not JSON Lines. Machine output never changes format because of terminal capability or machine-consumer detection.

The old threshold routing rule is still available as use-case configuration:

```dart
// v1
Handler(
  format: emitter.json,
  policy: const StreamPolicy.level(threshold: Level.error),
)
```

```dart
// v2
MachineLogger(stderrThreshold: Level.error)
```

Pass `stderrThreshold: null` to keep all machine events on stdout.

`StreamPolicy.byLevel` and `StreamPolicy.custom` have no direct replacement because arbitrary sink routing was part of the removed pipeline. Choose the destination-specific logger directly, use `CompositeLogger` for fixed fan-out, or implement routing inside a `CallbackLogger`/custom `Logger` when application-specific routing is genuinely needed.

### 4. Replace file sinks and rotating file sinks

A v1 file pipeline assembled an emitter, a handler, a routing policy, and a sink:

```dart
// v1
final log = Logger.singleLine(
  handlers: [
    Handler(
      format: emitter.json,
      policy: StreamPolicy.always(FileSink('app.jsonl')),
    ),
  ],
);
```

v2 file output is a lifecycle-owning logger:

```dart
// v2
final log = FileLogger('app.jsonl', append: false);
log.info('written as JSON Lines');
await log.close();
```

Rotation also moves into the file logger:

```dart
// v1
final rotating = RotatingFileSink(
  'app.log',
  maxBytes: 1024 * 1024,
  maxFiles: 5,
);
final log = Logger.singleLine(
  handlers: [
    Handler(
      format: emitter.json,
      policy: StreamPolicy.always(rotating),
    ),
  ],
);
```

```dart
// v2
final log = FileLogger(
  'app.log',
  rotation: FileRotation.size(
    maxBytes: 1024 * 1024,
    maxFiles: 5,
  ),
);
```

`FileRotation` factories are validating factories, not const constructors. v2 rotation uses strict whole-event UTF-8 byte caps; v1 rotation used soft line-oriented size behavior. Events larger than an empty rotated file are dropped and reported rather than split.

Choose the file format constructor directly: `FileLogger` for JSON, `.text`, `.logfmt`, `.yaml`, `.toml`, or `.mace`. File output is plain and frame-aware. Parent directories are not created, and concurrent loggers using the same path are unsupported.

### 5. Replace asynchronous handler delivery

v1 wrapped a `Handler` and passed the wrapper's handler view into a logger:

```dart
// v1
final async = AsyncHandler(inner, capacity: 1024);
final log = Logger.singleLine(handlers: [async.handler]);
```

v2 wraps any logger:

```dart
// v2
final log = AsyncLogger(
  FileLogger('app.jsonl'),
  capacity: 1024,
  onError: (error, stackTrace) {
    // Observe drops and delivery failures.
  },
);

log.info('accepted quickly');
await log.close();
```

The bounded queue still drops the oldest event when full and reports the drop. Fatal records drain synchronously. `flush()` drains currently queued events; `close()` drains and then closes the wrapped logger when it supports closing.

### 6. Replace fan-out through multiple handlers

v1 fan-out came from a list of handlers:

```dart
// v1
final log = Logger.singleLine(handlers: [consoleHandler, fileHandler]);
```

v2 makes fan-out a logger adapter:

```dart
// v2
final log = CompositeLogger([
  TerminalLogger.singleLine(),
  FileLogger('app.jsonl'),
]);
```

Events fan out in child order, nested composites are allowed, and every child is attempted even when another child fails. The composite does not override child names.

### 7. Replace custom handlers, sinks, and direct record formatting

v1 custom pipeline stages do not migrate into a public v2 pipeline. There is intentionally no public `Handler`, sink interface, or `StreamPolicy` seam.

For callback-shaped output, use `CallbackLogger`:

```dart
// v2
final log = CallbackLogger((record) {
  sendSomewhere(record);
});
```

For deeper behavior, use controlled inheritance:

```dart
// v2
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

External subclasses must be `base`, `final`, or `sealed` because `Logger` is an `abstract base class`. The base type cannot enforce built-in validation, snapshotting, metadata, or error-containment behavior; implement those contracts deliberately or prefer `CallbackLogger` when receiving constructed immutable records is sufficient. See [the custom logger guide](use-cases/composition-custom.md#controlled-inheritance-for-custom-loggers).

If all you need is an encoded event frame, import the advanced serializers:

```dart
// v2
import 'package:logsmith/serialization.dart';

final serializer = JsonRecordSerializer(indent: 2);
final frame = serializer.encode(record);
```

Serializers produce complete event frames; they are not formatter seams for a public handler pipeline.

### 8. Replace terminal color and sink capability overrides

v1 exposed per-sink terminal capability and color-policy machinery. v2 keeps automatic detection internal and exposes logger-level choices:

```dart
// v2
final exact = TerminalLogger.singleLine(
  themeMode: TerminalThemeMode.static,
  theme: Themes.catppuccinLatte,
  colorMode: TerminalColorMode.always,
);
```

`TerminalColorMode.auto` detects styling support per output target. `.never` removes SGR styling while preserving non-color terminal sequences such as hyperlinks. File and machine loggers do not emit terminal styling.

There is no replacement for a custom sink advertising terminal capabilities, because custom sinks are no longer part of the public API. Custom output belongs behind `CallbackLogger` or a custom `Logger` implementation.

## Export inventory

This inventory is exhaustive for public top-level v1 exports that were removed or whose meaning changed in v2. Theme primitives that remain exported — such as `Theme`, `Themes`, `ThemePair`, `BorderTheme`, `Style`, `Color`, `ColorProfile`, `Level`, and `IsolateIdentity` — do not require migration unless they were used through removed pipeline machinery.

### Core logging API

- `Logger` — **replaced**. The same name is now the shared controlled-inheritance interface. `Logger.singleLine`, `Logger.multiline`, and `Logger.boxed` pipeline constructors are replaced by `TerminalLogger.singleLine`, `TerminalLogger.multiline`, and `TerminalLogger.boxed`. Machine and file destinations use `MachineLogger` and `FileLogger`.
- `Record` — **replaced**. It remains public immutable structured event data, but v2 removes the rendering-kind and zone fields. Constructing a `Record` no longer accepts `kind` or `zone`; terminal rendering kind belongs to `TerminalLogger` configuration.
- `defaultLogger` — **removed; no direct replacement**. Construct and pass an application-owned logger explicitly.
- Top-level `trace` — **removed; no direct replacement**. Call `log.trace(...)` on a `Logger`.
- Top-level `debug` — **removed; no direct replacement**. Call `log.debug(...)` on a `Logger`.
- Top-level `info` — **removed; no direct replacement**. Call `log.info(...)` on a `Logger`.
- Top-level `success` — **removed; no direct replacement**. Call `log.success(...)` on a `Logger`.
- Top-level `warning` — **removed; no direct replacement**. Call `log.warning(...)` on a `Logger`.
- Top-level `error` — **removed; no direct replacement**. Call `log.error(...)` on a `Logger`.
- Top-level `fatal` — **removed; no direct replacement**. Call `log.fatal(...)` on a `Logger`.
- `LoggerKind` — **removed; no direct replacement**. Choose a `TerminalLogger` constructor for terminal rendering or `FileTextLayout` for plain file text.
- `LoggerKinds` — **removed; no direct replacement**. Kind/format compatibility is no longer user-assembled pipeline wiring.

### Emitters and serialization

- `Emitter` — **removed; no direct replacement for the facade**. Use a use-case logger for output. Use an individual serializer from `package:logsmith/serialization.dart` when you only need an encoded frame.
- `JsonRecordEncoder` — **replaced** by `JsonRecordSerializer`. Compact frames end with a newline; optional indentation produces multiline JSON.
- `LogfmtRecordEncoder` — **replaced** by `LogfmtRecordSerializer` with explicit `LogfmtNewlineMode.visual`, `.escaped`, or `.raw` framing.
- `YamlRecordEncoder` — **replaced** by `YamlRecordSerializer`. Frames are complete YAML documents beginning with `---` and can concatenate as a multi-document stream.
- `TomlRecordEncoder` — **replaced** by `TomlRecordSerializer`. Frames are `[[event]]` array-of-tables entries; concatenated frames form one TOML document. Nulls are omitted because TOML cannot represent nested null.
- `MaceRecordEncoder` — **replaced** by `MaceRecordSerializer`. Frames are canonical multiline Mace documents in a balanced-document sequence. Nulls are omitted because Mace cannot represent nested null.

### Handlers, routing, and sinks

- `Handler` — **removed; no direct replacement**. Use `TerminalLogger`, `MachineLogger`, or `FileLogger` for built-in output; use `CompositeLogger` for fan-out; use `AsyncLogger` for delivery; use `CallbackLogger` or controlled `Logger` inheritance for custom output.
- `SinkErrorHandler` — **removed**. Use the destination-specific `FileErrorHandler`, `AsyncErrorHandler`, or `CallbackErrorHandler` typedefs.
- `reportSinkError` — **removed; no direct replacement**. Error containment and fallback diagnostics are internal to the built-in loggers.
- `StreamPolicy` — **removed; no direct replacement**. Use `stderrThreshold` on `TerminalLogger` and `MachineLogger` for stdout/stderr severity routing. Use `FileLogger` for file output and `CompositeLogger` when one event must go to multiple destinations.
- `FileSink` — **replaced** by `FileLogger`, which owns format framing, opening, flushing, error reporting, and closing.
- `RotatingFileSink` — **replaced** by `FileLogger` with `FileRotation.size`, `.time`, or `.sizeAndTime`.
- `RecordAwareSink` — **removed; no direct replacement**. Custom record consumers should use `CallbackLogger` or controlled `Logger` inheritance.
- `closeSink` — **removed; no direct replacement**. Await `close()` on the lifecycle-owning logger (`FileLogger`, `CompositeLogger`, or `AsyncLogger`) instead of closing a sink independently.
- `AsyncHandler` — **replaced** by `AsyncLogger`. It wraps any `Logger` rather than exposing a handler view.

### Terminal capability and ANSI policy

- `TerminalCapabilities` — **removed; no direct replacement**. Public custom sinks no longer exist, and terminal capability detection is internal to `TerminalLogger`.
- `ColorPolicy` — **removed**. Use `TerminalColorMode.auto`, `.always`, or `.never`; use `TerminalThemeMode` and a seed `Theme` for theme selection.
- `AnsiSink` — **removed; no direct replacement**. `MachineLogger` and `FileLogger` produce format-native plain output. For terminal output, `TerminalColorMode.never` removes SGR styling while preserving non-color terminal sequences.
- `stripAnsi` — **removed; no direct replacement**. Prefer a logger whose output never contains terminal sequences, or perform stripping in application-owned custom output.
- `stripAnsiStyling` — **removed; no direct replacement**. `TerminalLogger` internalizes SGR-only stripping when `TerminalColorMode.never` is selected.

## Behavioral changes to check after migrating

1. **Construction is validation.** Invalid logger configuration fails at construction; output failures are contained and reported through the destination-specific error path.
2. **Rendering kind moved.** `Record` no longer carries `kind`. Existing code that inspects or copies records must drop that field.
3. **Zone attrs changed shape.** v2 constructors accept `zoneAttrs` as a map from output attr names to zone keys and resolve them at record creation. Precedence is zone attrs, earlier persistent attrs, later `withAttrs` attrs, then call-site attrs.
4. **File artifacts are frame-aware.** Rotation never splits an event frame. Pretty JSON is a sequence of complete JSON values, not one JSON document; YAML is a multi-document stream; TOML is one document; Mace is a balanced-document sequence.
5. **Durability is explicit.** `void log` means acceptance, not durability. Await `flush()` or `close()` when process shutdown or a correctness boundary requires file output to be durable.
6. **Machine schema is stable-additive.** Consumers should tolerate additional fields in future minor versions. The current schema always includes `level`, `levelValue`, UTC `time`, `message`, and `attrs`; optional fields are omitted when absent.
