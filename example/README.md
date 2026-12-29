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
| `environment_capture.dart` | `PrintCapture`, `StdioCapture`, `EnvironmentCapture` | Scoped environment bridging: converting Dart `print` output, native `stdout`/`stderr` writes, and combined print plus stdio output into structured records; redirect versus tee, async capture, and output outside the capture region. |
| `sink_logger.dart` | `SinkLogger` | Explicit primary/error `StringSink` routing in the portable core, compact JSON framing, custom serializer injection, an all-primary null threshold, and derived persistent attrs. |
| `manual_time_source.dart` | `SystemTimeSource`, `ManualTimeSource` | Injectable monotonic time and cancellable single-shot scheduling: real platform timers in production and deterministic time advancement for timer and repeat-coalescing tests. |
| `timers.dart` | `TimerLogger`, `TimerHandle` | Named timer lifecycle records with deterministic manual time: handle-based success, explicit cancellation, label convenience, failure metadata, and compact terminal duration rendering. |
| `structural_groups.dart` | `GroupedLogger`, `groupAttrs` | Structural attr grouping: namespace contexts, nested paths, one-shot helpers, recursive deep merging, collisions, explicit nulls, structured versus text/logfmt flattening, reserved `logsmith` structure, and timer capability delegation. |
| `runtime_controller.dart` | `RuntimeController`, `ControlledLogger`, `RepeatCoalescingPolicy` | Explicit runtime control: numeric minimum-level filtering, the disabled state, pause with bounded replay and oldest-drop overflow, replay-time controls and timestamps, repeat coalescing with deterministic `ManualTimeSource` windows and structured `logsmith.repeat` summaries, counters and hooks, and placement around async and composite loggers. |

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

## Integration recipes

This README is the canonical documentation surface for logsmith integration
recipes. Recipe code lives under `example/recipes/` as copyable, compile-checked
packages rather than published integration packages or fragile prose snippets.
Core `logsmith` keeps no integration-specific dependencies; recipe dependencies
live only in the recipe package pubspecs described below.

Recipe packages are added under one directory per family:

| Family | Dependency lane | Recipe package |
| --- | --- | --- |
| HTTP client (`package:http`) | exact `http: 1.7.0` | [`recipes/http/`](recipes/http/README.md) |
| Dio | exact `dio: 5.11.1` | [`recipes/dio/`](recipes/dio/README.md) |
| Bloc | exact `bloc: 9.2.2` | `recipes/bloc/` |
| Riverpod | exact `riverpod: 3.5.0` | `recipes/riverpod/` |
| Sentry | floating major lanes `sentry: ^9.30.2` and `sentry: ^10.10.0` | `recipes/sentry/` with `lanes/v9/` and `lanes/v10/` |

The shared recipe layout is:

```text
example/recipes/
  shared/
    debug_payload_encoder.dart
    debug_payload_encoder_example.dart
    http_recipe_support.dart
  <family>/
    pubspec.yaml                 # exact-version recipe package
    lib/                         # copyable recipe source
    test/                        # controlled in-process tests, no network
    lanes/<lane>/pubspec.yaml    # optional floating dependency lanes
```

### Shared debug payload encoder

`recipes/shared/debug_payload_encoder.dart` is an example-private utility that
debug recipes copy alongside their recipe code. It is not exported from
`package:logsmith`, is not public core API, and is not a general object
serializer. It handles only already materialized simple values and never calls
`toString()` on custom objects.

Locked defaults and stable markers:

- depth `4` for nested containers, counting the root container as depth `1`;
- `32` entries per map or iterable, including any truncation marker;
- `1024` characters per string, including the truncation marker;
- `1024` bytes per binary payload preview;
- markers `<truncated>`, `<cycle>`, and `<redacted>`.

The encoder snapshots maps and iterables synchronously, protects against cycles
on the active path, and recursively redacts map values whose keys
case-insensitively indicate authorization, cookie/set-cookie, token, secret,
password, credential, or API-key material. Custom objects become type-only
strings such as `'<MyState>'`. Binary `TypedData` and `ByteBuffer` values become
a bounded map with `type`, `length`, `base64`, and an optional
`truncated: '<truncated>'` entry. `tryEncode` contains encoding failures so
recipes can drop optional payload detail while preserving safe metadata.

```dart
import 'debug_payload_encoder.dart';

const encoder = DebugPayloadEncoder();
final result = encoder.tryEncode(payload);
if (result.succeeded) {
  log.debug('debug payload', attrs: {'payload': result.value});
}
```

Run the compile-checked encoder example and tests from the repository root:

```sh
dart run example/recipes/shared/debug_payload_encoder_example.dart
dart test test/recipes/debug_payload_encoder_test.dart
```

### HTTP client recipes (`package:http`)

[`recipes/http/`](recipes/http/README.md) is the compile-checked
`package:http` recipe package, tested against exact `http: 1.7.0`. It contains
two distinct documented variants that share one passive `BaseClient` wrapper
and one nested `http` schema:

| Variant | Class | Records |
| --- | --- | --- |
| Normal | `LoggingHttpClient` | Metadata-only compact terminal operation summaries. |
| Debug | `DebugLoggingHttpClient` | Same metadata plus bounded/redacted previews of already materialized simple request bodies and caller-sanitized error message previews. |

Both variants compose explicitly around an application-supplied `http.Client`
(not `runWithClient`), inherit the normal convenience methods, delegate
`close()`, and emit one compact terminal summary per observed `send` invocation
instead of start/headers/body/finished lifecycle streams. The terminal summary
is emitted when the response body stream completes, errors, or is cancelled, or
immediately when `send` fails before headers; unconsumed bodies are never
drained and produce no record.

```dart
import 'package:http/http.dart' as http;
import 'package:logsmith/logsmith.dart';
import 'package:logsmith_recipe_http/logsmith_recipe_http.dart';

final log = TerminalLogger.singleLine(name: 'http');
final client = LoggingHttpClient(
  http.Client(),
  logger: log,
  clientName: 'orders-api',
  // optional: metadataResolver, operationIdGenerator, filter, onError, timeSource
);
final response = await client.get(Uri.parse('https://api.example.com/items'));
client.close();
```

The shared policy lives in
[`recipes/shared/http_recipe_support.dart`](recipes/shared/http_recipe_support.dart)
and is copied into both the HTTP and Dio recipe packages; it is not exported
from `package:logsmith`. Both variants implement the shared policy:

- Nested `http` attrs use stable snake_case keys: top-level `client`,
  `operation_id`, `attempt_id`, `attempt`, `method`, `scheme`, `host`, `port`,
  `path`, `query_keys`, `status`, `outcome`, `duration_ms`, `headers_ms`,
  `body_ms`, and nested `request`, `response`, `retry`, `redirect`, `error`.
  Normal records omit user-info, query values, raw headers,
  authorization/cookie material, raw error messages, arbitrary extra fields,
  and bodies.
- Fixed outcomes are `success`, `client_status`, `server_status`,
  `transport_error`, `timeout`, `cancelled`, and `unknown`. Status
  classification is status-class-first (below 400 success, 400–499 client
  status, 500–599 server status). Timeout and cancellation require typed
  evidence (`TimeoutException`, `RequestAbortedException`, a fired `Abortable`
  trigger) or explicit caller metadata; exception messages are never parsed.
  Severity maps success to `info`, client status and cancelled to `warning`, and
  server status, transport error, timeout, and unknown to `error`.
- Timing uses an injectable logsmith `TimeSource` (default
  `SystemTimeSource`). Unobservable phases are absent rather than zero or
  fabricated. Redirects are initial/final sanitized metadata only when the
  response exposes a final URL; hop counts and per-hop logging are not
  promised.
- Operation IDs are opaque generated values with caller override and injectable
  generation. Attempt identity appears only when caller metadata explicitly
  supplies it from a composition that genuinely exposes attempts; the recipe
  never fabricates retry attempts.
- Filtering is a synchronous `HttpLogFacts` predicate evaluated before
  serialization or body preview work and defaults to allow-all. Filtering,
  ID/metadata/timing, preview, sanitization, serialization, and logging
  failures are contained and reported through the optional `onError` hook;
  they never alter the network operation or mask the original result or error.
- The debug variant previews only already materialized simple request bodies
  through the shared conservative `DebugPayloadEncoder` (bounded, recursively
  redacted JSON/form maps, bounded strings, bounded base64 bytes). It never
  consumes `StreamedRequest`, `MultipartRequest`, or `StreamedResponse` streams
  and includes `message_preview` only through a caller-supplied sanitizer.

Recipe tests use controlled in-process fake `http.Client` implementations and
make no external network calls:

```sh
cd example/recipes/http
dart pub get
dart analyze
dart test
```

### Dio recipe (`dio: 5.11.1`)

[`recipes/dio/`](recipes/dio/README.md) is the compile-checked Dio recipe
package, tested against exact `dio: 5.11.1`. It contains two distinct
documented variants that share one passive ordinary `Interceptor` and the same
nested `http` schema and policy as the HTTP recipe:

| Variant | Class | Records |
| --- | --- | --- |
| Normal | `LoggingDioInterceptor` | Metadata-only compact terminal operation summaries. |
| Debug | `DebugLoggingDioInterceptor` | Same metadata plus bounded/redacted previews of already materialized simple request and response data and caller-sanitized error message previews. |

The interceptor is ordinary and concurrent, not a queued interceptor or a
traffic wrapper. `onRequest` captures state but emits no start record; the
terminal response or error hook emits one compact summary and calls
`handler.next(originalObject)` exactly once. It never alters network behavior,
headers, bodies, options, or progress callbacks; the only deliberate metadata
mutation is its reserved namespaced `RequestOptions.extra` control object under
`dioHttpExtraKey`. It never consumes streams, `FormData`, multipart data, or
live `ResponseBody` objects.

```dart
import 'package:dio/dio.dart';
import 'package:logsmith/logsmith.dart';
import 'package:logsmith_recipe_dio/logsmith_recipe_dio.dart';

final log = TerminalLogger.singleLine(name: 'dio');
final dio = Dio();
dio.interceptors.addAll([
  AuthInterceptor(), // mutation/auth interceptors run first
  LoggingDioInterceptor(logger: log, clientName: 'orders-api'),
  RetryInterceptor(dio), // retry/recovery interceptors run after
]);
final response = await dio.getUri(Uri.parse('https://api.example.com/items'));
```

Canonical placement is after mutation/auth interceptors and before
retry/recovery interceptors. The recipe logs effective pre-recovery HTTP
traffic and network outcomes; a recovery interceptor after it can turn an
error into an application success, so the recipe cannot represent both
pre-recovery traffic and post-recovery application results. No placement
captures both meanings perfectly.

Shared HTTP policy details that apply to Dio:

- Records use `client: 'dio'` and the nested `http` schema with status-first
  outcomes: a completed status below 400 is `success`, 4xx is `client_status`,
  5xx is `server_status`, whether delivered as a response or `badResponse`;
  custom `validateStatus` does not change classification. Without a completed
  status, typed Dio timeout types map to `timeout`, cancel to `cancelled`,
  connection/certificate failures to `transport_error`, and otherwise
  `unknown`. Exception messages are never parsed. Severity maps success to
  `info`, client status and cancelled to `warning`, and server status,
  transport error, timeout, and unknown to `error`.
- Correlation uses the reserved namespaced `RequestOptions.extra` control
  object under `dioHttpExtraKey`, carrying the operation ID and opaque
  monotonic start state. Caller-supplied operation IDs win; generated IDs are
  opaque best-effort process-local values with an injectable generator.
  Copying or reusing options shares control state, and `copyWith` normally
  propagates it to terminal hooks. Retry attempts are never inferred; explicit
  attempt, attempt ID, and retry delay metadata appear only when supplied
  through the control object. Arbitrary `extra` keys are never logged.
- `duration_ms` measures passive `onRequest` observation to the terminal
  response or error hook using the shared `TimeSource`. `headers_ms` and
  `body_ms` are absent because Dio interceptors do not expose those phases
  portably. For `ResponseType.stream`, duration ends when the response object
  reaches the interceptor, not when the application consumes the body.
- Cancellation before request creation skips interceptors and produces no
  record. Cancellation after pipeline start is typed Dio evidence when it
  reaches the error hook. Redirects are initial/final metadata only from
  visible redirect records; per-hop logging is not promised. Progress logging
  is a non-goal and progress callbacks are not wrapped.
- Normal records are metadata-only: body presence/type and safe declared
  content metadata, no bodies, raw headers, query values, user-info, arbitrary
  `extra`, raw exception messages, or raw cancellation reasons. The debug
  variant previews only already materialized simple data through the shared
  conservative `DebugPayloadEncoder` (bounded and recursively redacted) and
  includes `message_preview` only through a caller-supplied sanitizer.
- Filtering is a synchronous `HttpLogFacts` predicate evaluated before
  serialization or preview work and defaults to allow-all. Filtering,
  ID/metadata/timing, preview, sanitization, serialization, and logging
  failures are contained and reported through the optional `onError` hook;
  they never alter the network operation or mask the original result or error.
  Unsafe data fails closed: optional debug detail may drop while safe metadata
  is still emitted, core schema failure suppresses the record, and pipeline
  continuation remains exactly once.

Recipe tests use controlled in-process fake `HttpClientAdapter`
implementations and make no external network calls:

```sh
cd example/recipes/dio
dart pub get
dart analyze
dart test
```

### Dependency lanes and verification

Each recipe package owns its dependency constraint in its own `pubspec.yaml`, so
exact-version recipes (`http`, `dio`, `bloc`, `riverpod`) and Sentry floating
major lanes never enter the root logsmith `dependencies` or `dev_dependencies`.
A recipe package with multiple lanes keeps one copyable source and adds
`lanes/<lane>/pubspec.yaml` packages that depend on the recipe package by path
plus the lane constraint. Sentry uses `lanes/v9` with `sentry: ^9.30.2` and
`lanes/v10` with `sentry: ^10.10.0`; each lane records the resolved version
from its package configuration.

Recipe packages are separate pub packages, so root `dart analyze` excludes
them; the shared encoder and its example remain covered by root analysis. Run
all recipe lanes from the repository root with:

```sh
dart run tool/run_recipe_lanes.dart
```

The runner discovers recipe packages and their lanes, runs `dart pub get`,
`dart analyze`, and `dart test` in each, and prints resolved lane versions.
Tests use controlled in-process fakes and make no external network calls; only
`dart pub get` resolves dependencies. CI keeps the root `dart pub get`,
`dart analyze`, and `dart test` workflow and runs the same lane runner in a
separate job.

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
- Environment capture is explicit scoped composition. `PrintCapture` is portable; `StdioCapture` and `EnvironmentCapture` are native-only and exported only from `package:logsmith/logsmith.dart`. Capture never flushes or closes the destination logger or the real process streams, and nested scopes are innermost-wins.

## Other files in this directory

- `logsmith_example.dart` is a compact API tour combining several destinations.
- `migration/` contains compile-checked examples that accompany `docs/migration-v1-to-v2.md` plus `deep_attr_merging.dart`, which shows the v2-to-v3 nested attr collision behavior change.
- `recipes/` contains the shared debug payload encoder and the copyable integration recipe packages described above.
- `prototype_border_themes.dart` is a design prototype for comparing boxed-border glyphs, not a recommended application pattern.

The examples are analyzed as Dart code. After changing them, verify them with:

```sh
dart format example
dart analyze example
```
