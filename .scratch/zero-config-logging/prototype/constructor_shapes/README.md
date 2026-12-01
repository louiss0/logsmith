# Throwaway prototype: zero-config constructor shapes

**Status:** throwaway design evidence, not production API.

Question: what is the smallest Dart constructor surface that makes `Logger.singleLine()` emit static themed terminal output while preserving explicit handler injection and a self-documenting `Logger.silent` escape?

Run:

```sh
dart run .scratch/zero-config-logging/prototype/constructor_shapes/constructor_shapes.dart
```

## Candidates

### A. Nullable handler list

```dart
factory Logger.singleLine({
  String? name,
  List<Handler>? handlers,
}) => handlers == null
    ? Logger._defaultTerminal(name: name)
    : Logger._explicit(name: name, handlers: handlers);

factory Logger.silent({String? name}) =>
    Logger._explicit(name: name, handlers: const []);
```

Call sites:

```dart
Logger.singleLine()                              // default terminal output
Logger.singleLine(handlers: [terminalHandler])   // explicit pipeline
Logger.singleLine(handlers: const [])            // technically silent
Logger.silent()                                  // clearly silent
```

Consequences:

- Existing explicit-handler call sites still compile unchanged.
- Omission and explicit empty are distinguishable: omission is `null`; explicit empty is a non-null empty list.
- `handlers: null` also compiles and means omission/default. That is idiomatic Dart null-configuration style, but it is less precise than a true three-state type.
- The public parameter type widens from `List<Handler>` to `List<Handler>?`, even though the stored `handlers` property can remain non-null.
- Interface stays small: one familiar parameter plus one self-documenting silent constructor.

### B. Constructor separation

```dart
factory Logger.singleLine({String? name});                 // no handlers parameter
factory Logger.withHandlers({
  String? name,
  required List<Handler> handlers,
});
factory Logger.silent({String? name});
```

Call sites:

```dart
Logger.singleLine()
Logger.withHandlers(name: 'billing', handlers: [terminalHandler])
Logger.silent()
```

Consequences:

- Type-clean: no null-as-omission and no fake sentinel.
- Very explicit interface; the simple constructor is genuinely simple.
- Breaks every existing `Logger.singleLine(handlers: [...])` call site unless a compatibility alias is kept.
- Pushes users who need one custom handler into a different constructor name, increasing vocabulary.
- Poor fit for the chosen v1.1 compatibility horizon.

### C. Type-compatible sentinel list

```dart
class DefaultHandlersSentinel implements List<Handler> {
  const DefaultHandlersSentinel();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('not a real list');
}

const defaultHandlersSentinel = DefaultHandlersSentinel();

factory Logger.singleLine({
  List<Handler> handlers = defaultHandlersSentinel,
}) { ... }
```

Call sites are the same as the current API:

```dart
Logger.singleLine()
Logger.singleLine(handlers: [terminalHandler])
Logger.singleLine(handlers: const [])
Logger.silent()
```

Consequences:

- Precisely distinguishes omission, explicit empty, and explicit non-empty while keeping `handlers` non-nullable.
- Technically compiles: `noSuchMethod` satisfies the large `List` interface.
- Non-idiomatic and hostile to future maintainers: a fake `List` exists only to exploit constructor default mechanics.
- The private sentinel can leak into generated documentation or debugger output even if it never escapes into runtime state.
- High implementation complexity for a distinction the nullable-list shape already provides well enough.

### D. Explicit opt-out boolean

```dart
factory Logger.singleLine({
  List<Handler> handlers = const [],
  bool useDefaultHandlers = true,
}) { ... }
```

Call sites:

```dart
Logger.singleLine()
Logger.singleLine(handlers: [terminalHandler])
Logger.singleLine(useDefaultHandlers: false)  // silent
Logger.silent()
```

Consequences:

- Omission can mean default while explicit empty can remain silent only when paired with the boolean.
- Two interacting booleans/lists create invalid or ambiguous states that need runtime validation.
- The opt-out is public noise: Dart rejects private named non-field parameters, so the switch cannot be hidden in the public constructor signature.
- `Logger.silent()` can hide the switch internally, but then the public boolean is unnecessary surface area.

## Dart facts checked by the evidence files

- Const empty lists are canonicalized: `identical(const [], const [])` is `true`, so `const []` cannot distinguish omission from an explicit empty list.
- Dart rejects private named non-field parameters such as `_useDefaultHandlers` in a public constructor.
- A `noSuchMethod` sentinel implementing `List<Handler>` does analyze cleanly, which makes Candidate C technically possible but not necessarily advisable.

Evidence files are in `evidence/`.

## Prototype verdict and human reaction

Initial agent assessment: the nullable handler list is the best v1.1 compatibility candidate: it keeps the interface small, preserves existing explicit-handler source compatibility, distinguishes omission from explicit empty in practice, and lets `Logger.silent()` be the readable no-output spelling. The sentinel shape is more exact but too tricky for a public library; constructor separation is cleaner in a vacuum but potentially breaking; the boolean shape adds noise and ambiguity.

Human reaction (2026-11-30): **constructor separation is the preferred ideal end-state, but the nullable handler list is an acceptable fallback when v1.1 compatibility is weighed.** `handlers: null` meaning omission/default is acceptable if documented. `handlers: const []` may remain silent but should be treated as the non-obvious spelling; `Logger.silent()` should be the readable no-output spelling.
