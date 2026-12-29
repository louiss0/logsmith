# logsmith

<p align="center">
  <img src="assets/brand/logsmith-brand-1024x1024.png" alt="logsmith structured logging artwork" width="512">
</p>

logsmith is a pure-Dart structured-logging library for command-line, server, and portable Dart applications. It helps application developers keep useful event data separate from message text, then send each event to people at a terminal, machine consumers, files, caller-supplied text sinks, or more than one destination. The examples below show the main logger workflows directly.

[![CI](https://img.shields.io/github/actions/workflow/status/louiss0/logsmith/ci.yml?branch=main)](https://github.com/louiss0/logsmith/actions/workflows/ci.yml) [![License: BSD-3-Clause](https://img.shields.io/badge/license-BSD--3--Clause-blue.svg)](https://github.com/louiss0/logsmith/blob/main/LICENSE)

## Documentation

- [Terminal logging](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/terminal.md)
- [Machine-readable logging](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/machine.md)
- [File logging](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/file.md)
- [Portable sink output](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/sink.md)
- [Timers](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/timers.md)
- [Structural attr grouping](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/grouping.md)
- [Visual scopes](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/scopes.md)
- [Composition and custom loggers](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/composition-custom.md)
- [Runtime control](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/runtime-control.md)
- [Environment capture](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/environment-capture.md)
- [Platform support and portable imports](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/platform.md)
- [Testing with record capture and deterministic time](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/testing.md)
- [Migrating from v2 to v3](https://github.com/louiss0/logsmith/blob/main/docs/migration-v2-to-v3.md)
- [Migrating from v1 to v2](https://github.com/louiss0/logsmith/blob/main/docs/migration-v1-to-v2.md)
- [Examples and integration recipes](https://github.com/louiss0/logsmith/blob/main/example/README.md)

## What's new in v3

logsmith 3.0.0 adds runtime control, structural attr grouping, visual operational scopes, named and scoped operation timers, deterministic time sources, portable sink output, scoped environment capture, a portable core entrypoint, and compile-checked integration recipes. Most v2 application code remains source-compatible; the major version is required because nested attr collisions now deep-merge instead of replacing the whole map. The v1 pipeline API is not restored. See [Migrating from v2 to v3](https://github.com/louiss0/logsmith/blob/main/docs/migration-v2-to-v3.md).

```dart
import 'package:logsmith/logsmith_core.dart';

void main() {
  final records = <Record>[];
  final controller = RuntimeController()..minimumLevel = Level.info;
  final log = ControlledLogger(
    CallbackLogger(records.add, name: 'checkout'),
    controller: controller,
  );

  final order = log.withGroup('order').withAttrs({'order_id': 'ord-7341'});
  order.info('accepted', attrs: {'total': 42.50});
}
```

## How it works

A logger turns a call into a structured **Record** containing a level, message, timestamp, attributes, and optional diagnostic data such as an error and stack trace. Choose a logger for the destination; the logger handles event construction, formatting, routing, and delivery. Application code can depend on the shared `Logger` type instead of an output pipeline.

`withAttrs` returns a derived logger with persistent attributes. It does not mutate the original logger, and attributes passed at the call site override persistent values with the same key. Attribute values can be strings, numbers, booleans, dates, durations, URIs, nulls, and nested maps or iterables.

Every attr layer uses the same deep recursive merge rules: when both sides of a collision are maps they merge recursively, while scalar values and explicit nulls replace earlier values and a mixed map/non-map collision keeps the later value. Explicit null remains distinct from absence. In v2, a colliding nested map replaced the earlier map wholesale; see the [v2-to-v3 migration guide](https://github.com/louiss0/logsmith/blob/main/docs/migration-v2-to-v3.md) for the exact behavior change.

## Portable core and native superset

logsmith exposes separate entrypoints for platform-independent logging and native destinations:

- `package:logsmith/logsmith_core.dart` — the portable core: `Logger`, `Record`, `Level`, `IsolateIdentity` data, the composition adapters (`CompositeLogger`, `AsyncLogger`, `CallbackLogger`, `SilentLogger`), `RuntimeController` with `ControlledLogger` and `RepeatCoalescingPolicy`, `GroupedLogger` with `withGroup` and `groupAttrs`, `ScopeLogger` with visual scope operations, `SinkLogger`, `TimerLogger` with named timers and scoped operations, `TimeSource` with `SystemTimeSource`/`ManualTimeSource`, `PrintCapture`, and the abstract `RecordSerializer` seam. Import this when application code does not need native destinations.
- `package:logsmith/logsmith.dart` — the native-oriented superset: the portable core (including the abstract `RecordSerializer` seam) plus `TerminalLogger`, `MachineLogger`, `FileLogger`, `StdioCapture`, `EnvironmentCapture`, and terminal themes and capability types. Existing native applications keep this import unchanged.
- `package:logsmith/serialization.dart` — portable concrete serializers (JSON, logfmt, plain text, YAML, TOML, Mace) and the machine-schema conversion.

```dart
import 'package:logsmith/logsmith_core.dart';

void main() {
  final log = CallbackLogger((record) {
    // Handle the immutable Record.
  }, name: 'portable');

  log.info('portable event', attrs: {'ok': true});
}
```

`IsolateIdentity` is portable immutable data. Capturing the current isolate remains a native capability: `IsolateIdentity.capture()` keeps native VM behavior and throws `UnsupportedError` on platforms without isolate support. Adapter fallback diagnostics write to native stderr where available and fall back to portable `print` otherwise.

The portable core and record serialization have a browser behavior suite under `browser_test/`. Those tests passed locally in Microsoft Edge (Chromium) on Windows under both `dart2js` and `dart2wasm`. The required support matrix — Chrome on Ubuntu with Dart `3.13.2` and `stable` under both `dart2js` and `dart2wasm` — is configured in `.github/workflows/ci.yml` but has not been executed in this environment, so the narrow `web-compatible` support claim for `package:logsmith/logsmith_core.dart` and `package:logsmith/serialization.dart` is pending that matrix and is not asserted as already established. Native destinations (`TerminalLogger`, `MachineLogger`, `FileLogger`, `StdioCapture`, `EnvironmentCapture`) remain native-only and are absent from the portable core. This is not a Node support claim, a full-package browser-support claim, or a browser-console destination claim, and integration recipes remain VM-tested only. See [Platform support and portable imports](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/platform.md).

## Environment capture

Environment bridging converts foreign output inside an explicitly scoped dynamic region into ordinary records. `PrintCapture` captures Dart `print` output and is portable. `StdioCapture` captures native `dart:io` `stdout`/`stderr` writes, and `EnvironmentCapture` composes both in one scope; both are native-only and exported only from `package:logsmith/logsmith.dart`. Redirection is the default; `tee: true` forwards raw output after conversion. Capture is per-isolate, nested scopes are lexical innermost-wins, and capture-emission output is recursion-protected. Print capture covers Dart `print` only and does not intercept browser `console.*` calls. See [Environment capture](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/environment-capture.md).

```dart
import 'dart:io';
import 'package:logsmith/logsmith.dart';

void main() {
  final log = TerminalLogger.singleLine(name: 'legacy');

  EnvironmentCapture.run(log, () {
    print('legacy print');
    stdout.writeln('legacy stdout');
    stderr.writeln('legacy stderr');
  });
}
```

## Terminal logging

Use `TerminalLogger` for human-readable text. Pick single-line, multiline, or boxed rendering at construction; terminal capability affects styling, not the output format.

```dart
import 'package:logsmith/logsmith.dart';

void main() {
  final log = TerminalLogger.singleLine(name: 'checkout');
  final request = log.withAttrs({'request_id': 'req-42'});

  request.info('request started', attrs: {'route': '/orders'});
  request.success(
    'order accepted',
    attrs: {'order_id': 'ord-7341', 'total': 42.50},
  );

  TerminalLogger.multiline(name: 'worker').warning(
    'upstream timed out\nretrying with a backoff',
    attrs: {'attempt': 2, 'delay': const Duration(milliseconds: 250)},
  );

  TerminalLogger.boxed(name: 'release').info('deployment complete');
}
```

Terminal color can be automatic, forced, or disabled. Passive theme selection is the default; opt into active background detection when desired:

```dart
final plain = TerminalLogger.singleLine(
  colorMode: TerminalColorMode.never,
);
final adaptive = TerminalLogger.singleLine(
  themeMode: TerminalThemeMode.adaptive,
);
```

## Machine-readable logging

Use `MachineLogger` when output is consumed by a program, CI job, or pipe. It writes compact JSON Lines by default. Select logfmt explicitly when that format is more convenient; terminal detection never changes the chosen format.

```dart
final json = MachineLogger(name: 'audit');
json.info('user signed in', attrs: {
  'user_id': 42,
  'source': 'oauth',
});

final logfmt = MachineLogger.logfmt(name: 'audit');
logfmt.warning('login requires review', attrs: {
  'user_id': 42,
  'reason': 'new device',
});
```

Warnings and more severe levels go to stderr by default. Pass `stderrThreshold: null` to keep all records on stdout. A non-null `jsonIndent` produces pretty, multiline JSON values rather than JSON Lines.

## File logging

`FileLogger` writes complete event frames. It supports JSON, text, logfmt, YAML, TOML, and Mace output, plus optional size- or time-based rotation. Create the parent directory before opening the logger, and close it when finished.

```dart
import 'dart:io';
import 'package:logsmith/logsmith.dart';

Future<void> main() async {
  Directory('logs').createSync(recursive: true);

  final log = FileLogger(
    'logs/app.jsonl',
    rotation: FileRotation.size(maxBytes: 1024 * 1024, maxFiles: 5),
    flushOn: Level.error,
  );

  log.info('import started', attrs: {'job_id': 'job-18'});
  log.error('import failed', attrs: {'row': 27});
  await log.flush(); // Wait for a durability boundary.
  await log.close();
}
```

The default file format is compact JSON Lines. Other formats are explicit constructors, for example `FileLogger.text('logs/app.log')` or `FileLogger.yaml('logs/events.yaml')`. Calls to `close()` are idempotent; logging after close throws `StateError`.

## Portable sink output

Use `SinkLogger` when application code supplies its own text sinks. It writes one complete serialized frame per record, routes warning and more severe records to an error sink by default, and defaults to compact newline-terminated JSON.

```dart
import 'package:logsmith/logsmith_core.dart';

void main() {
  final primary = StringBuffer();
  final errors = StringBuffer();
  final log = SinkLogger(primary, errorSink: errors, name: 'audit');

  log.info('request started', attrs: {'request_id': 'req-42'});
  log.warning('request slowed', attrs: {'duration_ms': 1200});
}
```

Pass `errorThreshold: null` to route everything to the primary sink, or supply any `RecordSerializer` to replace the default JSON framing. Serialization and sink write failures are contained and reported through `onError` or the portable fallback diagnostic path. Severity-aware sink routing is an abstract text-output boundary and does not imply stdout, stderr, files, or browser console methods. See [Portable sink output](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/sink.md).

## Timers

`TimerLogger` wraps any logger with named timer measurement and scoped operation timers. Lifecycle records carry `logsmith.timer` identity, outcome, and typed duration, and ending or cancelling computes the duration before delivery so asynchronous delivery cannot change it.

```dart
import 'package:logsmith/logsmith_core.dart';

void main() {
  final log = TimerLogger(CallbackLogger((record) {
    // Handle ordinary and timer lifecycle records.
  }, name: 'checkout'));

  final handle = log.startTimer('load', attrs: {'route': '/orders'});
  handle.end(attrs: {'rows': 3});

  final rows = log.time('parse', (measure) {
    return measure.time('decode', (_) => 3);
  });

  log.startTimer('sync');
  log.cancelTimer('sync', attrs: {'reason': 'superseded'});
}
```

Inject `ManualTimeSource` for deterministic tests; `SystemTimeSource` is the default. Terminal text renders durations compactly (`842µs`, `12.5ms`, `1.4s`, `2m 3s`), while structured formats keep integer microseconds. Timer capability is not part of the base `Logger` interface; timer operations on a pipeline without a `TimerLogger` throw a documented `StateError`. See [Timers](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/timers.md).

## Structural attr grouping

`withGroup` derives a namespace-context logger that places future persistent and call-site attrs inside an ordinary nested map. `groupAttrs` is the one-shot helper for a single event. Grouped attrs deep-merge like every other attr layer and carry no hidden group metadata.

```dart
import 'package:logsmith/logsmith_core.dart';

void main() {
  final log = CallbackLogger((record) {
    // record.attrs: {'db': {'rows': 3}}
  }, name: 'checkout');

  final db = log.withGroup('db');
  db.info('query complete', attrs: {'rows': 3});

  log.info('one-shot', attrs: groupAttrs('db', {'rows': 3}));

  final timedDb = TimerLogger(log).withGroup('db');
  timedDb.startTimer('query', attrs: {'route': '/orders'}).end();
}
```

Structured formats preserve the nesting; text and logfmt keep their dotted-key flattening. The `logsmith` namespace is reserved for system structure such as `logsmith.timer` and `logsmith.scope`, so grouping never nests or overwrites top-level `logsmith` payloads. See [Structural attr grouping](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/grouping.md).

## Visual scopes

Visual scopes represent named operational lifetimes through explicit `ScopeLogger` objects. Records carry stable membership identity under `logsmith.scope` (`id`, `parent_id`, `path`, `depth`), lifecycle records add `phase`, `outcome`, and typed `duration`, and terminal output renders breadcrumbs, depth indentation, and explicit begin/end markers without false tree-contiguity connectors.

```dart
import 'package:logsmith/logsmith_core.dart';

void main() {
  final log = CallbackLogger((record) {
    // record.attrs carries logsmith.scope identity and lifecycle facts.
  }, name: 'checkout');

  final scope = log.startScope('checkout', attrs: {'order_id': 'ord-1'});
  scope.info('payment started');
  scope.end(attrs: {'rows': 3});

  log.scope('import', (scope) {
    scope.info('reading rows');
  });
}
```

Scopes are explicit: there is no hidden zone or global propagation, logging through the parent logger does not join a child scope, and nested scopes created from a `ScopeLogger` carry `parent_id`, ordered `path`, and one-based `depth`. Manual scopes end only through explicit `end` or `cancel` with first-terminal-wins behavior; lexical `scope`/`scopeAsync` forms end in finally-like boundaries, record failures with error/stack metadata, and rethrow or complete unchanged. There is no timeout, hidden close, garbage-collection finalization, or cancellation of application work. When the pipeline is timer-capable, scopes delegate timer operations and share the timer family's time source. See [Visual scopes](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/scopes.md).

## Combining and adapting loggers

Use `CompositeLogger` to send the same event to multiple destinations. It forwards to children in order and closes lifecycle-aware children when closed.

```dart
final log = CompositeLogger([
  TerminalLogger.singleLine(name: 'checkout'),
  FileLogger('logs/checkout.jsonl', name: 'checkout'),
]);

log.withAttrs({'request_id': 'req-42'}).success(
  'payment captured',
  attrs: {'order_id': 'ord-7341'},
);

await log.close();
```

Other adapters cover common needs:

```dart
final quiet = SilentLogger(); // Accept and validate, but write nothing.
quiet.info('disabled by application configuration');

final async = AsyncLogger(FileLogger('logs/background.jsonl'));
async.info('accepted into the delivery queue');
await async.close(); // Drain, then close the inner logger.

final records = <Record>[];
final callback = CallbackLogger(records.add);
callback.warning('captured for application-specific handling');
```

`CallbackLogger` is a simple seam when application code needs the immutable Record. Extend the `Logger` base class only when the behavior itself must change, such as a custom destination or consumer. Generic filtering belongs to runtime control rather than a handwritten minimum-level logger. See [Composition and custom loggers](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/composition-custom.md).

## Runtime control

`RuntimeController` plus `ControlledLogger` provide explicit runtime control without a hidden global control plane. Defaults suppress nothing; change state when application configuration or an operational switch demands it:

```dart
final controller = RuntimeController();
final log = ControlledLogger(destination, controller: controller);

log.info('delivered by default');

controller.minimumLevel = Level.warning;
log.info('filtered by the numeric minimum level');

controller.pause();
log.error('held in the bounded replay buffer');
controller.resume(); // Replays buffered records in order.

await log.close();
```

Filtering is inclusive and numeric, `enabled = false` suppresses every event including fatal, and paused events are validated and snapshotted into a bounded buffer (default 1024, oldest-drop overflow) whose records are re-evaluated at replay time and delivered with replay-time timestamps. `controller.counters` exposes immutable `filtered`, `replayDropped`, `replayed`, and `coalesced` snapshots, and optional `onFiltered`, `onReplayDropped`, `onReplayed`, and `onCoalesced` hooks observe individual decisions with failures contained. `withAttrs` derivatives share the same controller, replay state, and repeat-burst state, while independent compositions can use independent controllers.

Repeat coalescing is configured through `controller.repeatPolicy` with a `RepeatCoalescingPolicy` and is disabled by default; it suppresses consecutive repeats beyond a pass-through allowance within a sliding inactivity window and emits one structured `logsmith.repeat` summary when each burst ends. Distinct events are never rate-limited. See [Runtime control](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/runtime-control.md).

## Custom levels

Application-defined severities use `Level.custom(value, name)`, application constants, and extension methods. They order numerically with the built-in levels, participate in runtime filtering, and keep their name and numeric value in structured output.

```dart
import 'package:logsmith/logsmith_core.dart';

const noticeLevel = Level.custom(2, 'NOTICE');

extension CustomLevels on Logger {
  void notice(String message, {Map<String, Object?> attrs = const {}}) {
    log(noticeLevel, message, attrs: attrs);
  }
}
```

Custom levels are severities, not tags or categories. There is no mutable log-type registry. See `example/custom_levels.dart`.

## Testing

logsmith has no public mock type and no `testing.dart` utility. Tests use `CallbackLogger` for immutable `Record` capture, `SilentLogger` for validation without output, handwritten controlled-inheritance fakes when a custom destination is needed, and `ManualTimeSource` for deterministic timer durations and repeat-coalescing windows. See [Testing with record capture and deterministic time](https://github.com/louiss0/logsmith/blob/main/docs/use-cases/testing.md) and `example/testing_records.dart`.

## Integration recipes

Compile-checked, copyable integration recipes live under [`example/recipes/`](https://github.com/louiss0/logsmith/blob/main/example/recipes/README.md) as separate recipe packages, not published integration packages. Core logsmith keeps no integration-specific runtime dependencies. [`example/README.md`](https://github.com/louiss0/logsmith/blob/main/example/README.md#integration-recipes) is the canonical recipe documentation surface.

| Family | Dependency evidence | Recipe package |
| --- | --- | --- |
| HTTP client (`package:http`) | exact `http: 1.7.0` | [`recipes/http/`](https://github.com/louiss0/logsmith/blob/main/example/recipes/http/README.md) |
| Dio | exact `dio: 5.11.1` | [`recipes/dio/`](https://github.com/louiss0/logsmith/blob/main/example/recipes/dio/README.md) |
| Bloc | exact `bloc: 9.2.2` | [`recipes/bloc/`](https://github.com/louiss0/logsmith/blob/main/example/recipes/bloc/README.md) |
| Riverpod | exact `riverpod: 3.5.0` | [`recipes/riverpod/`](https://github.com/louiss0/logsmith/blob/main/example/recipes/riverpod/README.md) |
| Sentry | floating major lanes `sentry: ^9.30.2` and `sentry: ^10.10.0` resolved to `9.30.2` and `10.10.0` | [`recipes/sentry/`](https://github.com/louiss0/logsmith/blob/main/example/recipes/sentry/README.md) with `lanes/v9/` and `lanes/v10/` |

Normal metadata-only and debug payload-preview variants are distinct where specified. Recipe tests use controlled in-process fakes and make no external network calls. Version claims are evidence-bound to the resolved versions above, not broad compatibility promises. No recipe makes an end-to-end browser claim, and no live-network or live-Sentry-project validation is claimed.

Run all discovered recipe packages and lanes from the repository root:

```sh
dart run tool/run_recipe_lanes.dart
```

## Try the examples

The repository includes runnable examples for each logger, adapter, and v3 feature. From the repository root:

```sh
dart pub get
dart run example/terminal_logger.dart
dart run example/machine_logger.dart
dart run example/file_logger.dart
dart run example/runtime_controller.dart
dart run example/timers.dart
dart run example/visual_scopes.dart
dart run example/structural_groups.dart
dart run example/sink_logger.dart
dart run example/environment_capture.dart
dart run example/custom_levels.dart
dart run example/testing_records.dart
```

Compile-checked migration examples for the v2-to-v3 guide live under `example/migration/` (`deep_attr_merging.dart`, `runtime_control_filtering.dart`, `repeat_coalescing.dart`, `portable_imports.dart`, `environment_capture_replacement.dart`, `timer_scope_composition.dart`). See [Examples and integration recipes](https://github.com/louiss0/logsmith/blob/main/example/README.md) for the full inventory.

Run the project checks with:

```sh
dart analyze
dart test
dart run tool/run_recipe_lanes.dart
```

## License

BSD 3-Clause. See [LICENSE](LICENSE).
