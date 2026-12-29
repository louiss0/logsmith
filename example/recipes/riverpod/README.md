# Riverpod recipe (`package:riverpod`)

This directory is a copyable, compile-checked integration recipe for logging
Riverpod container/provider lifecycle and optional experimental mutation
telemetry with logsmith. It is an example-private recipe, not a published
integration package and not core logsmith API.

Tested dependency: exact `riverpod: 3.5.0` with SDK `^3.13.2`, on the Dart VM.
Riverpod 2.x is unsupported because observer signatures are source-incompatible.
The recipe depends only on pure-Dart `package:riverpod`; Flutter registration
through `ProviderScope(observers: ...)` uses the same observer and is documented
but not CI-tested. No browser-support claim is made.

## Layout

```text
example/recipes/riverpod/
  pubspec.yaml
  analysis_options.yaml                     # self-contained recipe package analysis
  lib/
    logsmith_recipe_riverpod.dart           # barrel export (normal, debug, support, encoder)
    riverpod_logging_observer.dart          # normal metadata-only observer
    debug_riverpod_logging_observer.dart    # separate debug preview observer
    experimental_mutation_logging_observer.dart  # EXPERIMENTAL typed-normal variant
    riverpod_recipe_support.dart            # shared schema, mask, facts, IDs, policy
    debug_payload_encoder.dart              # copied shared conservative encoder
    src/riverpod_observer_core.dart         # internal shared observer mechanics
  test/                                     # controlled in-process ProviderContainer tests
```

`debug_payload_encoder.dart` is copied from
[`../shared/debug_payload_encoder.dart`](../shared/debug_payload_encoder.dart)
and is not exported from `package:logsmith`.

## Installation: root container or root scope only

Install the observer explicitly in the root `ProviderContainer` or root
`ProviderScope`:

```dart
import 'package:logsmith/logsmith.dart';
import 'package:logsmith_recipe_riverpod/logsmith_recipe_riverpod.dart';
import 'package:riverpod/riverpod.dart';

final log = TerminalLogger.singleLine(name: 'riverpod');
final observer = RiverpodLoggingObserver(logger: log);

final container = ProviderContainer(observers: [observer]);

// Flutter: same observer, installed once in the root scope.
// runApp(ProviderScope(observers: [observer], child: const App()));
```

Root-only installation is canonical because Riverpod child containers and
scopes inherit parent observers by concatenating observer lists without
deduplication. Do not install the same observer instance again in a descendant
scope: a deliberate duplicate registration produces duplicate callbacks for
child-owned providers. Additional child-specific observers and any overlap
remain application-owned. Observer lists are constructor-fixed; runtime
enablement, level filtering, pause, and repeat behavior belong to a downstream
logsmith `RuntimeController`, not to a mutable observer control plane.

The recipe is pure Dart. It does not initialize, wrap, or mutate Riverpod
globals and does not create containers or scopes for the application.

## Normal metadata-only observer

`RiverpodLoggingObserver` implements the stable lifecycle callbacks:

- container create/dispose;
- provider add/update/fail/dispose/unmount.

Dispose and unmount remain distinct truthful events: `didDisposeProvider` can
represent rebuild/invalidation cleanup, while `didUnmountProvider` is final
element removal.

Constructor parameters:

- `logger` (required): destination `Logger`. An `AsyncLogger` may offload
  delivery after immutable event acceptance.
- `categories`: immutable `RiverpodCategoryMask`; defaults to
  `const RiverpodCategoryMask.all()`.
- `filter`: synchronous `bool Function(RiverpodLogFacts)` predicate evaluated
  after the mask and before payload encoding; `null` defaults to allow-all.
- `containerIdGenerator` / `providerIdGenerator`: injectable `String Function()`
  generators; defaults generate opaque best-effort-unique process-local IDs.
- `onError`: optional `void Function(Object error, StackTrace stackTrace)`
  reporter for contained failures.

### Categories, messages, and severity

| Category | `riverpod.kind` | Message | Level |
| --- | --- | --- | --- |
| `containerCreate` | `container_create` | `riverpod container created` | `info` |
| `containerDispose` | `container_dispose` | `riverpod container disposed` | `info` |
| `providerAdd` | `provider_add` | `riverpod provider added` | `debug` |
| `providerUpdate` | `provider_update` | `riverpod provider updated` | `debug` |
| `providerFail` | `provider_fail` | `riverpod provider failed` | `error` |
| `providerDispose` | `provider_dispose` | `riverpod provider disposed` | `debug` |
| `providerUnmount` | `provider_unmount` | `riverpod provider unmounted` | `debug` |
| `mutationStart` | `mutation_start` | `riverpod mutation started` | `debug` |
| `mutationSuccess` | `mutation_success` | `riverpod mutation succeeded` | `debug` |
| `mutationError` | `mutation_error` | `riverpod mutation failed` | `error` |
| `mutationReset` | `mutation_reset` | `riverpod mutation reset` | `debug` |

Messages are fixed low-cardinality phrases. Provider values, object
`toString()`, error messages, and high-cardinality data are never interpolated
into messages; types, names, and IDs remain structured attrs.

### Attr schema

Facts live under one nested `riverpod` attr object with stable snake_case keys.

Common provider event keys:

- `kind`: stable event kind from the table above;
- `container_id`: opaque generated container ID;
- `provider_id`: opaque generated provider ID;
- `provider_type`: provider runtime type when available, for example
  `Provider<int>` or `NotifierProvider<Counter, int>`;
- `provider_name`: provider `name` when non-null;
- `family`: boolean family presence;
- `family_argument_type`: runtime type of the family argument when `family` is
  true. Raw family arguments are never emitted.

Container events carry only `kind` and `container_id`.

Provider add events add:

- `value_type`: runtime type of the exposed value (`Null` when null);
- `value_async_phase`: `loading`, `data`, or `error` when the value is an
  `AsyncValue`;
- `value_async_error_type` / `value_async_error_category`: typed inner error
  facts when the value is an `AsyncError`.

Provider update events add both previous and new slots:

- `previous_type`, `new_type`;
- `previous_async_phase`, `new_async_phase` when the value is an `AsyncValue`;
- `previous_async_error_type` / `previous_async_error_category` and
  `new_async_error_type` / `new_async_error_category` for `AsyncError` values.

Provider failure events add `riverpod.error`:

- `type`: runtime type of the thrown error;
- `category`: `error` (Dart `Error`), `exception` (Dart `Exception`), or
  `unknown`.

Mutation metadata may appear on any provider event whose
`ProviderObserverContext.mutation` is non-null (a provider state change caused
by a mutation), and on every experimental mutation event:

- `riverpod.mutation.label`: string mutation label when present;
- `riverpod.mutation.label_type`: runtime type of a non-string label;
- `riverpod.mutation.key_type`: runtime type of a non-null mutation key.

Raw mutation keys and non-string label values are never emitted, and
`toString()` is never called on them.

Normal records are typed/phase metadata only. They never include raw values,
raw family arguments, raw mutation keys, object graphs, automatic `toString()`,
raw error objects, raw error messages, or stack traces. No generation ID is
invented: the `container_id` + `provider_id` pair is the lifecycle correlation
boundary. Riverpod exposes no public element generation token across
rebuild/invalidation, so rebuilds and re-additions under the same container and
provider reuse the same pair.

### Error ownership and `AsyncValue`

`providerDidFail` owns error detail: typed `riverpod.error` facts at `error`
severity. `AsyncError` state updates remain `debug` state-transition records
carrying only phase and typed inner-error facts. One async failure can produce
both an `AsyncValue` update record and a `providerDidFail` record; the recipe
does not attempt hidden causal deduplication because Riverpod exposes no public
causal token. `AsyncError` updates do not extract or attach payload-internal
error objects, messages, or stack traces.

### Update semantics

Observer updates are notification-worthy transitions, not every internal write:
`updateShouldNotify` can suppress callbacks, and mutable state plus
`ref.notifyListeners()` can make previous and new the same object. The observer
logs whatever Riverpod notifies; it does not synthesize suppressed updates and
does not suppress equal-type transitions itself.

### Filtering and failure containment

`RiverpodCategoryMask` is a lightweight immutable bitmask evaluated first. Use
`RiverpodCategoryMask.all()`, `.none()`, `.only({...})`, or `.excluding({...})`.
The synchronous predicate then receives cheap, safe `RiverpodLogFacts`:

- `category` and `kind`;
- `containerId`, `providerId`, `providerType`, `providerName`;
- `isFamily`, `familyArgumentType`;
- typed `value`, `previous`, `newValue`, and `result` summaries (runtime type,
  `AsyncValue` phase, typed async error facts);
- `errorType` / `errorCategory` for failure events;
- `hasMutation`, `mutationLabel`, `mutationLabelType`, `mutationKeyType`.

Returning `false` suppresses the record. Predicate facts never contain raw
values, raw family arguments, raw mutation keys, raw errors, or stack traces.

The observer synchronously evaluates admission, snapshots metadata, performs any
enabled debug encoding, assigns IDs, and calls the composed logger. Category,
predicate, ID-generation, metadata, encoding, sanitization, and logging failures
are contained and reported through `onError` when provided; they never propagate
into Riverpod and never alter provider behavior. Reporter failures are
themselves contained. Predicate failure suppresses the record. Encoding or
sanitizer failure drops only the optional preview detail while preserving safe
metadata. ID-generation failure falls back to a best-effort-unique ID. Logging
failure suppresses that delivery. `AsyncLogger` can offload downstream delivery
after immutable event acceptance.

### Identity and correlation

Container and provider IDs are opaque process-local best-effort-unique values
generated lazily at first observation. Inject generators for deterministic
tests or application-controlled correlation. IDs are never parsed by the recipe
and make no global or cross-process uniqueness claim. Provider identity follows
Riverpod provider equality: equal family provider instances for the same family
and argument share one `provider_id`. The same provider observed in a parent and
child container shares `provider_id` and differs by `container_id`; the pair is
the correlation boundary. Provider IDs are cached for observed provider objects
for the observer's lifetime.

Riverpod may also report internal synthetic providers through ordinary observer
callbacks (for example `_MutationProvider<T>` unmount callbacks when a container
with mutations is disposed). The stable observer reports these truthful
callbacks using the same schema.

## Debug preview observer

`DebugRiverpodLoggingObserver` is a separate stable variant with the same
categories, schema, severity mapping, mask, predicate, IDs, and containment. It
adds bounded, redacted previews through the shared conservative
`DebugPayloadEncoder` (defaults: depth 4, 32 entries, 1024 string characters,
1024 binary bytes; markers `<truncated>`, `<cycle>`, `<redacted>`):

- provider add: `value_preview`;
- provider update: `previous_preview` and `new_preview`;
- `AsyncValue` values are phase-aware:
  - loading: no payload preview;
  - data: `*_preview` recursively encodes the inner value;
  - error: no `*_preview`; typed facts remain in normal attrs, and
    `*_async_message_preview` is added only when a caller-supplied sanitizer
    returns a value;
- `providerDidFail`: `riverpod.error.message_preview` only when a caller
  supplies `errorMessageSanitizer`; the sanitizer result is bounded by the
  shared encoder. Without a sanitizer, no message preview is emitted.
- Custom objects become type-only strings such as `'<MyState>'`; `toString()`
  is never called. Maps/iterables are snapshotted synchronously, cycle
  protected, bounded, and recursively redact sensitive keys.

Debug error records pass original framework-supplied stack traces only through
`Logger.log(stackTrace:)` and leave `Logger.log(error:)` empty. Normal records
omit stack traces. `AsyncError` update records never attach payload-internal
stack traces; the explicit `providerDidFail` callback is the error-detail
channel. Applications remain responsible for deciding whether debug output is
appropriate for their threat model.

```dart
final debugObserver = DebugRiverpodLoggingObserver(
  logger: log,
  errorMessageSanitizer: (error, stackTrace) {
    // Caller-supplied sanitization: remove paths, URLs, and secrets.
    return 'provider failure: ${error.runtimeType}';
  },
);
```

## Experimental mutation variant

**Risk warning:** Riverpod documents mutations as experimental and warns that
the API may change in a breaking way without a major version bump. Treat the
minor-version breakage risk as explicit.
`ExperimentalMutationLoggingObserver` imports
`package:riverpod/experimental/mutation.dart` and is intentionally not exported
from `logsmith_recipe_riverpod.dart`; import it explicitly:

```dart
import 'package:logsmith_recipe_riverpod/experimental_mutation_logging_observer.dart';
import 'package:riverpod/experimental/mutation.dart';
```

This is a separate typed-normal variant. It emits only mutation lifecycle
records: `mutation_start`, `mutation_success`, `mutation_error`, and
`mutation_reset`. Start/success/reset use `debug`; error uses `error`.

Mutation records carry:

- `kind`, `container_id`, `provider_id`;
- `mutation`: `label` (string labels only), `label_type` (non-string labels),
  and `key_type` (non-null keys) — raw key data is never emitted;
- on success: `result_type`, plus `result_async_phase` and typed async error
  facts when the result is an `AsyncValue`;
- on error: `riverpod.error` typed facts (`type`, `category`).

`provider_id` identifies Riverpod's synthetic mutation provider for
correlation; provider type/name/family metadata are omitted because mutations
run through an internal synthetic provider rather than an application provider.
Records are typed metadata only: no previews, raw values, raw error objects,
messages, or stack traces. There is no compile-checked mutation-debug variant;
copy the shared encoder into this file if debug previews are needed.

To log provider/container lifecycle as well, install `RiverpodLoggingObserver`
(or `DebugRiverpodLoggingObserver`) alongside the mutation observer in the root
container/scope. The stable observer ignores mutation-only categories and
records `riverpod.mutation` metadata on provider events caused by a mutation.

## Version evidence and limitations

- Exact tested dependency: `riverpod: 3.5.0` (pure Dart, Dart SDK `^3.12.0`
  floor, compatible with logsmith's `^3.13.2`).
- The recipe uses `didCreateProviderContainer`, `didDisposeProviderContainer`,
  and `didUnmountProvider`, which Riverpod added in the 3.3.x line; the exact
  tested surface is 3.5.0.
- Riverpod 3.5.0 does not notify observers for a future completing after
  disposal and does not call `providerDidFail` merely because a provider was
  disposed before its first value.
- `ProviderObserverContext.mutation` is read as public context metadata without
  importing the experimental library; typed mutation callback overrides require
  the experimental import.
- No Flutter helper, Flutter CI, browser claim, or external service dependency
  is included.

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

Tests use controlled in-process `ProviderContainer` instances and make no
external network calls.
