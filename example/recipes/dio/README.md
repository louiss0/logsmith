# Dio recipe (`dio: 5.11.1`)

This directory is a copyable, compile-checked integration recipe for logging
outbound Dio client traffic with logsmith. It is an example-private recipe, not
a published integration package and not core logsmith API.

Tested dependency: exact `dio: 5.11.1` with SDK `^3.13.2`. The recipe package
declares `logsmith` by path so the recipe source is verified against this
repository; copy the `lib/` files into an application and depend on released
`logsmith` there. The recipe logic is pure Dart and Flutter-free, uses only the
portable `package:dio/dio.dart` API, and is VM-tested in this wave. No
end-to-end browser-support claim is made.

## Layout

```text
example/recipes/dio/
  pubspec.yaml
  analysis_options.yaml              # self-contained recipe package analysis
  lib/
    logsmith_recipe_dio.dart         # barrel export
    logging_dio_interceptor.dart     # normal metadata-only variant
    debug_logging_dio_interceptor.dart # separate debug preview variant
    http_recipe_support.dart         # copied shared HTTP schema/policy
    debug_payload_encoder.dart       # copied shared conservative encoder
    src/dio_interceptor_core.dart    # passive Interceptor mechanics
  test/                              # controlled in-process fake-adapter tests
```

`http_recipe_support.dart` is the canonical shared HTTP schema and policy
copied from [`../shared/http_recipe_support.dart`](../shared/http_recipe_support.dart);
the HTTP recipe copies the same file. `debug_payload_encoder.dart` is copied
from [`../shared/debug_payload_encoder.dart`](../shared/debug_payload_encoder.dart).
Neither shared file is exported from `package:logsmith`; the support file
imports only `package:logsmith/logsmith_core` and does not import Dio.

## Usage

### Normal metadata-only recipe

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

`LoggingDioInterceptor` is a passive ordinary concurrent `Interceptor` (not a
`QueuedInterceptor` and not a wrapper around Dio). Add it to the
application-owned `Dio` instance at the canonical placement described below.

Optional constructor parameters:

- `clientName`: stable `http.client` label, default `'dio'`.
- `operationIdGenerator`: injectable `String Function()` for opaque operation
  IDs; the default generates best-effort-unique process-local opaque values.
- `filter`: synchronous `bool Function(HttpLogFacts)` predicate; `null`
  defaults to allow-all.
- `onError`: optional `void Function(Object error, StackTrace stackTrace)`
  reporter for contained recipe failures.
- `timeSource`: injectable logsmith `TimeSource`; defaults to
  `SystemTimeSource`.
- `message`: fixed record message, default `'http request'`.

### Debug preview recipe

```dart
final dio = Dio();
dio.interceptors.add(
  DebugLoggingDioInterceptor(
    logger: log,
    errorMessageSanitizer: (error, stackTrace) {
      // Caller-supplied sanitization: remove URLs, headers, and credentials.
      return 'client failure';
    },
  ),
);
```

`DebugLoggingDioInterceptor` uses the same passive mechanics and shared schema
as `LoggingDioInterceptor` and adds two optional details:

- `request.body_preview` and `response.body_preview` for already materialized
  simple data: strings, JSON-like maps/lists, scalars, and bounded byte data.
  Structured previews are encoded through the shared `DebugPayloadEncoder` with
  conservative recursive case-insensitive redaction for authorization,
  cookie/set-cookie, token, secret, password, credential, and API-key material.
  JSON strings and small JSON/text/form-urlencoded bytes are parsed so sensitive
  keys are redacted; textual bodies are bounded strings without speculative
  free-text redaction; binary values become bounded `type`/`length`/`base64`
  metadata. Very large already materialized values are bounded or skipped
  rather than decoded.
- `error.message_preview` only when the caller supplies
  `errorMessageSanitizer`. The returned value is bounded by the shared encoder.
  Raw `DioException` messages, cancellation reasons, and exception objects are
  never copied automatically; the sanitizer receives the `DioException` and
  stack trace and must remove URLs, headers, and credential material itself.

The debug variant never consumes streams, `FormData`, multipart data, or live
`ResponseBody` objects. Those remain metadata-only (`body_present`,
`body_type`, declared content type/length), and a preview is never produced by
draining a stream. For `ResponseType.stream`, `Response.data` is a live
`ResponseBody`; no preview is produced and duration ends when the response
reaches the interceptor, not when the application consumes the body.

## Canonical placement and visibility

Place the interceptor after interceptors that shape the effective request
(mutation, authentication) and before retry or recovery interceptors:

```text
mutation/auth interceptors -> logging interceptor -> retry/recovery interceptors
```

The recipe then observes effective HTTP traffic and pre-recovery network
outcomes. A recovery interceptor placed after it can turn an error into an
application success: the recipe records the pre-recovery error and cannot also
represent the post-recovery application result. A logging interceptor placed
after a recovery interceptor may never see the original error at all. No
placement can represent both pre-recovery traffic and post-recovery
application results perfectly.

The interceptor does not alter network behavior, headers, bodies, options, or
progress callbacks. The one deliberate metadata mutation is its reserved
namespaced `RequestOptions.extra` control object under `dioHttpExtraKey`
(`'logsmith.dio.http'`). `Response.extra` is separate and untouched. Arbitrary
`extra` keys are never logged.

## Event, timing, and identity behavior

- `onRequest` captures state but emits no start record. `onResponse` or
  `onError` emits one compact terminal summary and calls
  `handler.next(originalObject)` exactly once. Hung operations and operations
  whose terminal error is swallowed by a later recovery interceptor produce no
  terminal record; there is no hidden finalization or in-flight warning
  machinery.
- `duration_ms` measures from passive `onRequest` observation to the terminal
  response/error hook using the configured logsmith `TimeSource`. `headers_ms`
  and `body_ms` are absent because Dio interceptors do not expose header arrival
  or independent body completion portably; missing phases are absent rather
  than zero or fabricated.
- Correlation uses `DioHttpOperationControl` stored in
  `RequestOptions.extra[dioHttpExtraKey]`. It carries the operation ID and
  opaque monotonic start state (`startedAt`). Generated operation IDs are
  opaque best-effort process-local values; the generator is injectable; caller
  IDs win.
- `RequestOptions.copyWith` copies `extra` into a new map, so the control
  normally propagates to terminal hooks. Copying or reusing options shares the
  control state, including the operation ID and start state. To start an
  independent pass with a reused options object, replace or clear the reserved
  key with a fresh control.
- Retry attempts are never inferred. Each pass emits one summary. A retrying
  application may deliberately propagate an operation ID and explicit attempt
  metadata by replacing `options.extra[dioHttpExtraKey]` with a new
  `DioHttpOperationControl` or `DioHttpOperationControl.fromMetadata(...)`:

  ```dart
  final previous = options.extra[dioHttpExtraKey] as DioHttpOperationControl?;
  options.extra[dioHttpExtraKey] = DioHttpOperationControl(
    operationId: previous?.operationId,
    attempt: 2,
    attemptId: 'attempt-2',
    retryDelay: const Duration(milliseconds: 500),
  );
  ```

  `attempt`, `attempt_id`, and `retry` (`attempt`, `delay_ms`) appear only from
  explicit control metadata. The recipe never fabricates attempt numbers from
  repeated passes.
- Cancellation before request creation skips interceptors entirely and
  produces no record. Cancellation after pipeline start is classified from
  typed Dio evidence when it reaches the error hook.
- Redirects are initial/final metadata only from `Response.redirects`
  (`count`, `final_scheme`, `final_host`, `final_port`, `final_path`,
  `final_query_keys`). Per-hop redirect logging is not promised.
- Progress logging is a non-goal. The recipe does not wrap or replace
  `onSendProgress` or `onReceiveProgress`.

## Shared HTTP schema and policy

HTTP facts live under one nested `http` attr object with stable snake_case keys.
Normal records are allowlisted metadata only:

- Top-level: `client`, `operation_id`, `attempt_id`, `attempt`, `method`,
  `scheme`, `host`, `port`, `path`, `query_keys`, `status`, `outcome`,
  `duration_ms`, `headers_ms`, `body_ms`.
- Nested objects: `request`, `response` (`body_present`, `body_type`,
  `content_type`, `content_length`; debug may add `body_preview`), `retry`
  (`attempt`, `delay_ms` when explicitly visible), `redirect` (`count`,
  `final_scheme`, `final_host`, `final_port`, `final_path`,
  `final_query_keys`), and `error` (`type`, `category`, `timeout_type`,
  `cancellation_type`; debug may add caller-sanitized `message_preview`).

Normal records omit user-info, query values, raw headers, authorization/cookie
material, arbitrary extra fields, raw error messages, raw cancellation reasons,
and bodies. The recipe never passes raw `DioException` objects or stack traces
to `Logger.log`.

Outcome vocabulary is fixed: `success`, `client_status`, `server_status`,
`transport_error`, `timeout`, `cancelled`, `unknown`.

Status classification is status-class-first: any completed status below 400 is
`success`, 400–499 is `client_status`, 500–599 is `server_status`, and other
completed codes are `unknown`, whether delivered through `onResponse` or as a
`badResponse` `DioException`. Custom `validateStatus` does not change
classification. Without a completed status, typed Dio timeout types
(`connectionTimeout`, `sendTimeout`, `receiveTimeout`, `transformTimeout`) map
to `timeout`, `cancel` maps to `cancelled`, `connectionError` and
`badCertificate` map to `transport_error`, and otherwise the outcome is
`unknown`. Exception messages are never parsed. Explicit timeout or
cancellation metadata in the control object overrides non-status typed evidence.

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

`http.error.type` records the typed `DioExceptionType` name (`badResponse`,
`connectionTimeout`, `cancel`, `connectionError`, `badCertificate`, etc.).
`http.error.category` is one of `status`, `timeout`, `cancelled`, `transport`,
or `unknown`. `timeout_type` appears only for timeout outcomes and uses
`connection_timeout`, `send_timeout`, `receive_timeout`, or `transform_timeout`
(or explicit caller metadata). `cancellation_type` appears only for cancelled
outcomes and uses `cancel_token` when no reason object is present, otherwise
the runtime type of the cancellation reason (never the raw reason value), or
explicit caller metadata.

Request and response body metadata records `body_present` and stable
`body_type` (`string`, `bytes`, `map`, `list`, `scalar`, `multipart`,
`stream`, `object`), plus safe declared content type and length when visible.
`FormData.length` is read without finalizing; `ResponseBody` streams are never
read. `content_length` comes from a declared `content-length` header or a known
materialized byte length; otherwise it is omitted rather than guessed.

Sanitized URL parts never include user-info, query values, fragments, or raw
URL text. `port` uses the URL's effective port (for example 443 for implicit
HTTPS) and is omitted when the scheme has no port. `query_keys` are
deduplicated in first-seen order.

## Filtering and failure containment

`filter` is a synchronous predicate over cheap `HttpLogFacts` (client, method,
raw request `Uri`, operation/attempt IDs, status, outcome, timings, typed error
facts). It runs at the terminal hook after cheap outcome/status extraction and
before serialization, body preview encoding, and error-message sanitization.
Returning `false` suppresses the record. Throwing suppresses the record, is
contained, and is reported through `onError`.

Filtering, ID generation, control read/write, timing reads, preview encoding,
sanitization, serialization, and logging/destination failures are contained and
reported through `onError` when provided. They never alter the network
operation, never consume streams, and never mask or replace the original HTTP
result or error. `onError` failures are themselves contained.

Unsafe data fails closed: debug/body/redaction failure drops the affected
optional detail while the safe allowlisted metadata record is still emitted;
core schema failure suppresses the record; logging/destination failure emits
nothing further. Pipeline continuation remains exactly once in every case.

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

Tests use controlled in-process fake `HttpClientAdapter` implementations and
make no external network calls. The root suite also checks the recipe pubspec
lane, shared-file copy equality, portable imports, and documentation links in
`test/recipes/dio_recipe_infrastructure_test.dart`.
