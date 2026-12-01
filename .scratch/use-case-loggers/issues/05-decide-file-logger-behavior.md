# Decide FileLogger behavior

Type: grilling
Status: resolved
Blocked by: 02

## Question

Decide the v2 `FileLogger` behavior and constructor surface: default format, how alternative formats are configured, rotation and flushing options, close/shutdown lifecycle, append versus truncate behavior, error behavior, and whether file output can also fan out to terminal without public handlers.

## Comments

- 2026-12-01: Claimed the ticket and inspected v1 `FileSink`, `RotatingFileSink`, `AsyncHandler` lifecycle behavior, public exports, format encoders, goldens, and the v1 sink/rotation specification.
- 2026-12-01 round 1: The user chose named format constructors, a `FileRotation` object, nullable `flushOn`, and concrete `flush`/`close` lifecycle methods.
- 2026-12-01 round 2: The user chose unnamed JSON plus five format constructors, an `append` boolean, `StateError` for post-close logging, and no FileLogger-owned fan-out.
- 2026-12-01 round 3: The user chose format-aware valid streams and initially ambiguous file-specific schema, single/multi text selection, and configurable logfmt newline behavior.
- 2026-12-01 round 4: The user clarified that file output uses the same logical schema with format-specific physical framing, chose a text-layout enum, a three-mode logfmt newline enum, and file-only knobs.
- 2026-12-01 round 5: The user chose JSON value sequences, `---` YAML document markers, TOML `[[event]]` entries, and canonical multiline Mace.
- 2026-12-01 round 6: The user chose balanced-document Mace framing, format-native faithful multiline data, format-capability-dependent nulls, and fully plain file output.
- 2026-12-01 round 7: The user requested strict size caps and time rotation, chose truncate-active-only behavior, an `onError` callback, and idempotent close semantics.
- 2026-12-01 round 8: The user chose drop-and-report for oversized events, delegated configurable time-rotation details, chose three rotation constructors, and chose hybrid timestamp/sequence filenames.
- 2026-12-01 round 9: The user locked the proposed strict size + configurable time rotation model, terminal/machine metadata parity, `FileErrorHandler`, and the proposed enum names.
- 2026-12-01 round 10: The user chose eager open without parent creation, delegated durability to the safest option, open-then-rotation rolling anchors, and accepted-order writes.
- 2026-12-01: The user confirmed the complete contract, including durability-over-throughput flush behavior.

## Answer

`FileLogger` is the file-artifact use-case logger. It writes complete events to a file using format-aware stream framing. It does not fan out to terminal output and does not expose Handler/Emitter/sink machinery.

Constructor surface:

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

  FileLogger.yaml(...same common parameters...);
  FileLogger.toml(...same common parameters...);
  FileLogger.mace(...same common parameters...);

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
  const FileRotation.size({
    required int maxBytes,
    int maxFiles = 5,
  });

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

Format behavior:

- Unnamed `FileLogger(...)` writes JSON.
- `jsonIndent: null` produces compact JSON Lines; non-null indentation produces a sequence of complete pretty JSON values. Indented output is neither JSON Lines nor one JSON document.
- `jsonIndent` must be nonnegative.
- `.text()` is fully plain text. `FileTextLayout.singleLine` escapes embedded newlines and writes one physical line per event. `FileTextLayout.multiline` preserves multiline content using the established `  │ ` continuation style.
- `.logfmt()` supports `LogfmtNewlineMode.visual` (v1 `\n  │ ` continuations, the default), `.escaped` (literal backslash-n escaping, one physical line per event), and `.raw` (literal newlines without inserted visual markers).
- `.yaml()` writes one YAML document per event, each beginning with `---`, producing a valid multi-document YAML stream.
- `.toml()` writes one `[[event]]` array-of-tables entry per event, keeping the file one valid TOML document.
- `.mace()` writes canonical multiline Mace documents as a balanced-document sequence. Consumers split complete Mace documents, not lines or blank lines.
- Structured formats share the same logical event schema as `MachineLogger`, including `level`, `levelValue`, UTC `time`, `message`, optional metadata, and attrs; only physical framing differs.
- Multiline strings use format-native faithful representations in structured formats.
- JSON/YAML preserve explicit null attrs. TOML/Mace omit null attrs because they cannot represent nested null.
- File output is fully plain: no logger-added ANSI/OSC sequences, including hyperlinks.

Rotation behavior:

- `rotation: null` means no rotation.
- Rotation is checked before writes only; there is no background timer.
- Size caps are strict UTF-8 byte caps.
- Events are never split or byte-truncated.
- If an event cannot fit even in an empty file, it is dropped and reported through `onError`.
- Size-only rotation uses numbered backups such as `app.1.log`.
- Time-containing rotation uses hybrid UTC timestamp/sequence names such as `app.20261201T153000Z.1.log`.
- `FileTimeRotationMode.aligned` uses UTC epoch-aligned period boundaries; hourly/daily periods therefore align to UTC clock boundaries.
- `FileTimeRotationMode.rolling` anchors when the logger opens the active file and re-anchors after each rotation.
- In `.sizeAndTime`, either time or size can trigger rotation; time is checked first.
- `maxFiles` counts rotated backups, not the active file.
- `maxBytes`, `maxFiles`, and `period` must be positive.
- `append: false` truncates only the active file when opening; it does not delete backups.
- Parent directories are not created automatically.
- Same-path concurrent loggers are unsupported and uncoordinated.

Lifecycle, errors, durability, and ordering:

- Files are opened eagerly; missing files are created, but missing parent directories are not.
- `flushOn` defaults to `Level.error`; `null` disables severity-triggered flushes.
- Severity-triggered flushes, explicit `flush()`, and close-time flushing all use the strongest disk-flush primitive available to the implementation. This deliberately prioritizes durability over throughput and may block the calling isolate.
- `flush()` completes when pending output has been flushed according to that durability policy. Errors are reported through `onError` rather than thrown from the future.
- `close()` flushes before closing and is idempotent.
- Logging after close throws `StateError`.
- `flush()` after close is a no-op.
- `withAttrs`-derived loggers share the same underlying file resource; closing one closes the destination for all.
- `onError` observes open, write, rotation, and flush failures. When omitted, failures produce a small fallback diagnostic on stderr. Output errors do not escape `log`.
- Events from one `FileLogger` are written in accepted order. There is no ordering or coordination guarantee across independent loggers, isolates, or processes.
- `captureCaller`, `captureIsolate`, and `zoneAttrs` have the same semantics and precedence as the other use-case loggers.
- Invalid constructor arguments may throw programmer errors, while destination/output failures follow the non-throwing error-reporting contract.

Excluded constructor surface:

- No terminal fan-out knob or secondary logger parameter.
- No `Handler`, `Emitter`, `StreamPolicy`, sink replacement, or color machinery.
- No asynchronous-delivery configuration; that remains a later extensibility/composition decision.

Verification evidence:

- Decision was checked against `lib/src/sinks.dart`, `lib/src/handler.dart`, `lib/src/emitter.dart`, v1 goldens, `docs/spec-v1.md`, and the v1 Mace framing documentation.
- Dart documentation was checked for the difference between `IOSink.flush` (buffer acceptance, not necessarily OS flush) and `RandomAccessFile.flush`/`flushSync` (documented disk flush); this motivated the explicit durability-over-throughput interpretation.
- The design departs deliberately from v1 rotation in two ways: strict rather than soft size caps, and initial support for time-based rotation.
- No production `lib/` implementation was changed.

Commit pointer: resolution recorded in the commit that resolves this ticket.
