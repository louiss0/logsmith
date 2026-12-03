# logsmith

`logsmith` is a pure-Dart structured-logging library for command-line and server programs. Version 2 is organized around use-case loggers rather than user-assembled output pipelines: choose a terminal, machine, file, silent, composite, asynchronous, or callback logger, then call methods such as `info` and `error` on it.

[![version](https://img.shields.io/github/v/tag/louiss0/logsmith?label=version)](https://github.com/louiss0/logsmith/tags) [![CI](https://img.shields.io/github/actions/workflow/status/louiss0/logsmith/ci.yml?branch=main)](https://github.com/louiss0/logsmith/actions/workflows/ci.yml) [![License: BSD-3-Clause](https://img.shields.io/badge/license-BSD--3--Clause-blue.svg)](LICENSE)

## Quick start

Add the package (the supported SDK range is declared in [`pubspec.yaml`](pubspec.yaml)):

```sh
dart pub add logsmith
```

Create or inject a `Logger`, then log through methods:

```dart
import 'package:logsmith/logsmith.dart';

void runJob(Logger log) {
  log.info('job started', attrs: {'job': 'billing-import'});
}

void main() {
  final log = TerminalLogger.singleLine(name: 'billing');

  runJob(log);
  log.success(
    'invoice charged',
    attrs: {
      'invoice_id': 'inv-1024',
      'amount': 19.99,
      'currency': 'USD',
    },
  );

  log.withAttrs({'request_id': 'req-42'}).info('charge confirmed');
}
```

There is no package-owned default logger and no top-level `info(...)` API. Application code that needs destination independence should accept the shared `Logger` type.

## Documentation

- [Terminal logging](docs/use-cases/terminal.md): rendering shapes, themes, color behavior, routing, widths, and metadata.
- [Machine logging](docs/use-cases/machine.md): stable schema, JSON framing, logfmt caveats, routing, and ordering.
- [File logging](docs/use-cases/file.md): format framing, rotation, durability, lifecycle, errors, and file-sharing limitations.
- [Composition and custom output](docs/use-cases/composition-custom.md): silent, composite, async, callback, and custom loggers.
- [Migrating from v1 to v2](docs/migration-v1-to-v2.md): task-oriented examples and the exhaustive removed-export inventory.
- [Changelog](CHANGELOG.md): removed, replaced, and added APIs.

## Use-case loggers

### TerminalLogger

`TerminalLogger` writes human-oriented terminal text. Terminal capability affects styling and presentation, never the format.

```dart
final compact = TerminalLogger.singleLine(name: 'api');
final expanded = TerminalLogger.multiline(name: 'worker');
final framed = TerminalLogger.boxed(
  name: 'release',
  borderTheme: BorderTheme.rounded,
);

compact.info('one physical line');
expanded.warning('preserved\nacross lines');
framed.success('deployment complete');
```

- `.singleLine` escapes embedded newlines and defaults message/scalar-value widths to 120 terminal cells.
- `.multiline` preserves multiline content with `  │ ` continuations.
- `.boxed` renders a border frame with level, logger name, and timestamp in the heading.
- `TerminalThemeMode.adaptive` is the default; use `.passive` or `.static` when active OSC-11 probing is inappropriate.
- `TerminalColorMode.auto`, `.always`, and `.never` control SGR styling without changing the output format.
- `stderrThreshold` defaults to `Level.warning`; pass `null` to keep all output on stdout.

### MachineLogger

`MachineLogger` writes explicit structured output to stdout/stderr. It never changes format or styling based on terminal or machine-consumer detection.

```dart
final json = MachineLogger(name: 'audit');
final prettyJson = MachineLogger(jsonIndent: 2);
final logfmt = MachineLogger.logfmt();

json.info('compact JSON Lines event');
prettyJson.info('multiline JSON event');
logfmt.info('logfmt event');
```

JSON output uses the stable-additive machine schema with `level`, `levelValue`, UTC `time`, `message`, optional `name`, `attrs`, and optional diagnostic metadata. Compact output is JSON Lines; non-null indentation intentionally produces multiline JSON values.

### FileLogger

`FileLogger` writes complete framed events to a file artifact.

```dart
final log = FileLogger(
  'logs/app.jsonl',
  rotation: FileRotation.size(maxBytes: 1024 * 1024),
);

log.info('written as compact JSON Lines');
await log.close();
```

Constructors are available for JSON (the unnamed constructor), text, logfmt, YAML, TOML, and Mace. Files open eagerly, `flush()` and `close()` are explicit lifecycle operations, and `FileRotation` supports size, time, and combined rotation policies. Parent directories are not created, and same-path concurrent loggers are unsupported.

### SilentLogger

`SilentLogger` accepts, validates, and snapshots events without producing output. It is useful as a null object in tests or optional logging configuration.

```dart
final log = SilentLogger();
log.info('validated but not written');
```

## Composition and custom output

`CompositeLogger` fans out to child loggers in order:

```dart
final log = CompositeLogger([
  TerminalLogger.singleLine(),
  FileLogger('logs/app.jsonl'),
]);
```

`AsyncLogger` moves delivery off the logging call path through a bounded queue:

```dart
final log = AsyncLogger(
  FileLogger('logs/app.jsonl'),
  capacity: 1024,
);

log.info('accepted quickly');
await log.close();
```

`CallbackLogger` delivers immutable structured `Record` values to application code:

```dart
final log = CallbackLogger((record) {
  // Send the record to a custom destination.
});
```

For deeper customization, extend the controlled-inheritance `Logger` base type and implement `log` and `withAttrs`.

## Records, levels, and attrs

A `Record` is immutable structured domain data: level, message, timestamp, normalized attrs, optional name, error, stack trace, caller, and isolate identity. It does not carry terminal rendering kind; rendering kind is `TerminalLogger` configuration.

Attrs are string-keyed closed-set values: strings, numbers, booleans, dates, durations, URIs, null, and nested maps or iterables over those values. `null` is an explicit structured value, not removal. Attr precedence is:

```text
zone attrs < earlier persistent attrs < later withAttrs attrs < call-site attrs
```

`withAttrs` returns an immutable derived logger while preserving implementation, destination, format, routing, rotation, and delivery configuration.

`Level` values are ordered numerically. `success` shares `info`'s numeric severity but remains a distinct level identity. Custom levels can be emitted through generic `log`:

```dart
log.log(const Level.custom(2, 'NOTICE'), 'custom severity');
```

## Advanced serialization

The primary import intentionally excludes pipeline assembly machinery. Advanced record serialization utilities are available separately:

```dart
import 'package:logsmith/serialization.dart';

final serializer = JsonRecordSerializer();
final frame = serializer.encode(record);
```

Serializers cover JSON, logfmt, plain text, YAML, TOML, and Mace event frames. They operate on public v2 `Record` values and do not expose handlers, sinks, stream policies, probes, or delivery machinery.

## Themes

The advanced theme system remains public for terminal customization: `Theme`, `Themes`, `ThemePair`, `ThemeVariant`, `BorderTheme`, `Style`, `Color`, and related construction types. Bundled themes include paired dark/light variants, with Catppuccin Mocha and Latte as the default family.

```dart
final log = TerminalLogger.singleLine(
  theme: Themes.catppuccinLatte,
  themeMode: TerminalThemeMode.static,
);
```

## Examples and verification

Run the executable API tour from a source checkout:

```sh
dart run example/logsmith_example.dart
```

For focused, runnable examples of every logger implementation, see [`example/README.md`](example/README.md).

Repository checks:

```sh
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze
dart test
```

Domain work has house rules: read [`AGENTS.md`](AGENTS.md) and [`.devin/agents/domain.md`](.devin/agents/domain.md) first, use the canonical terms from [`GLOSSARY.md`](GLOSSARY.md), and manage local tickets through [`.devin/agents/issue-tracker.md`](.devin/agents/issue-tracker.md). `.scratch/` is a preserved planning and research archive rather than current user guidance.

## License

BSD 3-Clause. See [`LICENSE`](LICENSE).
