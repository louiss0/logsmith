# Sentry recipe

This directory is a copyable, compile-checked integration recipe for forwarding
logsmith records into Sentry. It is an example-private recipe, not a published
integration package and not core logsmith API.

Dependency evidence uses floating major lanes:

| Package | Lane constraint | Resolved in this verification |
| --- | --- | --- |
| `logsmith_recipe_sentry` | `sentry: '>=9.30.2 <11.0.0'` | source package |
| `lanes/v9` | `sentry: ^9.30.2` | `sentry 9.30.2` |
| `lanes/v10` | `sentry: ^10.10.0` | `sentry 10.10.0` |

One shared recipe source compiles and passes the same controlled fake-sink
behavior tests in both lanes on the VM without network access. The lane
constraints are floating tips; this is evidence for the resolved versions
printed by `tool/run_recipe_lanes.dart`, not a claim about every historical v9
or v10 minor. No browser-support claim is made.

## Layout

```text
example/recipes/sentry/
  pubspec.yaml                       # broad recipe package, no own lib test lane
  analysis_options.yaml              # self-contained recipe package analysis
  lib/
    logsmith_recipe_sentry.dart      # barrel export
    sentry_recipe.dart               # copyable factory, config, sinks, conversion
  lanes/
    v9/
      pubspec.yaml                   # sentry: ^9.30.2 + recipe by path
      test/sentry_recipe_test.dart   # controlled fake-sink behavior tests
    v10/
      pubspec.yaml                   # sentry: ^10.10.0 + recipe by path
      test/sentry_recipe_test.dart   # same controlled fake-sink behavior tests
```

Copy `lib/sentry_recipe.dart` (and the barrel if convenient) into an
application and depend on released `logsmith` and `sentry` there. The recipe
imports only `dart:convert`, `package:logsmith/logsmith_core.dart`, and
`package:sentry/sentry.dart`; it avoids `dart:io` and adds no canonical Sentry
`Integration` glue.

## Application-owned initialization and lifecycle

The application owns `Sentry.init`, `Sentry.close`, flushing, sampling, and all
Sentry options. The recipe never hiddenly initializes, closes, flushes, or
buffers telemetry. Records observed before Sentry initialization are dropped as
Sentry-side no-ops.

Sentry v10 initialization:

```dart
import 'package:logsmith/logsmith_core.dart';
import 'package:sentry/sentry.dart';

import 'sentry_recipe.dart';

await Sentry.init((options) {
  options.dsn = 'https://examplePublicKey@o0.ingest.sentry.io/0';
  // v10 always enables structured logs; filter them with options.beforeSendLog.
});

final log = createSentryLogger(name: 'checkout');
log.info('order accepted', attrs: {'order_id': 'ord-7341'});

// The application flushes and closes Sentry at shutdown.
await Sentry.close();
```

Sentry v9.30.2 initialization:

```dart
await Sentry.init((options) {
  options.dsn = 'https://examplePublicKey@o0.ingest.sentry.io/0';
  // sentry 9.30.2 still exposes enableLogs (default false). It only controls
  // automatic integration collection; records sent through Sentry.logger are
  // captured regardless in late v9. Setting it explicitly is harmless.
  options.enableLogs = true;
});
```

Version-aware notes:

- v9.30.2 retains the deprecated `SentryLogAttribute` and `options.enableLogs`
  / `options.enableMetrics`. `Sentry.logger` methods return `FutureOr<void>`.
  The recipe uses `SentryAttribute` and ignores logger return shapes.
- v10.10.0 removes `SentryLogAttribute`, `enableLogs`, and `enableMetrics`;
  structured logs are always enabled and filtered with `beforeSendLog`.
  `Sentry.logger` methods return `void`.
- Both lanes support `Sentry.logger`, `Sentry.captureEvent`,
  `Sentry.addBreadcrumb`, `SentryEvent`, `Breadcrumb`, `Hint`, and
  `SentryAttribute` with one shared recipe source.

## Usage

```dart
final log = createSentryLogger(
  name: 'checkout',
  // optional:
  config: const SentryRecipeConfig(maxStringLength: 8192),
  filter: (record) => record.message != 'healthcheck',
  onError: (error, stackTrace) => applicationDiagnostics.report(error, stackTrace),
);
```

`createSentryLogger` returns a logsmith `CallbackLogger`. It uses production
static adapters by default:

- `StaticSentryStructuredLogSink` forwards structured logs to `Sentry.logger`;
- `StaticSentryEventSink` forwards issue events to `Sentry.captureEvent`;
- `StaticSentryBreadcrumbSink` forwards breadcrumbs to `Sentry.addBreadcrumb`.

Tests inject narrow `SentryStructuredLogSink`, `SentryEventSink`, and
`SentryBreadcrumbSink` implementations rather than implementing all of `Hub`.
Applications with custom record sources can use `SentryRecipeBridge` directly:
`handleRecord(record)` forwards an immutable `Record`, and `createLogger()`
returns the same `CallbackLogger` factory shape.

`SentryRecipeConfig` options:

- `breadcrumbsEnabled` (default `true`);
- `structuredLogsEnabled` (default `true`);
- `errorEventsEnabled` (default `true`);
- `structuredLogThreshold` (default `Level.info`): records numerically below
  it are breadcrumb candidates; records at or above it are structured-log
  candidates;
- `maxStringLength` (default `8192`): bound for messages, attr strings, and
  encoded complex JSON, including the stable `<truncated>` marker.

## Channels and severity

The bridge uses segmented channels plus independent hybrid issue-event capture.

- Trace/debug records become breadcrumbs.
- Info-and-above records become structured logs.
- Breadcrumb versus structured-log delivery is mutually exclusive. Disabling a
  channel drops that delivery instead of rerouting it into the other channel.
- Issue events are evaluated independently of channel delivery: an error-or-more
  severe record carrying `Record.error` creates an issue event, and a fatal
  record creates an issue event even without an error object. An error object
  below error severity does not create an event, and an error-severity message
  without an error object does not become an issue.

Structured-log levels use numeric floor mapping onto Sentry's six log levels:

| logsmith numeric value | Sentry structured-log level |
| --- | --- |
| below `debug` (`< -4`) | `trace` |
| below `info` (`< 0`) | `debug` |
| below `warning` (`< 4`) | `info` |
| below `error` (`< 8`) | `warn` |
| below `fatal` (`< 12`) | `error` |
| `fatal` and above | `fatal` |

Breadcrumb and event levels use numeric floor mapping onto Sentry's narrower
level set, clamping trace to debug: below `info` becomes `debug`, below
`warning` becomes `info`, below `error` becomes `warning`, below `fatal` becomes
`error`, and `fatal` and above becomes `fatal`. `success` maps to `info` in all
channels.

Lossy mappings preserve the original level name and numeric value where
representable: `success`, custom levels, and trace clamped to debug in
breadcrumbs/events. Exact built-in mappings do not add redundant identity
metadata. Lossy identity uses:

- structured logs: `logsmith.level_name` and `logsmith.level_value`;
- breadcrumbs: `logsmith.level_name` and `logsmith.level_value` in breadcrumb
  data;
- issue events: `level_name` and `level_value` in the custom `logsmith`
  context.

## Record representation

- Structured logs use public `Sentry.logger` for trace correlation. Their
  transport timestamp is forwarding time; the original `Record.time` is
  preserved as `logsmith.time` in UTC ISO-8601 form.
- Breadcrumbs and issue events preserve the exact `Record.time` natively.
- Messages are raw but bounded at the configured `maxStringLength` (8192 by
  default) with the stable `<truncated>` marker. There is no speculative
  free-text secret redaction; applications own message content.
- Breadcrumb category is the logger name when present, otherwise the stable
  fallback `logsmith`; breadcrumb type remains Sentry's default (`null`).
- Issue capture constructs a complete `SentryEvent` with the original
  timestamp, logger name, bounded message, mapped level, `Record.error` as
  throwable, and `Record.stackTrace` passed to capture. The immutable original
  `Record` is passed in `Hint` under the stable key `logsmith.record` so
  application `beforeSend` hooks can inspect, customize, or drop the event.
  Fatal-without-error remains a message-style event rather than inventing a
  synthetic exception.

## Attribute conversion and redaction

Redaction happens before conversion using the shared conservative key
vocabulary (`authorization`, cookie/set-cookie, token, secret, password,
credential, and API-key material), recursively and case-insensitively, with the
stable replacement text `<redacted>`. This is defense in depth, not a complete
data-loss-prevention guarantee; applications can copy and extend the recipe.

Structured-log attrs use deterministic flattened conversion:

- nested maps flatten with dot-separated keys;
- canonical scalar meanings follow the machine schema: `DateTime` as UTC
  ISO-8601, `Duration` as integer microseconds, `Uri` as a string, and
  non-finite numbers as strings;
- homogeneous supported scalar arrays remain typed Sentry arrays where
  possible (`stringArray`, `boolArray`, `intArray`, `doubleArray`, including
  canonicalized date/duration/URI arrays);
- mixed, nested, empty, null-containing, or otherwise unsupported iterables
  become bounded canonical JSON strings;
- long strings and encoded complex JSON truncate at `maxStringLength` with
  `<truncated>`;
- explicit null paths are preserved in the `logsmith.null_attrs` string-array
  attribute rather than stringified nulls;
- flattening collisions are deterministic first-wins in stable traversal order;
  later colliding paths are recorded in the `logsmith.collision_attrs`
  string-array attribute and never silently overwrite the first value.

Structured logs carry `logsmith.`-prefixed operational metadata where
applicable: `logsmith.time`, `logsmith.logger_name`, `logsmith.caller`,
`logsmith.isolate.id`, `logsmith.isolate.vm_id`, `logsmith.isolate.name`,
lossy `logsmith.level_name` / `logsmith.level_value`, and
`logsmith.error_type` (runtime type only). They never include raw error
messages, error objects, or stack traces. The `logsmith.` namespace is reserved
for recipe metadata and sidecars; user attrs at those exact flattened paths are
overwritten.

Breadcrumbs use redacted canonical nested data preserving maps, nulls, arrays,
dates, durations, URIs, and non-finite numbers as JSON-compatible values. Issue
events attach redacted canonical nested attrs and record metadata in a custom
`logsmith` context; they never use tags, deprecated `extra`, or fingerprint
fields.

## Filtering, async behavior, and failure containment

- `filter` is a synchronous pre-conversion `bool Function(Record)` predicate
  defaulting to allow-all. Returning `false` suppresses the record. Throwing
  suppresses the record, is contained, and is reported through `onError`.
- Capture is non-blocking: logging never waits for Sentry, so cross-record
  Sentry delivery ordering is not guaranteed.
- Event and breadcrumb futures are fire-and-forget with guarded failure
  handling. Structured-log capture calls `Sentry.logger` and relies on Sentry's
  containment because v9 and v10 expose different return shapes.
- Conversion, redaction, and channel failures degrade locally: only the
  affected optional detail or channel output drops; core level/message
  construction failures suppress the record; failures are reported through the
  external `onError` hook.
- The recipe never reports its own failures back through the same Sentry
  bridge, avoiding recursive failure loops. `onError` failures are themselves
  contained.

## Verification

Run the lane packages directly:

```sh
cd example/recipes/sentry/lanes/v9
dart pub get
dart analyze
dart test

cd ../v10
dart pub get
dart analyze
dart test
```

Or run every discovered recipe lane from the repository root:

```sh
dart run tool/run_recipe_lanes.dart
```

The runner prints the resolved `sentry` version for each lane. Tests use
controlled in-process fake sinks and make no external network calls; only
`dart pub get` resolves dependencies.
