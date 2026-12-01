# Decide extensibility and composition without public handlers

Type: grilling
Status: resolved
Blocked by: 02

## Question

Decide how advanced users extend v2 logging once Handler is internal: whether they implement the shared `Logger` interface, use public formatting/sink utilities, compose loggers for fan-out, wrap loggers for async delivery, or use a documented custom-output escape hatch. Determine whether `Emitter`, `Record`, sinks, or stream policies remain public.

## Comments

- 2026-12-01 round 1: The user chose `CompositeLogger`, `AsyncLogger`, public `Record` + serialization utilities, and `CallbackLogger`.
- 2026-12-01 round 2: The user chose attempt-all-children composite behavior, non-empty/nestable composites, drop-oldest async backpressure, and contained callback failures.
- 2026-12-01 round 3: The user chose no wrapper name overriding, locked the proposed async/callback surfaces, and chose serialization utilities rather than pipeline assembly. The complete contract was then confirmed.

## Answer

v2 extensibility uses four controlled seams:

1. **Controlled inheritance**: advanced users may write `final/base/sealed class CustomLogger extends Logger` and implement `log`/`withAttrs` under the shared contract.
2. **Composition**: `CompositeLogger(List<Logger>)` provides ordered fan-out. The list must be non-empty; nesting is allowed. Every child is attempted even if another child fails. `withAttrs` derives every child. `flush()`/`close()` attempt every child that exposes equivalent lifecycle operations. Composite does not override child logger names.
3. **Asynchronous delivery**: `AsyncLogger(Logger inner, {int capacity = 1024, AsyncErrorHandler? onError})` wraps any logger with a bounded queue. Capacity must be positive. A full queue drops the oldest event and reports the drop. Fatal records drain synchronously before returning. `flush()` drains queued events; `close()` drains and closes the inner logger where possible. Async does not override the inner logger name.
4. **Custom output**: `CallbackLogger(void Function(Record record) callback, {String? name, CallbackErrorHandler? onError})` is the small custom-output adapter. The callback receives immutable structured `Record`s. Callback exceptions are output failures: reported through `onError` or the default diagnostic path, never propagated through `log`. `withAttrs` preserves callback and error behavior while adding persistent attrs.

Public/internal boundary:

- `Record` remains public structured domain data.
- Serialization utilities remain public for advanced users as Record serialization utilities supporting the package formats.
- `Handler`, sink types, and `StreamPolicy` become internal implementation machinery rather than user-assembled pipeline API.
- Error handler typedefs may be use-case-specific (`FileErrorHandler`, `AsyncErrorHandler`, `CallbackErrorHandler`) even when their function shapes are similar.

Verification evidence:

- Decision was checked against the resolved shared-interface ticket and v1 `AsyncHandler`/sink behavior.
- No production `lib/` implementation was changed.

Commit pointer: resolution recorded in the commit that resolves this ticket.
