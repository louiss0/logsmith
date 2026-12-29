# Bloc integration recipe

Copyable, application-owned, pure-Dart `BlocObserver` recipe for logsmith,
verified against `bloc: 9.2.2` on the Dart VM. It is recipe code, not a
published integration package and not public `logsmith` core API. Canonical
recipe documentation lives in
[`../../README.md#bloc-recipe`](../../README.md#bloc-recipe).

```text
example/recipes/bloc/
  pubspec.yaml                          # exact bloc: 9.2.2 recipe package
  lib/
    logsmith_bloc_observer.dart         # normal typed-metadata variant
    logsmith_bloc_debug_observer.dart   # explicit debug payload variant
    debug_payload_encoder.dart          # copy of the shared encoder
  test/                                 # controlled in-process tests, no network
```

The recipe depends only on pure-Dart `package:bloc` and
`package:logsmith/logsmith_core.dart`; `flutter_bloc` and Flutter are not
required. Copy the three `lib/` files together into an application or
monorepo to own and adapt the recipe.

## Installation

The recipe never mutates the global `Bloc.observer` slot. Install the observer
explicitly before constructing the blocs or cubits that should be observed:

```dart
import 'package:bloc/bloc.dart';
import 'package:logsmith/logsmith_core.dart';

import 'logsmith_bloc_observer.dart';

final log = CallbackLogger((record) => print(record.message));

Bloc.observer = MultiBlocObserver(
  observers: [Bloc.observer, LogsmithBlocObserver(logger: log)],
);
```

`MultiBlocObserver` is Bloc's first-party composition helper. Tests that
install an observer should save and restore `Bloc.observer` in their own
harness.

Installation timing: in `bloc` 9.2.2 each `BlocBase` captures `Bloc.observer`
into a final field during construction, so installation only observes
instances constructed afterwards. Pre-existing blocs and cubits are excluded,
not retroactively observed. `onCreate` runs from the `BlocBase` constructor
before subclass field initializers complete, so predicates and payloads should
not assume derived subclass fields are initialized yet.

## Normal variant: `LogsmithBlocObserver`

Implements `onCreate`, `onEvent`, `onTransition`, `onChange`, `onDone`,
`onError`, and `onClose`. All categories emit by default, and `transition` and
`change` are intentionally distinct records with no hidden deduplication. There
is no synthetic initial transition or change, no automatic handler duration,
and no hidden ordering inference.

```dart
final observer = LogsmithBlocObserver(
  logger: log,
  mask: const BlocObservationMask(event: false, change: false),
  predicate: (observation) =>
      observation.kind != BlocObservationKind.done ||
      observation.blocType != 'ChattyBloc',
  onFailure: (failure) => stderr.writeln(failure.stage),
);
Bloc.observer = observer;
```

### Volume control

- `BlocObservationMask` is an immutable category selection with every category
  enabled by default. `BlocObservationMask.all` and `BlocObservationMask.none`
  are provided. There is no sampling and no mutable observer control plane.
- `predicate` is one synchronous pre-encoding check that runs after the mask
  and before payload encoding or ID assignment. It receives a `BlocObservation`
  with the callback `kind`, the live `bloc` instance and its runtime type, the
  `event`, `transition`, `change`, `initialState`, `currentState`, `nextState`,
  `error`, and `stackTrace` where applicable, plus `eventType` and
  `carriesError` helpers.
- Returning `false` suppresses the record. Throwing suppresses the record too:
  the failure is contained and reported through `onFailure`.
- Dynamic level/off/pause/repeat behavior belongs to logsmith's
  `RuntimeController` downstream. Wrap the logger passed to the observer, for
  example `ControlledLogger(log, controller: controller)`.

### Schema

All facts live under the nested `bloc` attr. Keys that do not apply to a
callback are absent; no other attrs are added.

| Callback | `bloc` facts | Level | Message |
| --- | --- | --- | --- |
| `onCreate` | `kind: create`, `bloc_type`, `bloc_id`, `initial_state_type` | `info` | `bloc created` |
| `onEvent` | `kind: event`, `bloc_type`, `bloc_id`, `event_type`, `event_object_id` | `debug` | `bloc event added` |
| `onTransition` | `kind: transition`, `bloc_type`, `bloc_id`, `event_type`, `event_object_id`, `current_state_type`, `next_state_type` | `debug` | `bloc transition` |
| `onChange` | `kind: change`, `bloc_type`, `bloc_id`, `current_state_type`, `next_state_type` | `debug` | `bloc state changed` |
| `onDone` (success) | `kind: done`, `bloc_type`, `bloc_id`, `event_type`, `event_object_id` | `debug` | `bloc event handler completed` |
| `onDone` (error) | `kind: done`, `bloc_type`, `bloc_id`, `event_type`, `event_object_id`, `error_type`, `error_category` | `error` | `bloc event handler failed` |
| `onError` | `kind: error`, `bloc_type`, `bloc_id`, `error_type`, `error_category` | `error` | `bloc error reported` |
| `onClose` | `kind: close`, `bloc_type`, `bloc_id` | `info` | `bloc closed` |

- `bloc_type`, `*_state_type`, `event_type`, and `error_type` are runtime type
  names. `event_type` is present only when the callback carries a non-null
  event.
- `error_category` is a closed vocabulary derived from the Dart type
  hierarchy: `error` for `Error`, `exception` for `Exception`, and `object`
  for anything else.
- Messages are fixed low-cardinality phrases. Identity, types, and values stay
  in attrs.
- Normal records never call `toString()` on events, states, or errors, never
  copy object graphs, and never pass `error:` or `stackTrace:` to the logger.
  Raw error objects, error messages, and stack traces are absent.
- `onError` and error-carrying `onDone` are distinct semantic records and are
  never deduplicated: one uncaught handler error produces both. `onDone` can
  carry `event_object_id`; `onError` cannot identify the triggering event.

### Identity and limitations

`bloc_id` and `event_object_id` are opaque process-local best-effort-unique
strings generated by injectable `blocIdGenerator` and `eventObjectIdGenerator`
functions. The default `ProcessLocalBlocIdGenerator` combines a random
per-instance prefix with a monotonic counter. Pass `.next` as the generator:

```dart
final observer = LogsmithBlocObserver(
  logger: log,
  blocIdGenerator: () => 'bloc-${counter++}',
  eventObjectIdGenerator: () => 'event-${counter++}',
);
```

- IDs are assigned lazily at the first admitted observation of a bloc or event
  object, after the mask and predicate. A suppressed earlier callback does not
  prevent a later callback from assigning an ID.
- IDs are stored with `Expando` on the observer's own `BlocIdentityRegistry`.
  Each observer instance owns its registry, so two installed observers assign
  independent IDs to the same object.
- Event identity is object identity, not value equality. Reused event objects
  and const-canonicalized instances intentionally share one ID; equal-but-
  distinct objects receive distinct IDs. The same object ID propagates across
  `onEvent`, `Transition`, and `onDone`.
- This is event-object correlation, not submission correlation or a handler
  operation ID. Transformer-dropped or reshaped submissions may have no
  completion, and one event object submitted twice shares one ID.
- `onChange` does not gain inferred event identity because Bloc does not expose
  the triggering event to it. There is no hidden ordering inference.
- Values `Expando` cannot key on receive no event object ID: `null`, strings,
  numbers, booleans, and records. FFI pointers are also unsupported and are
  contained as identity failures. Those events still log `event_type` and
  category metadata.
- ID generation and storage failures are contained: the record is still
  emitted without the affected ID and the failure is reported through
  `onFailure`.
- IDs carry no semantic meaning, ordering, global uniqueness, or cross-process
  identity.

### Failure containment

Predicate, identity, and logging failures never propagate back into Bloc and
never change event processing, state emission, or close behavior. Each
contained failure is reported to the optional `onFailure` hook as a
`BlocObserverFailure` with `stage` (`observation`, `predicate`, `identity`,
`encoding`, `errorPreview`, or `logging`), `error`, `stackTrace`, `kind`, and
`blocType`. A throwing failure hook is itself contained. Observer callbacks
run synchronously on Bloc's call path; wrap the destination logger in
`AsyncLogger` if delivery should be offloaded after immutable record
acceptance.

## Debug variant: `LogsmithBlocDebugObserver`

Copy `logsmith_bloc_observer.dart`, `logsmith_bloc_debug_observer.dart`, and
the shared `debug_payload_encoder.dart` together. The debug observer keeps the
normal schema, messages, severity, mask, predicate, identity, and failure
policy, and adds bounded, redacted payload previews for every callback-carried
slot:

| Callback | Added `bloc` payload slots |
| --- | --- |
| `onCreate` | `initial_state` |
| `onEvent` | `event` |
| `onTransition` | `event`, `current_state`, `next_state` |
| `onChange` | `current_state`, `next_state` |
| `onDone` | `event` |
| `onError`, `onClose` | none |

Each slot is encoded synchronously at callback time with
`DebugPayloadEncoder` (default bounds: depth 4, 32 entries per map or
iterable, 1024-character strings, 1024-byte binary previews; markers
`<truncated>`, `<cycle>`, `<redacted>`; recursive case-insensitive redaction
for authorization, cookie/set-cookie, token, secret, password, credential, and
API-key keys). Only already materialized simple values are encoded. Custom
objects such as typical Bloc event and state classes become type-only strings
such as `'<CounterState>'`; `toString()` is never called. To encode custom
values, copy the recipe and convert them explicitly before encoding.

```dart
final observer = LogsmithBlocDebugObserver(
  logger: log,
  // Optional: the only way error message previews can appear.
  errorPreviewSanitizer: (error) => error is FormatException ? error.message : null,
  onFailure: (failure) => stderr.writeln('${failure.stage}: ${failure.error}'),
);
```

- Encoding failure drops only that optional payload slot; safe metadata and
  other slots remain, and the failure is reported with stage `encoding`.
- Error-carrying records pass the original framework `StackTrace` only through
  `stackTrace:` and leave `error:` empty. Raw error objects and messages are
  never copied.
- `error_message_preview` appears only when a caller-supplied
  `errorPreviewSanitizer` returns a string. Without one, previews are omitted.
  Returned previews are bounded with the encoder's string limit and
  `<truncated>` marker. Sanitizer failures omit the preview, are contained, and
  are reported with stage `errorPreview`.
- Debug output is verbose and may contain application payload data. Decide
  explicitly whether it fits your threat model and redaction requirements.

## Verification

From the repository root:

```sh
dart run tool/run_recipe_lanes.dart
```

The runner resolves `bloc` for this package (`dart pub get`), prints the
resolved version, and runs `dart analyze` and `dart test` in
`example/recipes/bloc/`. Tests are controlled in-process Bloc/Cubit tests with
no network access. They cover installation timing and composition, every
callback, severity and schema mapping, mask and predicate behavior, predicate
failure containment, identity assignment, reuse, correlation, unsupported
values, generator injection, debug payload encoding, redaction, bounds,
synchronous snapshots, encoding failure containment, stack trace and error
preview policy, and the documented `bloc` 9.2.2 version evidence.
