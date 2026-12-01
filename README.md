# logsmith

`logsmith` is a pure-Dart structured-logging library for command-line and server programs. It closes the gap between logs a person reads in a terminal and logs a machine ingests: an application creates one immutable `Record`, then decides — per handler — whether that record becomes themed terminal text, JSON, YAML, TOML, Mace, or logfmt, and whether it goes to stdout, stderr, a file, or a custom sink. It is for Dart developers who want readable CLI output without giving up structured, testable event streams, and for maintainers who need that behavior documented rather than guessed. This repository treats documentation as part of the product: [`GLOSSARY.md`](GLOSSARY.md) fixes the vocabulary, the doc comments in [`lib/src/`](lib/src/) explain each seam, runnable examples show workflows, and golden files pin down exact output. This README is the map and the conceptual reference — it tells you what the pieces mean, how they connect, and which layer to read next.

[![version](https://img.shields.io/github/v/tag/louiss0/logsmith?label=version)](https://github.com/louiss0/logsmith/tags) [![CI](https://github.com/louiss0/logsmith/actions/workflows/ci.yml/badge.svg)](https://github.com/louiss0/logsmith/actions/workflows/ci.yml) [![License: BSD-3-Clause](https://img.shields.io/badge/license-BSD--3--Clause-blue.svg)](LICENSE)

## Reading this repository

The docs are layered on purpose. Start here, then follow the layer that answers your question:

| If you want to… | Read |
| --- | --- |
| Use the shipped API | [Quick start](#quick-start), [API reference](#api-reference), [`example/logsmith_example.dart`](example/logsmith_example.dart) |
| Understand the vocabulary — Record, Attr, Handler, StreamPolicy, Theme, Machine consumer | [`GLOSSARY.md`](GLOSSARY.md) |
| Understand color and machine-consumer behavior | [Configuration](#configuration), [`lib/src/color.dart`](lib/src/color.dart), [`lib/src/handler.dart`](lib/src/handler.dart) |
| See the exact strings each format emits | [`test/goldens/`](test/goldens/) and [`example/showcase/generated/`](example/showcase/generated/) |
| See what changed between releases | [`CHANGELOG.md`](CHANGELOG.md) |
| Work on the package | [Contributing](#contributing), [`AGENTS.md`](AGENTS.md), [`.devin/agents/`](.devin/agents/domain.md) |

The public surface is the set of exports in [`lib/logsmith.dart`](lib/logsmith.dart); when prose and code disagree, the code, its tests, and the goldens are authoritative. `.scratch/` is a preserved planning and research archive — useful for provenance, not current guidance.

## Concepts

The mental model is a pipeline with one value at its center.

- **Record** — a single immutable log event: level, message, timestamp, name, normalized attrs, error/stack trace, its `LoggerKind`, and optional metadata. `Record.copyWith` uses an internal sentinel, so omitting a nullable field preserves it while passing `null` explicitly clears it. The caller's `Zone.current` is captured on the record.
- **Attr** — a string-keyed entry over a closed serializable set: `String`, `num`, `bool`, `DateTime`, `Duration`, `Uri`, `null`, and `Iterable`/`Map` values over that set. There is no public attr wrapper; serialize custom objects before logging them. Nesting is expressed as map-valued data, not group machinery — `withAttrs` is the Dart spelling of persistent attrs.
- **Level** — an `int`-backed severity (`trace` −8 … `fatal` 12) used for routing and comparison. `success` shares `info`'s value but keeps a distinct identity and its own badge. `Level.custom` supports extra levels.
- **Logger kind** — chosen once at construction: `singleLine` escapes embedded newlines, `multiline` renders `  │ ` continuation indents, and `boxed` frames the entry with a heading. The kind travels on the Record, so formatters can react to it. The boxed frame is honored by `text` and `logfmt`; structured formats treat it like multiline so machine output stays frame-free.
- **Formatter** — the seam `String Function(Record)`. Anything with that shape works. `Emitter` is the facade that provides six formats; per-format encoder classes own the options. Structured formats share one value-tree walk that normalizes timestamps to UTC ISO 8601, durations to integer microseconds, and URIs to strings.
- **Handler** — the pluggable pipeline stage: a formatter, the set of logger kinds it supports, a `StreamPolicy`, a primary sink, and color/error hooks. A handler resolves each Record to exactly one sink; fan-out means multiple handlers on one Logger. Handler/Logger kind compatibility is checked when the Logger is constructed, not on the first log call.
- **StreamPolicy** — the stdout/stderr rule. By default records below `warning` go to the primary sink and `warning`-or-higher go to stderr; `always`, `byLevel`, and `custom` replace that rule. A `fatal` record is a routing and flushing event, not a process exit.
- **Sink** — any `StringSink`/`IOSink`; stdout and stderr are just defaults, which makes handlers testable with fakes. `RecordAwareSink` sees the Record after each write so a `FileSink` can flush on severity. `AsyncHandler` wraps a handler with a bounded, drop-oldest queue. Sink errors never propagate into application code; they are reported through `onSinkError` or a stderr fallback line.
- **Theme** — a typed bundle of ANSI `Style`s over fixed slots (level badge, timestamp, key, value, message, error sub-slots, border, caller, isolate). Themes ship as dark/light pairs; `BorderTheme` supplies the eight frame glyphs, heading placement, and weight hint for boxed output. Colors quantize down to the target's profile (truecolor → 256 → 16), so a theme never emits codes the terminal cannot render.
- **Output audience vs terminal capability** — who reads the output (a human at a terminal or a **Machine consumer** such as a CI job, pipe, daemon, or coding agent) is independent of whether the target can render ANSI. `ColorPolicy` combines both per sink, so a machine consumer behind a pseudo-terminal still receives unstyled output.

The lifecycle is therefore: configure a Logger and its handlers once → call a level method → one Record is built → each handler formats, styles, routes, and writes it → buffered sinks are flushed and closed at shutdown.

## Architecture

```
call site:  log.info(...)  /  top-level info(...)
                 │
                 ▼
  Logger(kind, name, persistent attrs, zone attrs, capture flags)
                 │  builds one immutable Record
                 ▼
  ┌────────────── fan-out: handlers[0..n] ──────────────┐
  │ Handler                                             │
  │  1. validate record.kind ∈ handler.kinds             │
  │  2. merge zone attrs (lowest precedence)             │
  │  3. format: String Function(Record)                  │
  │       text / json / yaml / toml / mace / logfmt      │
  │  4. resolve ColorPolicy for the target sink          │
  │       strip SGR when disabled; quantize colors       │
  │  5. StreamPolicy.resolve(record) → one sink          │
  │  6. sink.write(line); afterWrite(record)             │
  └─────────────────────────────────────────────────────┘
                 │
                 ▼
  stdout / stderr / FileSink / RotatingFileSink / AnsiSink / custom sink
```

Three behaviors sit around that flow:

- **Adaptive theming** — `Handler.adaptiveText` sends one OSC-11 background query, buffers initial records for a bounded window, then drains them with the resolved dark/light variant. Fatal records flush pending output and never wait for the probe.
- **Off-path delivery** — `AsyncHandler` enqueues records from the call path and drains them in a microtask, without spawning an isolate. A full queue drops the oldest record and reports the drop; `fatal` drains synchronously; `close()` drains and closes the inner sinks.
- **Verification** — [`test/golden_test.dart`](test/golden_test.dart) checks all six formats against all three kinds, parses YAML/TOML back, and [`test/mace_conformance_test.dart`](test/mace_conformance_test.dart) parses Mace back through the dev-only conformance oracle. The goldens are the output contract, not a snapshot of internals.

## Configuration

There is no config file: behavior is declared with const constructors and named parameters. [`pubspec.yaml`](pubspec.yaml) declares the SDK constraint (`^3.13.2`) and the single runtime dependency (`toml ^0.18.0`); the library is pure Dart with `dart:io` and no Flutter dependency.

| Where | Knobs | Effect |
| --- | --- | --- |
| `Logger.*` | `name`, `handlers`, `captureCaller`, `captureIsolate`, `zoneAttrs`, `withAttrs` | Kind is fixed at construction; capture flags are opt-in and off by default |
| `Handler` | `format`, `kinds`, `policy`, `sink`, `onSinkError`, `zoneAttrs`, `colorPolicy`, `colorEnvironment`, `machineConsumerEnvironmentKeys` | Formatter, supported kinds, routing, target, failure hook, and color detection |
| `Emitter.text` | `theme`, `maxValueLength` | Terminal styling and terminal-cell-aware truncation |
| `Emitter.json` | `indent` | `null` emits compact JSON |
| `Emitter.logfmt` | `theme` | Border frame styling for boxed records |
| `Emitter.yaml/toml/mace` | — | Kind-aware serialization from the shared value tree |
| `Handler.adaptiveText` | `pair`, `fallbackVariant`, `probeTimeout`, `bufferCapacity`, `probeTerminal` | OSC-11 variant selection and its buffering window |

Defaults worth knowing: primary sink `stdout`, error sink `stderr`, threshold `Level.warning`, default theme `catppuccin-mocha` with `catppuccin-latte` as its pair, adaptive probe timeout 50 ms with a 256-record buffer, `FileSink.flushOn: Level.error`, and `AsyncHandler` capacity 1024.

### Attr precedence

Zone-sourced attrs are lowest, persistent `withAttrs` come next, and call-site `attrs` win on key collisions. Handler-side `zoneAttrs` reads keys from the Record's captured zone before formatting and merges them at that same lowest precedence.

### Color policy and environment

Color is resolved independently for each output target. Precedence, as implemented in [`lib/src/color.dart`](lib/src/color.dart) and [`lib/src/handler.dart`](lib/src/handler.dart), is:

1. Programmatic `forceColor` (`colorPolicy` on a Handler, a zone override via `ColorPolicy.run`, or an `AnsiSink` policy).
2. `NO_COLOR` with a non-empty value, or `CLICOLOR=0`.
3. Environment force variables `FORCE_COLOR` / `CLICOLOR_FORCE` with active values.
4. Automatic detection: the sink's terminal/ANSI state, `TERM=dumb`, `COLORTERM` and 256-color hints for the color profile, and machine-consumer markers.

| Variable | Role |
| --- | --- |
| `NO_COLOR`, `CLICOLOR=0` | Disable styling |
| `FORCE_COLOR`, `CLICOLOR_FORCE` | Enable styling unless `NO_COLOR`/`CLICOLOR=0` wins |
| `COLORTERM`, `TERM` | Color profile (truecolor / 256 / 16) and `TERM=dumb` fallback |
| `COLORFGBG` | Dark/light hint when the OSC-11 probe does not answer |
| `AI_AGENT`, `AGENT`, vendor markers | Identify a Machine consumer even when a pseudo-terminal is present; the default key set lives in [`lib/src/color.dart`](lib/src/color.dart) and can be extended with `machineConsumerEnvironmentKeys` |

Disabling color removes SGR styling only — OSC hyperlinks and other non-styling sequences survive. `AnsiSink` with a disabled policy is the explicit boundary that strips every ANSI/OSC sequence. Detection never changes the log format: JSON and logfmt remain explicit choices made by the formatter.

```dart
const emitter = Emitter();

// Deterministic output for tests, snapshots, or agent runs.
final plain = Handler(
  format: emitter.json,
  colorPolicy: const ColorPolicy(forceColor: false),
);

// Scoped override without touching global state.
ColorPolicy.run(const ColorPolicy(forceColor: true), () {
  defaultLogger.info('styled preview');
});
```

## Quick start

Add the package (the supported SDK range is declared in [`pubspec.yaml`](pubspec.yaml)):

```sh
dart pub add logsmith
```

Then create a logger with a handler:

```dart
import 'package:logsmith/logsmith.dart';

void main() {
  const emitter = Emitter();
  final terminal = Handler(
    format: (record) => emitter.text(record),
  );

  final log = Logger.singleLine(name: 'billing', handlers: [terminal]);

  log.info(
    'invoice charged',
    attrs: {
      'invoice_id': 'inv-1024',
      'amount': 19.99,
      'currency': 'USD',
    },
  );

  log.withAttrs({'request_id': 'req-42'}).success('charge confirmed');
}
```

Top-level `info(…)`, `warning(…)`, and friends delegate to the swappable `defaultLogger` when you want `print()`-style convenience without configuring a Logger.

## API reference

Everything below is exported from [`lib/logsmith.dart`](lib/logsmith.dart). The API enables one thing above all: compose a record once, then attach any number of independent format-and-destination pipelines.

| Type | What it gives you |
| --- | --- |
| `Record`, `Level`, `LoggerKind` / `LoggerKinds`, `IsolateIdentity` | The event model, severity ordering, rendering kinds, and opt-in isolate metadata |
| `Logger`, `defaultLogger` + top-level level functions | `singleLine` / `multiline` / `boxed` constructors, `log`, `trace`…`fatal`, `withAttrs`, and a swappable global logger |
| `Handler`, `Handler.adaptiveText` | The pipeline stage; `handle`, `supports`, `sinks`, formatter and routing configuration |
| `Emitter`, `TextRecordEncoder`, `MaceRecordEncoder` | `text`, `json`, `yaml`, `toml`, `mace`, `logfmt` plus the typed encoders behind them |
| `StreamPolicy` | `level(threshold:, errorSink:)`, `always(sink)`, `byLevel(map)`, `custom(resolve)`, `resolve(record, primary:)` |
| `Theme`, `ThemePair`, `ThemeVariant`, `Themes`, `BorderTheme`, `Style`, `Color`, `ColorProfile` | 50 bundled themes, dark/light pairing, 25 border sets, slot inheritance, and color quantization; `Themes.byName`, `Themes.pairFor`, `Themes.defaultPair` |
| `ColorPolicy`, `AnsiSink`, `TerminalCapabilities`, `stripAnsi`, `stripAnsiStyling` | Per-target color detection, zone-scoped overrides, and ANSI/OSC stripping |
| `FileSink`, `RotatingFileSink`, `AsyncHandler`, `closeSink`, `RecordAwareSink` | Buffered and rotating files, record-aware flushing, bounded off-path delivery, and shutdown cleanup |

## Examples

### One record, several formats

Emitters can render a Record directly, without a Logger or Handler — useful for checking output before wiring a pipeline:

```dart
const emitter = Emitter();
final record = Record(
  time: DateTime.utc(2026, 2, 3, 4, 5, 6),
  level: Level.success,
  name: 'billing',
  message: 'charged\nreceipt ready',
  kind: LoggerKind.singleLine,
  attrs: {
    'amount': 19.99,
    'tags': ['api', 'priority'],
  },
);

stdout.writeln(emitter.json(record));
stdout.writeln(emitter.logfmt(record));
```

produces:

```text
{"level":"SUCCESS","time":"2026-02-03T04:05:06.000Z","message":"charged\nreceipt ready","name":"billing","attrs":{"amount":19.99,"tags":["api","priority"]}}
level=SUCCESS time=2026-02-03T04:05:06.000Z message="charged\nreceipt ready" name=billing attrs.amount=19.99 attrs.tags="[\"api\",\"priority\"]"
```

Structured formats preserve nested attrs; `text` and `logfmt` dot-flatten them. Boxed records get a border frame in `text` and `logfmt`, while structured formats stay frame-free. Each `mace` entry is one complete Mace document, so a log stream is an application-level "Mace-lines" framing rather than one concatenable document. The exact ANSI-stripped strings for every format × kind pair are in [`test/goldens/`](test/goldens/).

### Browse everything

In a source checkout:

```sh
dart run example/logsmith_example.dart          # API tour: kinds, formats, file output
dart run example/showcase.dart                 # regenerate example/showcase/generated/
dart run example/view_showcase.dart            # browse all sections
dart run example/view_showcase.dart borders    # or just one: json|toml|yaml|mace|borders|kinds|levels|errors
```

The generated examples are committed, so browsing works immediately; `showcase.dart` only needs to be rerun when [`example/showcase/generate.dart`](example/showcase/generate.dart) changes. `view_showcase.dart --help` lists its options.

## Recipes

### Keep the terminal readable while writing machine-readable JSONL

Two handlers on one Logger produce two audiences from the same Record. `StreamPolicy.always` keeps even warnings and errors in the file instead of letting the default level rule send them to stderr:

```dart
import 'dart:io';

import 'package:logsmith/logsmith.dart';

Future<void> main() async {
  const emitter = Emitter();
  await Directory('logs').create(recursive: true);
  final file = FileSink('logs/app.log', flushOn: Level.error);
  final fileHandler = Handler(
    format: emitter.json,
    policy: StreamPolicy.always(file),
    sink: file,
  );
  final terminalHandler = Handler(format: (r) => emitter.text(r));

  final log = Logger.multiline(
    name: 'worker',
    handlers: [terminalHandler, fileHandler],
  );

  log.warning('retrying upstream', attrs: {'attempt': 2});
  log.error('upstream failed', error: StateError('connection reset'));

  await file.close();
}
```

### Choose a theme without probing stdin

`Handler.adaptiveText` reads stdin briefly and may switch the terminal out of line/echo mode to receive the OSC-11 reply. It is skipped for non-terminal, color-disabled, and detected machine-consumer output; `COLORFGBG` is the fallback hint and fatal records are never delayed. An application with its own interactive input loop can select explicitly instead:

```dart
final theme = Themes.defaultPair.forVariant(ThemeVariant.dark);
final terminal = Handler(format: (r) => const Emitter().text(r, theme: theme));
```

Alternatively keep adaptation but disable the query with `Handler.adaptiveText(probeTerminal: false, …)`.

### Keep long values readable on screen but complete in files

Truncation is terminal-only and measured in terminal cells, including the ellipsis marker. Structured formats always retain complete values:

```dart
final terminal = Handler(
  format: (record) => emitter.text(record, maxValueLength: 120),
);
```

Isolate identity is likewise opt-in. When enabled, terminal output renders a compact identity through the theme's `isolate` slot, and structured formats receive an `isolate` object with a stable process-local numeric token plus the VM service ID and debug name when available:

```dart
final log = Logger.singleLine(handlers: [terminal], captureIsolate: true);
```

### Carry request context without threading it through every call

Persistent attrs and zone-sourced attrs keep call sites short. Zone keys are read lazily from the Record's captured zone:

```dart
import 'dart:async';

final requestKey = Object();
final log = Logger.singleLine(
  name: 'api',
  handlers: [terminal],
  zoneAttrs: {'request_id': requestKey},
).withAttrs({'service': 'billing'});

runZoned(
  () => log.info('request handled'),
  zoneValues: {requestKey: 'req-42'},
);
```

### Bound logging latency on a hot path

`AsyncHandler` drains queued records off the call path. It drops the oldest record when the queue is full (reporting the drop through `onSinkError`), drains synchronously on `fatal`, and flushes and closes the inner sinks when awaited before process exit:

```dart
final async = AsyncHandler(fileHandler, capacity: 1024);
final log = Logger.singleLine(handlers: [async.handler]);

// Before process exit:
await async.close();
```

`RotatingFileSink(path, maxBytes:, maxFiles:)` substitutes size-based rotation for the plain `FileSink`.

## FAQ

**Does color detection change my format?** No. It only decides whether SGR styling survives; the handler's formatter chooses the format. Use `Emitter.json` or `Emitter.logfmt` explicitly for machine consumers. `AnsiSink` is the separate boundary for completely plain output.

**Why did my boxed frame disappear in JSON?** `boxed` is honored by `text` and `logfmt`. Structured formats treat it as multiline (block scalars / multiline strings) so machine output never contains terminal frames.

**Why are the first records delayed?** `Handler.adaptiveText` buffers records while it waits up to 50 ms for the OSC-11 reply. Fatal records bypass the wait. Explicit variant selection, `probeTerminal: false`, or constructing the handler before your input loop removes the delay.

**Is `success` a separate severity?** It shares `info`'s numeric value (0), so it compares like info, but it has a distinct identity and its own badge and glyph.

**How do I nest attributes?** Put maps and lists directly in `attrs`. There is no `withGroup`; structured formats nest, while `text` and `logfmt` dot-flatten keys.

**Can I use Flutter, network sinks, or a custom format?** The shipped package is pure Dart over `dart:io` with no Flutter dependency. Any `StringSink` can be a target, and any `String Function(Record)` can be a formatter, so custom targets and formats wire in at the Handler seam.

## Troubleshooting

| Symptom | Likely cause | Resolution |
| --- | --- | --- |
| `ArgumentError: handler does not support this logger kind` when constructing a Logger | The handler's `kinds` set excludes the Logger's kind; this is the deliberate fail-fast wiring check | Pass `kinds: LoggerKinds.all` or a set containing the kind, or use a formatter that supports it |
| No colors in CI, an agent harness, or a redirected stream | `NO_COLOR`, `CLICOLOR=0`, `TERM=dumb`, a non-terminal sink, or a machine-consumer marker disabled styling | Keep the explicit structured format; for demos set `ColorPolicy(forceColor: true)` or `ColorPolicy.run` |
| Escape sequences still present in a file | Disabled color strips SGR only; hyperlinks and other OSC sequences remain | Wrap the sink in `AnsiSink` with a disabled policy for full ANSI/OSC stripping |
| A log file is empty or missing the last lines | `FileSink` buffers writes | `await file.close()` or `await async.close()` before exit; `flushOn` flushes at error-and-above |
| Warnings and errors never reach the file handler | Default `StreamPolicy.level()` routes `warning`+ to stderr | Use `StreamPolicy.always(file)` for that handler |
| Startup pauses or keystrokes are consumed | `Handler.adaptiveText` briefly owns stdin and may toggle line/echo mode | Select a variant explicitly, set `probeTerminal: false`, or construct the handler before starting your input loop |
| `ArgumentError: not in the closed serializable set` | A custom object was passed as an attr value | Serialize it (for example `toJson()`) before logging |
| Records missing under heavy load | `AsyncHandler` drops the oldest record when its bounded queue fills | Raise `capacity`, speed up the inner sink, or handle drops through `onSinkError`; fatal records drain synchronously |
| A multi-line Mace stream will not parse as one document | Mace is one record per document | Parse each line separately; `test/mace_conformance_test.dart` demonstrates parse-back |

## Contributing

The checks in [`.github/workflows/ci.yml`](.github/workflows/ci.yml) run across three operating systems and two Dart SDK versions:

```sh
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze
dart test
dart pub publish --dry-run
```

When output behavior changes, update [`test/goldens/`](test/goldens/) (`UPDATE_GOLDENS=1 dart test test/golden_test.dart`) and review the diff; generated showcase examples come from [`example/showcase/generate.dart`](example/showcase/generate.dart), so edit the generator rather than its output.

Domain work has house rules: read [`AGENTS.md`](AGENTS.md) and [`.devin/agents/domain.md`](.devin/agents/domain.md) first, use the canonical terms from [`GLOSSARY.md`](GLOSSARY.md), and keep new terms there rather than inventing synonyms. Tickets are local Markdown files managed through [`.devin/agents/issue-tracker.md`](.devin/agents/issue-tracker.md). `.scratch/` holds resolved planning tickets and research notes; it is kept intact as history, so its superseded implementation notes should not be copied into current docs.

## License

BSD 3-Clause. See [`LICENSE`](LICENSE).
