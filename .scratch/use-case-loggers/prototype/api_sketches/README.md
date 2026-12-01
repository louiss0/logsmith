# Throwaway prototype: use-case logger API sketches

**Status:** resolved throwaway design evidence, not production API.

Question: what should v2 call sites look like for `TerminalLogger`, a machine/stream logger, `FileLogger`, and `SilentLogger` over a shared `Logger` interface?

The prototype uses a deliberately small fake implementation. It exists to make constructor shapes and call-site ergonomics concrete, not to test rendering behavior.

Run any variant:

```sh
dart run .scratch/use-case-loggers/prototype/api_sketches/variant_a_named_constructors.dart
dart run .scratch/use-case-loggers/prototype/api_sketches/variant_b_format_parameters.dart
dart run .scratch/use-case-loggers/prototype/api_sketches/variant_c_hybrid_defaults.dart
```

All three variants analyze cleanly after `dart fix --apply` normalized constructor super-parameters.

## Shared shape in every variant

The user-visible logging API is method-first:

```dart
log.info('invoice charged', attrs: {'amount': 19.99});
log.withAttrs({'request_id': 'req-42'}).info('charge confirmed');
```

There is no package-owned global logger and no top-level `info(...)`.

The shared `Logger` interface means application code can accept any implementation:

```dart
void runJob(Logger log) {
  log.info('job started');
}
```

`TerminalLogger`, the machine/stream logger, `FileLogger`, and `SilentLogger` can all satisfy that interface.

## Variant A — named constructors for every meaningful choice

File: [variant_a_named_constructors.dart](variant_a_named_constructors.dart)

```dart
final console = TerminalLogger.singleLine(name: 'billing');
final boxed = TerminalLogger.boxed(name: 'release', adaptiveTheme: true);

final machine = MachineLogger.json(name: 'worker');
final machineLogfmt = MachineLogger.logfmt(name: 'worker');

final file = FileLogger.jsonLines('app.jsonl', name: 'app');
final audit = FileLogger.logfmt('audit.log', name: 'audit');

final quiet = SilentLogger(name: 'disabled');
```

### What feels good

- Call sites read like intent: `TerminalLogger.boxed`, `MachineLogger.logfmt`.
- No enum vocabulary is needed.
- Constructor completion reveals the available choices.
- The simplest forms are still compact.

### What feels bad

- Constructor count grows quickly. `FileLogger` already needs six format constructors in the sketch.
- Rotation, flushing, and other file options still need parameters, so the variant does not actually avoid configuration complexity.
- Every new format or variant adds more public constructor surface.
- `FileLogger.jsonLines` is longer than the conceptual default probably deserves.

## Variant B — compact constructors driven by typed parameters

File: [variant_b_format_parameters.dart](variant_b_format_parameters.dart)

```dart
final console = TerminalLogger(name: 'billing');
final boxed = TerminalLogger(
  kind: TerminalKind.boxed,
  name: 'release',
  adaptiveTheme: true,
);

final machine = MachineLogger(name: 'worker');
final machineLogfmt = MachineLogger(
  format: MachineFormat.logfmt,
  name: 'worker',
);

final file = FileLogger('app.jsonl', name: 'app');
final audit = FileLogger(
  'audit.log',
  format: FileFormat.logfmt,
  rotation: const FileRotation.size(maxBytes: 1024 * 1024, maxFiles: 7),
  name: 'audit',
);

final quiet = SilentLogger(name: 'disabled');
```

### What feels good

- One constructor per use-case class.
- Defaults make the simple calls very short.
- Rotation and format configuration scale naturally.
- Typed enums prevent invalid stringly configuration.

### What feels bad

- Users have to learn additional enum types for non-default choices.
- `TerminalLogger(name:)` hides the fact that it is single-line by default.
- `kind: TerminalKind.boxed` reintroduces the low-level dimension the use-case API was supposed to hide.
- Named constructor completion is more discoverable than enum completion for many users.

## Variant C — hybrid: terse defaults, named common alternatives, typed advanced config

File: [variant_c_hybrid_defaults.dart](variant_c_hybrid_defaults.dart)

```dart
final console = TerminalLogger.singleLine(name: 'billing');
final boxed = TerminalLogger.boxed(name: 'release', adaptiveTheme: true);

final machine = MachineLogger(name: 'worker');       // JSON Lines default
final machineLogfmt = MachineLogger.logfmt(name: 'worker');

final file = FileLogger('app.jsonl', name: 'app');   // JSON Lines default
final audit = FileLogger(
  'audit.log',
  format: FileFormat.logfmt,
  rotation: const FileRotation.size(maxBytes: 1024 * 1024, maxFiles: 7),
  name: 'audit',
);

final quiet = SilentLogger(name: 'disabled');
```

### What feels good

- Visual terminal kinds remain explicit and readable.
- Machine and file defaults require almost no vocabulary.
- The common logfmt alternative is still discoverable.
- File rotation and less-common formats have somewhere to live without constructor explosion.

### What feels bad

- The style is less uniform: terminal uses named constructors, machine uses default plus one named alternative, file uses typed parameters.
- `MachineLogger(name:)` does not say JSON Lines at the call site unless the default is already known.
- `FileFormat.jsonLines` is available even though it merely restates the default.
- The design has to decide whether consistency or ergonomics matters more.

## Naming question: what is the machine/stream logger called?

The prototype used `MachineLogger` as a working title, and the prototype review selected it as the public name.

| Candidate | Reads as | Problem |
| --- | --- | --- |
| `MachineLogger` | logging intended for machine consumers | sounds like the logger itself is a machine |
| `MachineStreamLogger` | structured output stream for machines | precise but verbose |
| `StructuredLogger` | structured output | all loggers carry structured Records, so the name overclaims |
| `StreamLogger` | output to a stream | conflicts with Dart's `Stream` vocabulary and does not say machine |
| `JsonLinesLogger` | one concrete format | too narrow if logfmt is also supported |
| `StdoutLogger` | output destination | too low-level and does not describe audience or format |

The glossary already has **Machine consumer** as a domain term, so `MachineLogger` or `MachineStreamLogger` has the strongest conceptual anchor despite awkwardness.

## Prototype observations

- The shared interface is essential. Without it, use-case classes fragment the API instead of simplifying it.
- `TerminalLogger.singleLine/multiline/boxed` feels natural because visual rendering shape is part of the terminal use case.
- Machine and file logging feel better with defaults than with mandatory format choices.
- Constructor explosion is a real risk in Variant A.
- Enum/config types are useful for advanced file behavior but feel heavy for the first simple call.
- The hybrid shape is the best current candidate because it optimizes the common call while leaving advanced configuration somewhere coherent.

## Questions this prototype answered

1. **Hybrid shape:** yes. The API should favor ergonomic common cases over strict constructor uniformity.
2. **Machine default:** hidden. `MachineLogger(...)` means JSON Lines output; `.logfmt(...)` is the explicit common alternative.
3. **Machine name:** `MachineLogger` is the selected public name.
4. **File formats:** `FileLogger` should expose configuration for all current v1 formats, while JSON Lines remains its sensible default. Format-specific representation details remain downstream design work.
5. **Silent configuration:** unresolved. The sketches only demonstrated `SilentLogger(name:)`; no deeper configuration was selected or rejected.
