# Visual scopes

Visual scopes represent named operational lifetimes. They are explicit objects with identity, membership, and lifetime, and they are distinct from structural attr grouping and from timers. Scope APIs are portable and exported from `package:logsmith/logsmith_core.dart` (and re-exported by `package:logsmith/logsmith.dart`).

```dart
import 'package:logsmith/logsmith_core.dart';

void main() {
  final log = CallbackLogger((record) {
    // record.attrs carries logsmith.scope identity and lifecycle facts.
  }, name: 'checkout');

  // Manual lifetime: ends only through explicit end/cancel.
  final scope = log.startScope('checkout', attrs: {'order_id': 'ord-1'});
  scope.info('payment started', attrs: {'amount': 42});
  scope.end(attrs: {'rows': 3});

  // Lexical synchronous lifetime.
  log.scope('import', (scope) {
    scope.info('reading rows');
  });

  // Lexical asynchronous lifetime.
  await log.scopeAsync('sync', (scope) async {
    scope.info('uploading');
  });
}
```

`example/visual_scopes.dart` is a runnable, compile-checked version covering manual and lexical scopes, nesting and interleaving, outcome behavior, terminal breadcrumb rendering, structured identity, and timer interaction.

## Public API

```dart
abstract base class ScopeLogger extends Logger {
  void end({Map<String, Object?> attrs});
  void cancel({Map<String, Object?> attrs});
  @override
  ScopeLogger withAttrs(Map<String, Object?> attrs);
}

extension VisualScopeOperations on Logger {
  ScopeLogger startScope(String label, {Map<String, Object?> attrs});
  T scope<T>(
    String label,
    T Function(ScopeLogger scope) body, {
    Map<String, Object?> attrs,
  });
  Future<T> scopeAsync<T>(
    String label,
    Future<T> Function(ScopeLogger scope) body, {
    Map<String, Object?> attrs,
  });
}
```

`ScopeLogger` is a `Logger` base class: external subclasses must themselves be `base`, `final`, or `sealed`, matching the `Logger` inheritance rules. Built-in scope loggers are returned by the extension methods.

- `startScope(label, {attrs})` starts a manual scope, emits its `begin` lifecycle record, and returns the `ScopeLogger` handle.
- `scope(label, body, {attrs})` runs a lexical synchronous scope and returns the callback result unchanged.
- `scopeAsync(label, body, {attrs})` runs a lexical asynchronous scope and completes with the callback result unchanged.
- `ScopeLogger.end({attrs})` ends a manual scope with the `success` outcome and emits its `end` record.
- `ScopeLogger.cancel({attrs})` ends a manual scope with the explicit `cancelled` outcome.
- `ScopeLogger.withAttrs(attrs)` returns a derived scope logger that preserves identity, membership, and lifetime while adding persistent attrs. The original scope logger is not mutated.

## Explicit membership and propagation

Scopes are explicit objects. There is no hidden zone or global propagation:

- logging through the original parent logger does not automatically join a child scope;
- records logged through a scope logger belong to that scope and carry its stable membership identity;
- nested scopes are created by calling `startScope` on a `ScopeLogger`; calling `startScope` on any other logger creates an independent root scope;
- `withAttrs` on a scope preserves membership while adding attrs;
- the original logger and independent scope loggers are unaffected by derivation.

Nested scopes carry `parent_id` (the parent scope's `id`), an ordered `path` from the root scope to the current scope, and a one-based `depth` (`path.length`). Root scopes omit `parent_id` and have depth `1`.

A nested child scope inherits the underlying logger pipeline's persistent attrs and its own start attrs. It does not implicitly inherit the parent scope's start attrs; parent relationship is explicit through `parent_id`, `path`, and `depth`.

## Lifetime and outcomes

Manual scopes end only through explicit `end` or `cancel`. The first terminal outcome wins: later `end` or `cancel` calls are harmless no-ops and emit no additional records.

Lexical scopes end in finally-like boundaries:

- `scope` ends when the callback returns. A `Future` returned from the synchronous callback is only a returned value, so the scope ends immediately; use `scopeAsync` to end when a future settles.
- `scopeAsync` ends when the future returned by the callback settles.
- Normal completion ends with the `success` outcome.
- A thrown error or failed future ends the scope with the `failure` outcome, attaches the error and stack trace as ordinary `Record` error/stack metadata, and then rethrows or completes with the original error and stack unchanged.
- Automatic lifecycle emission in lexical forms is contained: a logging failure cannot replace the callback result or mask the callback's original error. Contained failures are reported through the fallback diagnostic path.

Cancellation is explicit and finalizes only the scope lifecycle records; it never cancels application work. There is no timeout, hidden close, garbage-collection finalization, or close-time cancellation. A manual scope remains active until an explicit `end` or `cancel`, and a scope logger remains a valid logger carrying its stable identity after its scope ends.

## Record schema

Scope facts live under the reserved nested attr object `logsmith.scope`.

Both lifecycle records carry:

- `id`: opaque deterministic scope identity such as `scope-1`;
- `parent_id`: present only when nested;
- `path`: ordered label path from the root scope to the current scope;
- `depth`: one-based length of `path` (`1` at the root);
- `phase`: `begin` or `end`.

`end` records additionally carry:

- `outcome`: fixed `success`, `failure`, or `cancelled`;
- `duration`: typed Dart `Duration` measured from scope start to terminal outcome.

`end` records repeat all identity fields so each terminal record is self-contained even when asynchronous delivery drops, filters, or reorders the `begin` record.

Member records logged through a scope logger carry stable membership identity under `logsmith.scope`: `id`, `parent_id` when nested, `path`, and `depth`. Membership records intentionally omit lifecycle-only `phase`, `outcome`, and `duration`; those fields appear only on `begin`/`end` lifecycle records.

Scope IDs are opaque deterministic sequence values unique within one scope family: `scope-1`, `scope-2`, and so on. A scope family is one logger instance together with the scope loggers derived from it; nested scopes share their parent's family and sequence. Independent logger instances have independent sequences. The `scope-` prefix keeps scope IDs distinct from timer IDs (`timer-1`, `timer-2`, ...) in the same composed pipeline.

## Severity and lifecycle messages

Lifecycle severity is semantic:

| Lifecycle | Level | Outcome | Message |
| --- | --- | --- | --- |
| begin | `Level.info` | — | `scope started: <label>` |
| successful end | `Level.success` | `success` | `scope completed: <label>` |
| failure end | `Level.error` | `failure` | `scope failed: <label>` |
| cancelled end | `Level.warning` | `cancelled` | `scope cancelled: <label>` |

Failure details use normal `Record` error/stack metadata rather than duplicated payload strings.

## Attrs and reserved `logsmith` structure

Start attrs passed to `startScope`, `scope`, or `scopeAsync` carry forward to member records and to the terminal record. End/cancel attrs deep-merge over start attrs using the universal recursive map merge rules shared by every attr layer. Call-site attrs on member records override persistent scope attrs, and `withAttrs` derived attrs deep-merge in order.

The `logsmith` namespace is reserved for system-emitted structure such as `logsmith.scope` and `logsmith.timer`. Caller attrs cannot overwrite it:

- top-level `logsmith` keys in scope start, end, or cancel attrs are ignored;
- top-level `logsmith` keys passed to `ScopeLogger.withAttrs` are ignored;
- member records always carry the scope's system `logsmith.scope` membership payload, replacing any caller-supplied `logsmith.scope` value;
- other system `logsmith.*` payloads arriving on member records, such as delegated `logsmith.timer` lifecycle facts, are preserved at the top level;
- grouped logger attrs are always nested beneath the group path, so grouping attrs cannot replace top-level `logsmith` structure.

Callers should not construct top-level `logsmith` attrs directly; scope and timer APIs own that namespace.

## Terminal rendering

Terminal text renders scope records with compact breadcrumb paths, depth indentation, and explicit begin/end markers:

- member records show a bracketed breadcrumb such as `[checkout]` or `[checkout › payment]`;
- begin records show `── begin <breadcrumb> ──`;
- end records show `── end <breadcrumb> · <outcome> · <duration> ──` with adaptive compact duration text;
- depth indentation adds two spaces per level beyond the root to every rendered line of the record (depth `1` has no indent, depth `2` has two spaces);
- the reserved `logsmith.scope` payload is intentionally not repeated as flattened `logsmith.scope.*` attrs because the breadcrumb, indentation, and marker already carry that identity in the compact append-only presentation; other system payloads such as `logsmith.timer` keep their normal flattened terminal rendering.

Breadcrumbs are the source of truth when asynchronous scopes interleave. Append-only output cannot honestly keep concurrent scopes physically contiguous without buffering or live redraw, so logsmith never draws false tree-contiguity connectors (`├`, `└`, `│`); correct membership takes precedence over contiguous visual grouping. Contiguous live nested blocks remain out of scope for this feature wave.

Structured formats preserve the nested `logsmith.scope` identity. Machine/JSON formats retain integer-microsecond durations; text and logfmt keep their normal dotted-key flattening behavior. File text serializers are unaffected.

## Time source and delivery

Durations and outcomes are computed synchronously before the immutable terminal record enters delivery, so `AsyncLogger` may delay or reorder delivery but never changes a measured scope duration.

When the originating logger pipeline has timer capability (for example `TimerLogger`, including through grouping or scope derivation), a scope measures duration with that timer family's `TimeSource`. Tests can therefore use `ManualTimeSource` for deterministic scope durations. Pipelines without timer capability use a system monotonic time source. Wall-clock `Record.time` remains governed by the existing logging pipeline.

Scope lifecycle records are ordinary records for level filtering, pause/replay, and repeat coalescing: suppressed delivery does not alter scope state, and paused delivery never pauses a scope's measured lifetime.

## Timer capability delegation

`ScopeLogger` delegates the internal timer capability seam. When the originating logger is timer-capable, timer operations work through scope loggers:

- `startTimer`, `endTimer`, `cancelTimer`, `startOperation`, `time`, and `timeAsync` are available on `ScopeLogger`;
- named timer and scoped operation lifecycle records are emitted through the scope logger, so they carry the scope's existing `logsmith.scope` membership alongside top-level `logsmith.timer` facts;
- timer family state, ID sequences, label lookup, and time source are shared through derivations such as `scope.withAttrs(...)` and `scope.withGroup(...)`.

A scope whose pipeline has no timer capability throws the documented `StateError` for timer operations. Grouping and scope combinations preserve both grouped attrs under the group path and scope membership plus timer payloads at top level.

## Relationship to grouping and timers

- Structural attr grouping is nested-map construction with no operational lifetime or visual grouping semantics. Visual scopes use the same structural representation under the reserved `logsmith.scope` namespace.
- Timers measure named lifetimes and scoped operations under `logsmith.timer`. Scoped operation timers do not create visual scope membership; they carry membership only when started through a scope logger.
- Visual scopes own `logsmith.scope` identity, lifecycle records, outcomes, and terminal breadcrumb presentation.

## Related guides

- [Timers](timers.md) covers named timers and scoped operation timers.
- [Structural attr grouping](grouping.md) is nested-map construction with no operational lifetime.
- [Testing with record capture and deterministic time](testing.md) covers `ManualTimeSource` and deterministic scope durations.
- [Migrating from v2 to v3](../migration-v2-to-v3.md) shows scope composition examples.
- `example/visual_scopes.dart` and `example/migration/timer_scope_composition.dart` are runnable, compile-checked examples.
