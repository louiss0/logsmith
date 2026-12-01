# logsmith v2 use-case logger decision spec

Status: decision spec, not yet implemented  
Date: 2026-12-01  
Source decisions: tickets 01–08 in `.scratch/use-case-loggers/issues/`

## 1. Purpose and scope

logsmith v2 replaces v1's user-assembled `Logger`/`Handler`/sink pipeline with use-case-oriented loggers. Application code creates or receives a logger and calls methods on it:

```dart
final log = TerminalLogger.singleLine(name: 'billing');
log.info('invoice charged', attrs: {'amount': 19.99});
```

This document is the design contract for implementation. It is not a promise that the current `lib/` code already behaves this way.

Settled scope:

- no package-owned mutable default logger;
- no top-level `info(...)`-style logging API;
- method-first logging through a shared `Logger` base type;
- first-class terminal, machine, file, and silent use cases;
- composition, async delivery, and controlled custom output without public handlers;
- direct v2 migration documentation rather than a transitional v1.1 deprecation release.

## 2. Shared logging interface

```dart
abstract base class Logger {
  Logger({this.name});

  final String? name;

  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  });

  Logger withAttrs(Map<String, Object?> attrs);
}
```

Package-exported extension methods provide:

```dart
log.trace(...);
log.debug(...);
log.info(...);
log.success(...);
log.warning(...);
log.error(...);
log.fatal(...);
```

Each level method has the same optional parameters — `attrs`, `error`, and `stackTrace` — and forwards unchanged to `log`. Custom levels are supported through generic `log`.

Custom implementations use controlled inheritance:

```dart
final class MemoryLogger extends Logger {
  MemoryLogger({super.name});

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    // custom behavior
  }

  @override
  MemoryLogger withAttrs(Map<String, Object?> attrs) {
    // preserve implementation and configuration
  }
}
```

External subclasses must be `base`, `final`, or `sealed`. Concrete implementations may narrow the return type of `withAttrs`.

## 3. Shared behavioral contract

- Attrs are validated, normalized, and snapshotted at method boundaries, including in `SilentLogger`.
- `null` is an explicit structured attr value, not removal.
- Precedence is zone attrs < earlier persistent attrs < later `withAttrs` attrs < call-site attrs.
- `withAttrs` returns an immutable derived logger and preserves implementation, destination, rendering kind, format, name, capture configuration, routing, rotation, and delivery behavior; only persistent attrs change.
- If `error` is supplied without `stackTrace`, the logger captures the current stack at the logging call. Explicit stack traces are used exactly as supplied.
- Output/sink failures must not escape `log`; invalid arguments and lifecycle misuse may throw programmer errors.
- `void log` means the event was accepted, not necessarily durably flushed.
- `Record` remains public structured domain data but is not part of the `Logger` method interface.
- v2 `Record` does not carry rendering kind. Visual rendering kind is `TerminalLogger` configuration, not event data.
- `Logger` does not expose Handler, Emitter, StreamPolicy, sinks, format machinery, delivery machinery, or capture configuration as interface members.

## 4. TerminalLogger

`TerminalLogger` is the human-oriented terminal text logger. It always emits terminal text, even when redirected or piped; it never switches automatically to structured output. Terminal capability affects styling/presentation, not format.

```dart
final class TerminalLogger extends Logger {
  TerminalLogger.singleLine({
    super.name,
    Theme? theme,
    TerminalThemeMode themeMode = TerminalThemeMode.adaptive,
    TerminalColorMode colorMode = TerminalColorMode.auto,
    Level? stderrThreshold = Level.warning,
    int? maxMessageWidth = 120,
    int? maxValueWidth = 120,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });

  TerminalLogger.multiline({
    super.name,
    Theme? theme,
    TerminalThemeMode themeMode = TerminalThemeMode.adaptive,
    TerminalColorMode colorMode = TerminalColorMode.auto,
    Level? stderrThreshold = Level.warning,
    int? maxMessageWidth,
    int? maxValueWidth,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });

  TerminalLogger.boxed({
    super.name,
    Theme? theme,
    TerminalThemeMode themeMode = TerminalThemeMode.adaptive,
    TerminalColorMode colorMode = TerminalColorMode.auto,
    Level? stderrThreshold = Level.warning,
    int? maxMessageWidth,
    int? maxValueWidth,
    BorderTheme? borderTheme,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });
}
```

Behavior:

- `.singleLine()` escapes embedded newlines; every event is one physical line.
- `.multiline()` preserves multiline content with `  │ ` continuations.
- `.boxed()` renders the frame and level/name/timestamp heading.
- Explicit `borderTheme` overrides theme glyphs, but `TERM=dumb` forces ASCII fallback.
- Default theme family is Catppuccin Mocha ↔ Latte.
- `theme` is a seed in adaptive/passive mode and exact in static mode.
- `TerminalThemeMode.adaptive` is default: OSC-11 probe, then `COLORFGBG`, then dark fallback.
- `.passive` skips active probing; `.static` uses the exact selected variant.
- Unpaired themes fall back to Catppuccin; inverse themes are not synthesized.
- Active probing starts at construction and one probe result is reused for the process lifetime.
- Probe timeout/buffer/drop/fatal behavior is fixed internally in the v1 shape: 50 ms, 256 records, drop-oldest reporting, fatal bypass.
- `TerminalColorMode.auto/always/never` controls color only. `always` does not force probing for high-confidence machine consumers. `never` strips SGR styling but preserves non-color terminal sequences such as hyperlinks.
- Widths are terminal cells including ellipsis; `null` is unlimited. Widths apply to messages and scalar attr values, not error text or stack traces.
- `.singleLine()` defaults both widths to 120; multiline/boxed default unlimited.
- `stderrThreshold` defaults to `Level.warning`; `null` keeps all output on stdout.
- Zone attrs are read from `Zone.current` at each logging call and have lowest precedence.
- Advanced theme types remain public, but TerminalLogger does not expose Handler, StreamPolicy, ColorPolicy, sink replacement, probe inputs/timeouts, or sink-error hooks.

## 5. MachineLogger

`MachineLogger` is the machine-oriented stdout/stderr logger. It emits explicit structured formats and never adapts format or styling based on terminal/machine-consumer detection.

```dart
final class MachineLogger extends Logger {
  MachineLogger({
    super.name,
    int? jsonIndent,
    Level? stderrThreshold = Level.warning,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });

  MachineLogger.logfmt({
    super.name,
    Level? stderrThreshold = Level.warning,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });
}
```

Behavior:

- Unnamed `MachineLogger(...)` is the hidden-default JSON constructor.
- `jsonIndent: null` means compact JSON Lines. Non-null indentation is spaces per level, must be nonnegative, and explicitly makes output multiline rather than JSON Lines.
- `MachineLogger.logfmt(...)` selects logfmt. There is no `.json()` alias or format enum.
- Output never adds ANSI/OSC styling or control sequences.
- Every event ends with a newline.
- Logfmt uses v1 visual continuations for newline-containing strings: lines join with `\n  │ ` inside the quoted value. This intentionally presentation-transforms data.
- Logfmt otherwise uses v1 quoting, dotted `attrs.*` flattening, compact-JSON list values, explicit nulls, and empty-attrs omission.
- No color mode, theme knob, rendering-kind constructor, sink/handler seam, truncation knob, or detection setting.

Stable additive machine schema:

```json
{
  "level": "WARN",
  "levelValue": 4,
  "time": "2026-01-01T00:00:00.000Z",
  "message": "message",
  "name": "optional-name",
  "attrs": {},
  "error": "optional error string",
  "stackTrace": "optional stack string",
  "caller": "optional caller string",
  "isolate": {
    "id": 7,
    "vmId": "optional-vm-id",
    "name": "optional-isolate-name"
  }
}
```

Schema rules:

- `level` is `Level.name`; `levelValue` is numeric `Level.value`.
- `time` is fixed UTC ISO 8601.
- `attrs` is always an object in JSON.
- `error` and `stackTrace` are diagnostic strings only.
- Optional metadata is omitted when absent.
- Dates become UTC ISO strings, durations integer microseconds, URIs strings, and non-finite numbers strings.
- v2 may add fields but not remove, rename, or incompatibly change meanings. Field order is deterministic but not contractual.

Stream behavior:

- `stderrThreshold` defaults to warning; `null` keeps all records on stdout.
- Ordering is per-stream only; split stdout/stderr has no reliable cross-stream ordering.
- Each event plus newline is written in one sink write where possible.
- No routine per-event flush; `void log` is acceptance, not durability.

## 6. FileLogger

`FileLogger` is the file-artifact logger. It writes complete events using format-aware stream framing and does not fan out to terminal output.

```dart
typedef FileErrorHandler =
    void Function(Object error, StackTrace stackTrace);

final class FileLogger extends Logger {
  FileLogger(
    String path, {
    super.name,
    int? jsonIndent,
    FileRotation? rotation,
    Level? flushOn = Level.error,
    bool append = true,
    FileErrorHandler? onError,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });

  FileLogger.text(
    String path, {
    super.name,
    FileTextLayout layout = FileTextLayout.singleLine,
    FileRotation? rotation,
    Level? flushOn = Level.error,
    bool append = true,
    FileErrorHandler? onError,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });

  FileLogger.logfmt(
    String path, {
    super.name,
    LogfmtNewlineMode newlineMode = LogfmtNewlineMode.visual,
    FileRotation? rotation,
    Level? flushOn = Level.error,
    bool append = true,
    FileErrorHandler? onError,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });

  FileLogger.yaml(
    String path, {
    super.name,
    FileRotation? rotation,
    Level? flushOn = Level.error,
    bool append = true,
    FileErrorHandler? onError,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });

  FileLogger.toml(
    String path, {
    super.name,
    FileRotation? rotation,
    Level? flushOn = Level.error,
    bool append = true,
    FileErrorHandler? onError,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });

  FileLogger.mace(
    String path, {
    super.name,
    FileRotation? rotation,
    Level? flushOn = Level.error,
    bool append = true,
    FileErrorHandler? onError,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });

  Future<void> flush();
  Future<void> close();
}
```

Supporting types:

```dart
enum FileTextLayout { singleLine, multiline }
enum LogfmtNewlineMode { visual, escaped, raw }
enum FileTimeRotationMode { aligned, rolling }

final class FileRotation {
  const FileRotation.size({required int maxBytes, int maxFiles = 5});
  const FileRotation.time({
    required Duration period,
    FileTimeRotationMode mode = FileTimeRotationMode.aligned,
    int maxFiles = 5,
  });
  const FileRotation.sizeAndTime({
    required int maxBytes,
    required Duration period,
    FileTimeRotationMode mode = FileTimeRotationMode.aligned,
    int maxFiles = 5,
  });
}
```

File format behavior:

- Unnamed `FileLogger(...)` writes JSON. `jsonIndent: null` is compact JSON Lines; non-null indentation produces a sequence of complete pretty JSON values, neither JSON Lines nor one JSON document.
- `.text()` is fully plain. `FileTextLayout.singleLine` escapes newlines; `.multiline` uses `  │ ` continuations.
- `.logfmt()` modes are `.visual` (default v1 `\n  │ ` continuations), `.escaped` (one physical line), and `.raw` (literal newline without markers).
- `.yaml()` writes each event as a document beginning with `---`, producing a valid multi-document YAML stream.
- `.toml()` writes each event as a `[[event]]` array-of-tables entry, keeping the file one valid TOML document.
- `.mace()` writes canonical multiline Mace documents as a balanced-document sequence. Consumers split complete documents, not lines or blank lines.
- Structured formats use the same logical schema as machine output, with format-specific physical framing.
- Structured multiline strings use format-native faithful representations.
- JSON/YAML preserve null attrs; TOML/Mace omit null attrs because nested null is not representable.
- File output is fully plain: no logger-added ANSI/OSC sequences, including hyperlinks.

Rotation behavior:

- `rotation: null` means no rotation; checks happen before writes only, never through a background timer.
- Size caps are strict UTF-8 byte caps. Events are never split or byte-truncated.
- An event too large for an empty file is dropped and reported through `onError`.
- Size-only rotation uses numbered backups such as `app.1.log`.
- Time-containing rotation uses hybrid UTC timestamp/sequence names such as `app.20261201T153000Z.1.log`.
- `FileTimeRotationMode.aligned` uses UTC epoch-aligned period boundaries. `rolling` anchors when the logger opens the active file and re-anchors after rotation.
- `.sizeAndTime` checks time first, then size; either may rotate.
- `maxFiles` counts backups, not the active file. `maxBytes`, `maxFiles`, and `period` must be positive.
- `append: false` truncates only the active file at open, not backups.
- Parent directories are not created. Same-path concurrent loggers are unsupported/uncoordinated.

Lifecycle, errors, durability, and ordering:

- Files open eagerly; missing files are created, missing parents are not.
- `flushOn` defaults to `Level.error`; `null` disables severity-triggered flushes.
- Severity-triggered, explicit, and close-time flushes use the strongest disk-flush primitive available to the implementation. Durability is prioritized over throughput and may block the caller.
- `flush()` completes when pending output is flushed under that policy; errors are reported, not thrown from the future.
- `close()` flushes before closing and is idempotent. Logging after close throws `StateError`; `flush()` after close is a no-op.
- `withAttrs` children share the underlying file resource; closing one closes it for all.
- `onError` observes open/write/rotation/flush failures. Without it, a small fallback diagnostic goes to stderr. Output errors do not escape `log`.
- Events from one logger are written in accepted order. No cross-logger/process coordination exists.

## 7. SilentLogger

`SilentLogger` is the null-object logger:

```dart
final class SilentLogger extends Logger {
  SilentLogger({super.name});
}
```

It accepts, validates, and snapshots events like any other logger, honors immutable `withAttrs`, and produces no output or I/O. It has no capture/zone knobs, lifecycle, error hooks, or enable switch.

## 8. Composition, asynchronous delivery, and custom output

### CompositeLogger

```dart
final class CompositeLogger extends Logger {
  CompositeLogger(List<Logger> loggers);

  Future<void> flush();
  Future<void> close();
}
```

- Child list must be non-empty; empty input throws `ArgumentError`.
- Nested composites are allowed.
- Events fan out in child order and every child is attempted even if another fails.
- `withAttrs` derives every child and preserves structure.
- `flush()`/`close()` attempt every child exposing equivalent lifecycle behavior.
- Composite does not override child names.

### AsyncLogger

```dart
typedef AsyncErrorHandler =
    void Function(Object error, StackTrace stackTrace);

final class AsyncLogger extends Logger {
  AsyncLogger(
    Logger inner, {
    int capacity = 1024,
    AsyncErrorHandler? onError,
  });

  Future<void> flush();
  Future<void> close();
}
```

- `capacity` must be positive.
- Bounded queue drops the oldest event when full and reports the drop.
- Fatal records drain synchronously before returning.
- `flush()` drains queued events; `close()` drains and closes the inner logger where possible.
- Async does not override the inner logger name.

### CallbackLogger

```dart
typedef CallbackErrorHandler =
    void Function(Object error, StackTrace stackTrace);

final class CallbackLogger extends Logger {
  CallbackLogger(
    void Function(Record record) callback, {
    super.name,
    CallbackErrorHandler? onError,
  });
}
```

- Callback receives immutable structured `Record`s.
- Callback exceptions are output failures: reported through `onError`/fallback diagnostics and never propagated through `log`.
- `withAttrs` preserves callback and error behavior while adding persistent attrs.

Controlled inheritance remains the deepest custom extension seam.

## 9. Public API and compatibility

v2 is a clean major-version break. No v1 pipeline API remains exported for source compatibility.

Public imports:

```dart
import 'package:logsmith/logsmith.dart';
```

Primary API: levels, `Logger`, `Record`, use-case loggers, composition/async/callback adapters, and normal configuration/theme types.

```dart
import 'package:logsmith/serialization.dart';
```

Advanced Record serialization utilities and format-specific serialization types. These are utilities, not pipeline assembly machinery.

Internalized v1 machinery:

- `Handler`;
- sink types;
- `StreamPolicy`;
- user-assembled formatting/routing pipeline machinery.

Compatibility promises:

- v2 public API follows semantic versioning.
- Machine structured schema is stable-additive.
- v1→v2 is explicitly breaking and documented rather than hidden behind parallel APIs.

## 10. Migration contract and examples

### Top-level/default logging

v1:

```dart
info('started', attrs: {'port': 8080});
```

v2:

```dart
final log = TerminalLogger.singleLine(name: 'app');
log.info('started', attrs: {'port': 8080});
```

Application code that needs destination independence accepts `Logger`:

```dart
void runJob(Logger log) {
  log.info('job started');
}
```

### Visual terminal logging

v1:

```dart
final log = Logger.singleLine(
  handlers: [Handler(format: emitter.text)],
);
```

v2:

```dart
final log = TerminalLogger.singleLine();
```

Use `.multiline()` or `.boxed()` for the corresponding visual shape.

### Machine stdout/stderr logging

v1:

```dart
final log = Logger.singleLine(
  handlers: [Handler(format: emitter.json)],
);
```

v2:

```dart
final log = MachineLogger();
final logfmt = MachineLogger.logfmt();
```

### File output and rotation

v1:

```dart
final log = Logger.singleLine(
  handlers: [
    Handler(
      format: emitter.json,
      policy: StreamPolicy.always(
        RotatingFileSink('app.log', maxBytes: 1024 * 1024),
      ),
    ),
  ],
);
```

v2:

```dart
final log = FileLogger(
  'app.log',
  rotation: const FileRotation.size(maxBytes: 1024 * 1024),
);
```

### Asynchronous delivery

v1:

```dart
final async = AsyncHandler(inner, capacity: 1024);
final log = Logger.singleLine(handlers: [async.handler]);
```

v2:

```dart
final log = AsyncLogger(
  FileLogger('app.jsonl'),
  capacity: 1024,
);
```

### Fan-out

v1:

```dart
final log = Logger.singleLine(handlers: [consoleHandler, fileHandler]);
```

v2:

```dart
final log = CompositeLogger([
  TerminalLogger.singleLine(),
  FileLogger('app.jsonl'),
]);
```

### Custom output and custom formatters

v1 custom handlers/sinks/formatters do not migrate into a built-in pipeline. Use controlled inheritance:

```dart
final class MemoryLogger extends Logger {
  final records = <Record>[];

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    // validate/build/store or forward as appropriate
  }

  @override
  MemoryLogger withAttrs(Map<String, Object?> attrs) {
    // Return a derived immutable logger with merged persistent attrs.
  }
}
```

or use the callback adapter:

```dart
final log = CallbackLogger((record) {
  sendSomewhere(record);
});
```

Advanced serialization utilities may be imported from `package:logsmith/serialization.dart` when building custom output.

### Migration documentation requirement

v2 must ship:

- a structured changelog organized by removed/replaced/added APIs;
- a task-oriented migration guide with before/after examples;
- a migration path or explicit “no replacement” note for every removed public v1 export;
- executable or compile-checked examples where practical.

## 11. Documentation impact

Implementation must update or create:

- README quickstart using `TerminalLogger.singleLine`;
- machine-output documentation including schema stability and logfmt continuation caveats;
- file-output documentation covering format framing, rotation, durability cost, lifecycle, and same-path limitations;
- composition/async/callback documentation;
- custom logger inheritance guide;
- migration guide and changelog;
- API docs for every public constructor, enum, error typedef, lifecycle method, and compatibility contract;
- ADR or superseding documentation if implementation reveals a contradiction with ADR 0001. Current v2 decisions preserve it.

## 12. Implementation test requirements

Required test groups before v2 release:

1. Shared interface:
   - controlled inheritance compiles externally;
   - extension methods forward exactly;
   - attr validation/snapshotting/precedence/null semantics;
   - error-without-stack captures current stack;
   - `withAttrs` preserves implementation-specific configuration.
2. Terminal:
   - rendering kinds, redirection behavior, width defaults/null behavior;
   - theme modes, static escape hatch, Catppuccin fallback, shared probe reuse;
   - color modes, SGR-only stripping, hyperlink preservation;
   - stderr threshold and zone/caller/isolate metadata.
3. Machine:
   - compact/indented JSON framing;
   - schema fields including `levelValue` and optional omission;
   - logfmt visual continuation behavior;
   - one-write-per-event behavior, routing, per-stream ordering documentation;
   - no ANSI/OSC or detection-driven format changes.
4. File:
   - every constructor and format framing rule;
   - YAML multi-document validity, TOML whole-file validity, balanced Mace documents;
   - null/multiline representation by format;
   - strict size rotation, time rotation modes, hybrid filenames, retention, oversized-event reporting;
   - eager open, append/truncate, flush durability behavior, close idempotence, post-close misuse;
   - shared resource behavior across `withAttrs` children.
5. Silent:
   - validation still occurs;
   - no output/I/O;
   - immutable attrs behavior.
6. Composition/extensibility:
   - composite ordering, non-empty validation, nested composites, all-child failure isolation;
   - lifecycle attempted across children;
   - async capacity validation, drop-oldest reporting, fatal drain, flush/close draining;
   - callback receives immutable Record and callback failures are contained.
7. Public API/migration:
   - intended exports are present and internal machinery is not exported;
   - basic and serialization imports compile independently;
   - migration examples compile or are test-verified;
   - every removed v1 export appears in migration documentation.

## 13. Explicit exclusions and later work

- No production v2 implementation has been approved by this document alone.
- No network sinks, aggregation integrations, Flutter-specific support, cron-like rotation, or public handler pipeline.
- No fan-out knob inside individual use-case loggers; use `CompositeLogger`.
- No asynchronous knobs duplicated on every logger; use `AsyncLogger`.
- Time-based rotation is limited to the specified aligned/rolling period model.
