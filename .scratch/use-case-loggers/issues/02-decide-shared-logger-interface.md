# Decide the shared Logger interface

Type: grilling
Status: resolved
Blocked by: 01

## Question

Decide the exact shared `Logger` interface for v2: level methods and generic `log`, `withAttrs` behavior and return type, whether custom user implementations are supported, whether the interface is sealed or open, how Records are created, and which implementation details must not leak into the interface.

## Comments

- 2026-12-01: Claimed the ticket and inspected the v1 `Logger`, `Record`, level, attr, spec, glossary, and ADR context.
- 2026-12-01 round 1: The user chose controlled inheritance for custom implementations, a tiny primitive core plus package-supplied level convenience methods, immutable child loggers from `withAttrs`, and delegated the Record boundary.
- 2026-12-01 round 2: The user accepted Dart's controlled-inheritance mechanics, kept all seven existing levels plus custom levels, chose plain `Logger` return typing with covariant narrowing, and delegated the exact primitive `log` signature.
- 2026-12-01 round 3: The user chose to expose logger `name`, validate attrs at method boundaries, forbid output failures from escaping `log`, and keep caller/isolate/zone configuration in concrete constructors.
- 2026-12-01 round 4: The user chose raw abstract `log` over a template-method pipeline, required `withAttrs` to preserve all implementation configuration, confirmed null as structured null, and initially chose a non-null name contract.
- 2026-12-01 round 5: After stress-testing unnamed loggers, the user revised the name contract to `String?`; chose immutable attr snapshots; chose automatic current-stack capture when `error` is supplied without `stackTrace`; and confirmed uniform forwarding level methods.
- 2026-12-01: The user confirmed the complete proposed contract as the shared understanding.

## Answer

The v2 shared logger type is an **abstract base class** with a small behavioral interface:

```dart
abstract base class Logger {
  Logger({this.name});

  /// Optional logger identity. Unnamed is a legitimate state.
  final String? name;

  /// Primitive logging operation. Also supports custom levels.
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  });

  /// Returns an immutable derived logger with additional persistent attrs.
  Logger withAttrs(Map<String, Object?> attrs);
}
```

Package-exported extension methods provide `trace`, `debug`, `info`, `success`, `warning`, `error`, and `fatal`. Every level convenience method accepts the same optional `attrs`, `error`, and `stackTrace` parameters and forwards unchanged to generic `log`. These extension methods are conveniences, not override points.

Custom implementations use controlled inheritance:

```dart
final class MemoryLogger extends Logger {
  MemoryLogger({super.name});

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    // custom behavior
  }

  @override
  MemoryLogger withAttrs(Map<String, Object?> attrs) {
    // preserve implementation and configuration
  }
}
```

Custom loggers must extend `Logger` and be marked `base`, `final`, or `sealed`; they cannot merely implement the interface from another library. They implement only `log` and `withAttrs`; `name` is inherited through the base constructor. Implementations may narrow the `withAttrs` return type.

Behavioral contract:

- Attrs are validated, normalized, copied, and snapshotted at the method boundary.
- `null` is an explicit structured value distinct from absence; it is not an attr-removal protocol.
- Later `withAttrs` attrs override earlier persistent attrs; call-site attrs override persistent attrs.
- `withAttrs` changes only persistent attrs. It must preserve implementation, destination, rendering kind, output format, name, capture configuration, routing, delivery behavior, and other concrete configuration.
- If `error` is supplied without `stackTrace`, the logger captures the current stack at the logging call. If `stackTrace` is supplied, it is used exactly as supplied. Neither value is otherwise inferred from the other.
- Output and sink failures must not escape `log`; invalid arguments may throw programmer errors.
- `void log` means the event was accepted by the logger. It is not, by itself, a durability or flush guarantee.
- All seven existing level conveniences remain, and `Level.custom` remains usable through generic `log`.

Record boundary:

- `Record` remains public structured domain data, but it is not part of the `Logger` method interface.
- Built-in implementations create `Record`s internally after validation, attr merging, stack-trace completion, and metadata capture.
- Custom implementations may create `Record`s themselves, but the shared interface does not force them to expose or consume `Record`.

Implementation details excluded from the shared interface:

- `Handler`, `Emitter`, `StreamPolicy`, sinks, and output pipelines.
- Output format, rendering kind, file rotation, theme/color policy, and delivery machinery.
- Capture-caller, capture-isolate, and zone-attr configuration.
- Concrete terminal/machine/file/silent construction options.

Verification evidence:

- Throwaway Dart language evidence in `.scratch/use-case-loggers/evidence/interface_language/` verifies that an external `final` class can extend an `abstract base class`, package extension methods work through the base type, inherited optional names work through the base constructor, and implementations may narrow the `withAttrs` return type.
- `dart analyze` reports no issues for `.scratch/use-case-loggers/evidence/interface_language/custom_logger.dart`.
- `dart run` executes the evidence program successfully.
- No production `lib/` implementation was changed.

Commit pointer: language evidence and glossary updates captured in `3c8f52b` (`Establish shared logger interface evidence`); this resolution is recorded in the follow-up resolution commit.
