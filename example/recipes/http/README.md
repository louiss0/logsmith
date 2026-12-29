# HTTP client recipe (`package:http`)

This directory is a copyable, compile-checked integration recipe for logging
outbound `package:http` client traffic with logsmith. It is an example-private
recipe, not a published integration package and not core logsmith API.

Tested dependency: exact `http: 1.7.0` with SDK `^3.13.2`. The recipe package
declares `logsmith` by path so the recipe source is verified against this
repository; copy the `lib/` files into an application and depend on released
`logsmith` there. The recipe adapter avoids `dart:io` and is VM-tested in this
wave. No browser-support claim is made.

## Layout

```text
example/recipes/http/
  pubspec.yaml
  analysis_options.yaml              # self-contained recipe package analysis
  lib/
    logsmith_recipe_http.dart        # barrel export
    logging_http_client.dart         # normal metadata-only variant
    debug_logging_http_client.dart   # separate debug preview variant
    http_recipe_support.dart         # copied shared HTTP schema/policy
    debug_payload_encoder.dart       # copied shared conservative encoder
    src/http_client_core.dart        # passive BaseClient wrapper mechanics
  test/                              # controlled in-process fake-client tests
```

`http_recipe_support.dart` is the canonical shared HTTP schema and policy copied
from [`../shared/http_recipe_support.dart`](../shared/http_recipe_support.dart);
the Dio recipe copies the same file. `debug_payload_encoder.dart` is copied from
[`../shared/debug_payload_encoder.dart`](../shared/debug_payload_encoder.dart).
Neither shared file is exported from `package:logsmith`.

## Usage

### Normal metadata-only recipe

```dart
import 'package:http/http.dart' as http;
import 'package:logsmith/logsmith.dart';
import 'package:logsmith_recipe_http/logsmith_recipe_http.dart';

final log = TerminalLogger.singleLine(name: 'http');
final client = LoggingHttpClient(
  http.Client(), // application-supplied client; explicit composition
  logger: log,
  clientName: 'orders-api',
);

final response = await client.get(Uri.parse('https://api.example.com/items'));
client.close(); // delegates to the application-supplied client
```

`LoggingHttpClient` is a passive `BaseClient` wrapper. It implements `send` and
inherits the normal `get`/`post`/`head`/`read` convenience methods, so those
methods flow through the same passive observation. Explicit composition is the
installation mechanism; `runWithClient` is not used for installation or
correlation.

Optional constructor parameters:

- `clientName`: stable `http.client` label, default `'http'`.
- `metadataResolver`: synchronous callback returning `HttpOperationMetadata?`
  for each `BaseRequest`; use it to supply an existing trace/request ID for
  inherited convenience methods or explicit timeout/cancellation/attempt
  evidence.
- `operationIdGenerator`: injectable `String Function()` for opaque operation
  IDs; the default generates best-effort-unique process-local opaque values.
- `filter`: synchronous `bool Function(HttpLogFacts)` predicate; `null` defaults
  to allow-all.
- `onError`: optional `void Function(Object error, StackTrace stackTrace)`
  reporter for contained recipe failures.
- `timeSource`: injectable logsmith `TimeSource`; defaults to
  `SystemTimeSource`.

`sendWithMetadata(request, metadata: ...)` is the per-call explicit metadata
seam and wins over `metadataResolver`. Caller-supplied `operationId` values win
over generated IDs.

### Debug preview recipe

```dart
final client = DebugLoggingHttpClient(
  http.Client(),
  logger: log,
  errorMessageSanitizer: (error, stackTrace) {
    // Caller-supplied sanitization: remove URLs, headers, and credentials.
    return 'client failure';
  },
);
```

`DebugLoggingHttpClient` uses the same passive mechanics and shared schema as
`LoggingHttpClient` and adds two optional details:

- `request.body_preview` for already materialized simple request bodies: a
  non-streaming `http.Request` body is encoded through the shared
  `DebugPayloadEncoder`. JSON bodies are parsed when small enough so sensitive
  keys are recursively redacted; form bodies become maps and are redacted;
  textual bodies become bounded strings; binary bodies become bounded
  `type`/`length`/`base64` metadata. Very large bodies skip decoding and use
  the bounded binary preview. Raw string bodies are bounded without speculative
  free-text secret redaction; structured map/list previews get recursive key
  redaction.
- `error.message_preview` only when the caller supplies
  `errorMessageSanitizer`. The returned value is bounded by the shared encoder.
  Raw exception messages are never copied automatically.

The debug variant never consumes request or response streams. `StreamedRequest`,
`MultipartRequest`, and every `StreamedResponse` body remain metadata-only
(`body_present`/`body_type`/`content_type`/`content_length`), and response body
previews are absent at the `BaseClient.send` seam because response bodies are
live streams there. An unconsumed response body is never drained to produce a
record or preview.

## Event, timing, and identity behavior

- One compact terminal operation summary is emitted per observed `send`
  invocation. There are no start/headers/body/finished lifecycle records.
- A terminal summary is emitted when the response body stream completes,
  errors, or is cancelled. A failure before response headers emits immediately
  and rethrows the original error unchanged.
- Direct `send` callers must consume or cancel the response body to reach a
  terminal summary. The recipe has no hidden finalization or in-flight warning
  machinery; an unconsumed body produces no record.
- `duration_ms` measures the observed invocation from `send` entry to the
  terminal event. `headers_ms` measures time to response headers or to a
  pre-header failure. `body_ms` measures headers to body completion, error, or
  cancellation. Unobservable phases are absent rather than zero or fabricated.
- Operation IDs are opaque generated values with caller override and injectable
  generation. Attempt identity appears only when caller metadata explicitly
  supplies it from a composition that genuinely exposes attempts; the wrapper
  never infers retry attempts from repeated sends or `RetryClient`.
- Redirects are initial/final metadata only. When a response implements
  `BaseResponseWithUrl`, a changed final URL adds `redirect` with
  `final_scheme`, `final_host`, `final_port`, `final_path`, and
  `final_query_keys`. Redirect hop counts are not exposed at this seam and are
  omitted; per-hop redirect logging is not promised.
- `close()` delegates to the application-supplied client. The wrapper owns no
  background resources.

### Retry and attempt composition

`RetryClient` wraps and copies requests, so composition determines visibility:

- A logging wrapper outside `RetryClient` observes one logical operation and
  its final outcome; retries and attempts are invisible.
- A logging wrapper inside `RetryClient` observes each physical attempt as its
  own operation with its own operation ID. It still does not fabricate attempt
  numbers.
- When application-owned composition genuinely exposes attempt facts, pass
  them explicitly with `sendWithMetadata` or `metadataResolver`:
  `attempt` (one-based), `attemptId`, and `retryDelay`. These add top-level
  `attempt`/`attempt_id` and a nested `retry` object (`attempt`, `delay_ms`).

## Shared HTTP schema and policy

HTTP facts live under one nested `http` attr object with stable snake_case keys.
Normal records are allowlisted metadata only:

- Top-level: `client`, `operation_id`, `attempt_id`, `attempt`, `method`,
  `scheme`, `host`, `port`, `path`, `query_keys`, `status`, `outcome`,
  `duration_ms`, `headers_ms`, `body_ms`.
- Nested objects: `request`, `response` (`body_present`, `body_type`,
  `content_type`, `content_length`; debug may add `body_preview`), `retry`
  (`attempt`, `delay_ms` when explicitly visible), `redirect` (`count` when
  exposed, `final_scheme`, `final_host`, `final_port`, `final_path`,
  `final_query_keys`), and `error` (`type`, `category`, `timeout_type`,
  `cancellation_type`; debug may add caller-sanitized `message_preview`).

Normal records omit user-info, query values, raw headers, authorization/cookie
material, arbitrary extra fields, raw error messages, and bodies. The wrapper
never passes raw error objects or stack traces to `Logger.log`.

Outcome vocabulary is fixed: `success`, `client_status`, `server_status`,
`transport_error`, `timeout`, `cancelled`, `unknown`.

Status classification is status-class-first: a completed status below 400 is
`success`, 400–499 is `client_status`, 500–599 is `server_status`, and other
completed codes are `unknown`. Transport, timeout, or cancellation outcomes
apply when no completed status is available. Timeout and cancellation require
typed evidence (`TimeoutException`, `RequestAbortedException`, a fired
`Abortable` trigger) or explicit caller metadata; exception messages are never
parsed.

Default severity mapping:

| Outcome | Level |
| --- | --- |
| `success` | `info` |
| `client_status` | `warning` |
| `cancelled` | `warning` |
| `server_status` | `error` |
| `transport_error` | `error` |
| `timeout` | `error` |
| `unknown` | `error` |

Error `type` is the runtime error type name. `category` is one of `status`,
`timeout`, `cancelled`, `transport`, or `unknown`. Typed `TimeoutException`
records `timeout_type: timeout_exception`; typed abort-trigger cancellation
records `cancellation_type: abort_trigger`; explicit metadata may override
either with caller-supplied evidence such as `timeout_type: request` or
`cancellation_type: user`.

Sanitized URL parts never include user-info, query values, fragments, or raw URL
text. `port` uses the URL's effective port (for example 443 for implicit HTTPS)
and is omitted when the scheme has no port. `query_keys` are deduplicated in
first-seen order.

## Filtering and failure containment

`filter` is a synchronous predicate over cheap `HttpLogFacts` (client, method,
raw request `Uri`, operation/attempt IDs, status, outcome, timings, typed error
facts). It runs before serialization, body preview encoding, and error-message
sanitization. Returning `false` suppresses the record. Throwing suppresses the
record, is contained, and is reported through `onError`.

Filtering, ID generation, metadata resolution, timing reads, preview encoding,
sanitization, serialization, and logging/destination failures are contained and
reported through `onError` when provided. They never alter the network
operation, never consume streams, and never mask or replace the original HTTP
result or error. `onError` failures are themselves contained.

## Verification

Run from this directory:

```sh
dart pub get
dart analyze
dart test
```

Or run every recipe lane from the repository root:

```sh
dart run tool/run_recipe_lanes.dart
```

Tests use controlled in-process fake `http.Client` implementations and make no
external network calls.

## Notes for the Dio recipe (ticket 16)

Copy `../shared/http_recipe_support.dart` to
`example/recipes/dio/lib/http_recipe_support.dart` and copy
`../shared/debug_payload_encoder.dart` alongside the Dio debug variant. Reuse:

- `HttpOperationSummary`, `HttpBodyMetadata`, `HttpErrorFacts` to populate the
  shared schema from Dio facts;
- `HttpRecordEmitter` for severity mapping, synchronous filtering, and failure
  containment;
- `HttpLogFacts` / `HttpLogFilter` for the terminal predicate;
- `HttpOperationMetadata` for explicit operation/attempt/retry/timeout or
  cancellation metadata;
- `httpOutcomeForStatus`, `httpSeverityForOutcome`, `httpUrlParts`,
  `httpFinalUrlParts`, `defaultHttpOperationIdGenerator`,
  `httpDurationMilliseconds`, and `httpReportError`.

Dio-specific mapping expectations: `client: 'dio'`; `duration_ms` from passive
`onRequest` observation to the terminal response/error hook using `TimeSource`;
`headers_ms`/`body_ms` absent because Dio does not expose those phases;
`redirect` from visible redirect count/final URL; `retry` from explicit
attempt/delay metadata only; status-first outcomes from `Response.statusCode`
including `badResponse`; typed Dio timeout/cancel/transport categories; body
previews only for already materialized simple `Response.data` values and never
for streams, `FormData`, or multipart data; error message previews only through
a caller sanitizer. The shared support file does not import `dio` or `http`.
