# File logging

`FileLogger` writes complete framed log events to a file artifact. It owns format framing, file opening, rotation, flushing, error containment, and closing. File output is fully plain: logsmith does not add ANSI or OSC sequences, including hyperlinks.

```dart
final log = FileLogger('logs/app.jsonl');
log.info('compact JSON Lines event');
await log.close();
```

Parent directories are not created. Create the directory before constructing the logger. Missing files are created, but a missing parent or another open failure is reported through the file error path.

## Formats and framing

Every format serializes one complete event frame before writing. Rotation and writes never split a frame.

| Constructor | Artifact framing |
| --- | --- |
| `FileLogger(path)` | JSON. Null `jsonIndent` is compact JSON Lines. Non-null `jsonIndent` is a sequence of complete pretty-printed JSON values, not one JSON document. |
| `FileLogger.text(path)` | Fully plain text. `FileTextLayout.singleLine` escapes embedded newlines; `.multiline` uses `  │ ` visual continuations. |
| `FileLogger.logfmt(path)` | Dot-flattened logfmt. `LogfmtNewlineMode.visual` is the default; `.escaped` keeps one physical line; `.raw` writes literal newlines without visual markers. |
| `FileLogger.yaml(path)` | One YAML document per event beginning with `---`; concatenated events form a valid multi-document YAML stream. |
| `FileLogger.toml(path)` | One `[[event]]` array-of-tables entry per event; concatenated events remain one valid TOML document. |
| `FileLogger.mace(path)` | Canonical multiline Mace documents in a balanced-document sequence. Consumers split complete documents, not lines or blank lines. |

Structured file formats use the same logical schema as machine output. Format-native multiline strings are represented faithfully where the format supports them. JSON and YAML preserve null attrs. TOML and Mace omit null attrs and null nested entries because those formats do not represent nested null.

```dart
final yaml = FileLogger.yaml('logs/events.yaml');
final toml = FileLogger.toml('logs/events.toml');
final plainText = FileLogger.text(
  'logs/events.log',
  layout: FileTextLayout.multiline,
);
final oneLineLogfmt = FileLogger.logfmt(
  'logs/events.logfmt',
  newlineMode: LogfmtNewlineMode.escaped,
);
```

## Rotation

Rotation is optional and checks happen before writes only. logsmith does not start timers or background rotation tasks.

```dart
final sizeLimited = FileLogger(
  'logs/app.jsonl',
  rotation: FileRotation.size(
    maxBytes: 1024 * 1024,
    maxFiles: 5,
  ),
);

final daily = FileLogger(
  'logs/app.jsonl',
  rotation: FileRotation.time(
    period: const Duration(days: 1),
    mode: FileTimeRotationMode.aligned,
  ),
);

final bounded = FileLogger(
  'logs/app.jsonl',
  rotation: FileRotation.sizeAndTime(
    maxBytes: 1024 * 1024,
    period: const Duration(hours: 1),
    mode: FileTimeRotationMode.rolling,
  ),
);
```

- `FileRotation.size` enforces a strict UTF-8 byte cap. The cap counts the complete event frame, including framing and newline bytes.
- Events are never split or byte-truncated. An event too large for an empty rotated file is dropped and reported through `onError`.
- `FileRotation.time` rotates when a write occurs after the current time boundary. `FileTimeRotationMode.aligned` uses UTC epoch-aligned period boundaries; `.rolling` anchors one period after opening and re-anchors after rotation.
- `FileRotation.sizeAndTime` checks time first and size second. Either condition may rotate the active file.
- Size-only backups use numbered names such as `app.1.log`.
- Time-containing rotation uses hybrid UTC timestamp/sequence names such as `app.20261201T153000Z.1.log`.
- `maxFiles` counts retained backups, not the active file. `maxBytes`, `maxFiles`, and `period` must be positive.
- `append: false` truncates only the active file when opening; it does not delete or truncate existing backups.

## Lifecycle, errors, and durability

Files open eagerly at construction. `void log` means the event was accepted for file output, not that it is durable on disk.

`flushOn` defaults to `Level.error`: records at or above that severity trigger a flush after their write. Pass `flushOn: null` to disable severity-triggered flushes. Explicit `flush()` and `close()` use the strongest disk-flush primitive available to the implementation. This prioritizes durability over throughput and may block the caller.

```dart
final log = FileLogger(
  'logs/app.jsonl',
  flushOn: Level.error,
  onError: (error, stackTrace) {
    // Report open, write, rotation, and flush failures.
  },
);

log.info('accepted');
await log.flush(); // durability boundary
await log.close(); // flush + close before process exit
```

Error behavior:

- `onError` observes open, write, rotation, and flush failures.
- Without `onError`, a small fallback diagnostic goes to stderr.
- Output failures do not escape `log` and lifecycle futures report through the same error path rather than completing with those output errors.
- `close()` flushes before closing and is idempotent.
- Logging after close throws `StateError`. `flush()` after close is a no-op.

`withAttrs` children share the same underlying file resource. Closing any logger derived from the same root closes the resource for all of them. The derived loggers preserve path, format, rotation, append/open state, flush behavior, error hook, capture configuration, zone attrs, and name.

## Ordering and same-path limitations

Events accepted through one file logger are written in accepted order. There is no cross-logger or cross-process coordination. same-path concurrent loggers are unsupported and uncoordinated, even in the same process; create one logger and share or derive it instead. Separate processes writing the same path can overwrite, interleave, corrupt, or rotate artifacts unpredictably.

Use a [`CompositeLogger`](composition-custom.md) if the same event must go to a file and another destination. Wrap a file logger in [`AsyncLogger`](composition-custom.md) if file delivery should move off the logging call path, understanding that asynchronous acceptance makes explicit `flush()`/`close()` boundaries even more important.
