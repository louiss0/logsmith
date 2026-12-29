# logsmith examples

This directory contains small, runnable programs that demonstrate the public v2 loggers. Each example is intentionally practical rather than exhaustive: it shows where the logger fits, how structured attrs flow through it, and which lifecycle or output behavior matters in real applications.

Run examples from the repository root after fetching dependencies:

```sh
dart pub get
dart run example/terminal_logger.dart
```

## Logger examples

| Example | Logger | What it demonstrates |
| --- | --- | --- |
| `terminal_logger.dart` | `TerminalLogger` | Human-oriented CLI output, persistent request attrs, structured errors, width limits, single-line, multiline, and boxed rendering. |
| `machine_logger.dart` | `MachineLogger` | Compact JSON Lines for machine consumers, a custom severity, nested attrs, errors with stack traces, and explicit logfmt output. |
| `file_logger.dart` | `FileLogger` | JSON Lines file output, size-based rotation, severity-triggered flushing, error reporting, multiline plain-text output, and explicit close. |
| `silent_logger.dart` | `SilentLogger` | A null-object logger selected through application configuration. Run it normally and with `--verbose` to compare behavior. |
| `composite_logger.dart` | `CompositeLogger` | Fan-out of the same event to terminal output and a JSON Lines file, including composite lifecycle handling. |
| `async_logger.dart` | `AsyncLogger` | Bounded asynchronous delivery to a file, delivery-error observation, and deterministic shutdown with `close()`. |
| `callback_logger.dart` | `CallbackLogger` | Exporting immutable `Record` values to application code for metrics and warning/error alerting. |
| `custom_logger.dart` | custom `Logger` | Controlled inheritance: a filtering logger that wraps another logger and only forwards warning-or-more-severe events. |
| `portable_core.dart` | `CallbackLogger`, `CompositeLogger`, `AsyncLogger`, `SilentLogger` | The portable `logsmith_core.dart` import: composition and record capture without native destinations, plus portable serialization from `serialization.dart`. |
| `environment_capture.dart` | `PrintCapture` | Scoped environment bridging: converting Dart `print` output into structured records, redirect versus tee, and printing outside the capture region. |
| `sink_logger.dart` | `SinkLogger` | Explicit primary/error `StringSink` routing in the portable core, compact JSON framing, custom serializer injection, an all-primary null threshold, and derived persistent attrs. |
| `manual_time_source.dart` | `SystemTimeSource`, `ManualTimeSource` | Injectable monotonic time and cancellable single-shot scheduling: real platform timers in production and deterministic time advancement for timer and repeat-coalescing tests. |

Run any one of them directly, for example:

```sh
dart run example/machine_logger.dart
dart run example/silent_logger.dart --verbose
dart run example/callback_logger.dart
```

## File-producing examples

`file_logger.dart`, `composite_logger.dart`, and `async_logger.dart` write real artifacts so you can inspect the output format. By default they use directories below the system temporary directory. Pass a directory path as the first argument to choose another location:

```sh
dart run example/file_logger.dart build/example-file-logs
dart run example/composite_logger.dart build/example-composite-logs
dart run example/async_logger.dart build/example-async-logs
```

The examples create the output directory before constructing a `FileLogger`; `FileLogger` itself deliberately does not create missing parent directories. They also leave the artifacts in place for inspection rather than deleting them.

`file_logger.dart` uses a deliberately small rotation cap so several numbered backup files are produced. Production applications should choose much larger size limits or time-based policies such as `FileRotation.time` and `FileRotation.sizeAndTime`.

## Behavior worth noticing

- All loggers share the same call pattern: `trace`, `debug`, `info`, `success`, `warning`, `error`, and `fatal` forward to the primitive `log` method.
- `withAttrs` returns a derived logger with persistent attrs. It does not mutate the original logger.
- Attrs are structured values. Prefer keys such as `request_id`, `order_id`, and `duration` over embedding every value in the message.
- Passing an `error` and `stackTrace` preserves diagnostic data in the structured record.
- `TerminalLogger` is for people. Its examples rely on the default passive theme mode, so they do not perform active terminal-background probes in non-interactive demonstration runs.
- `MachineLogger` is for machine consumers. Its format is explicit; terminal detection never turns terminal output into JSON or vice versa.
- By default, terminal and machine loggers route warnings and more severe events to stderr. Pass `stderrThreshold: null` where stdout-only behavior is required. `SinkLogger` mirrors that default routing to a caller-supplied error sink; pass `errorThreshold: null` for all-primary output.
- `FileLogger`, `CompositeLogger`, and `AsyncLogger` expose lifecycle behavior. Use `flush()`/`close()` at correctness-sensitive shutdown boundaries; closing an async logger also closes its inner logger when supported.
- `SilentLogger` still validates and accepts events, but writes nothing. This makes it useful when logging is optional rather than when output merely needs filtering.

## Other files in this directory

- `logsmith_example.dart` is a compact API tour combining several destinations.
- `migration/` contains compile-checked examples that accompany `docs/migration-v1-to-v2.md` plus `deep_attr_merging.dart`, which shows the v2-to-v3 nested attr collision behavior change.
- `prototype_border_themes.dart` is a design prototype for comparing boxed-border glyphs, not a recommended application pattern.

The examples are analyzed as Dart code. After changing them, verify them with:

```sh
dart format example
dart analyze example
```
