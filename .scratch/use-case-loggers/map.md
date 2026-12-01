# use-case-loggers — Wayfinder Map

Label: wayfinder:map

## Destination

A decision spec for logsmith v2's use-case-oriented logging API: a small shared `Logger` interface with terminal, machine/stream, file, and silent logger implementations, method-first call sites, internal output machinery, and migration guidance. This map resolves decisions, not implementation.

## Notes

Domain: Dart package; v1.0.0 is tagged, and this effort is explicitly a **v2 redesign** rather than a minor-compatible v1.1 change.

Prior context: [architecture explainer](../zero-config-logging/architecture-explainer.md), [zero-config constructor prototype](../zero-config-logging/prototype/constructor_shapes/README.md), and the retired [zero-config-logging map](../zero-config-logging/map.md).

Settled at charting time (2026-12-01 grilling rounds):

- Remove the package-owned `defaultLogger` and the top-level `info(...)`-style API; users create or receive loggers and call methods such as `log.info(...)`.
- The first-class use cases are terminal, machine/stream, file, and silent logging.
- These use cases are represented as separate classes over a shared `Logger` interface.
- `TerminalLogger` owns the visual rendering-kind constructors: `.singleLine()`, `.multiline()`, and `.boxed()`.
- Machine/stream logging means structured stdout/stderr for machine consumers; its initial format set is JSON plus logfmt.
- `FileLogger` exists and allows configurable format rather than being fixed to one output format.
- `Handler` becomes internal machinery rather than part of the public user-facing API.
- Direct v2 migration guidance is preferred over a transitional v1.1 deprecation release.
- Structured data belongs to `Record`; logger kind is physical rendering shape; output format and delivery are separate concerns.

Skills to consult per ticket: `grilling` + `domain-modeling` for grilling tickets, `prototype` for prototype tickets. Use `codebase-design` vocabulary when comparing interface depth and seam placement.

## Decisions so far

<!-- one line per closed ticket: gist + link -->

- 2026-12-01 — Use-case API sketches resolve in favor of a hybrid constructor shape: terminal visual kinds as named constructors, `MachineLogger(...)` with a hidden JSON Lines default, `MachineLogger.logfmt(...)` as the common alternative, and `FileLogger` defaulting to JSON Lines while configurably supporting all current v1 formats. [01-prototype-use-case-api-sketches.md](issues/01-prototype-use-case-api-sketches.md)
- 2026-12-01 — The shared v2 `Logger` is an abstract base class with `String? name`, raw abstract `log`, immutable `withAttrs`, package extension methods for all seven levels, controlled custom inheritance, boundary-time attr validation/snapshotting, non-propagating output failures, and `Record` as public domain data outside the logging interface. [02-decide-shared-logger-interface.md](issues/02-decide-shared-logger-interface.md)
- 2026-12-01 — `TerminalLogger` is always human-oriented text, with `.singleLine()`, `.multiline()`, and `.boxed()` constructors; adaptive theme probing is default but statically controllable, color uses a small mode enum, stderr routing uses a threshold, single-line message/value widths default to 120 cells while multiline/boxed default unlimited, and the advanced theme system remains public without exposing Handler/StreamPolicy/ColorPolicy constructor machinery. [03-decide-terminal-logger-behavior.md](issues/03-decide-terminal-logger-behavior.md)
- 2026-12-01 — `MachineLogger` is always plain structured stdout/stderr output, with `MachineLogger(...)` as compact JSON Lines by default, explicit `jsonIndent` multiline JSON, `MachineLogger.logfmt(...)` carrying v1 visual continuations, `stderrThreshold` routing, terminal-parity metadata knobs, a stable additive schema including `level`/`levelValue`, one-write-per-event best effort, no routine flushing, and per-stream-only ordering. [04-decide-machine-stream-logger-behavior.md](issues/04-decide-machine-stream-logger-behavior.md)
- 2026-12-01 — `FileLogger` uses unnamed JSON Lines plus `.text()`, `.logfmt()`, `.yaml()`, `.toml()`, and `.mace()` constructors; format-aware valid file framing; shared logical schema; fully plain output; strict size and configurable time rotation through `FileRotation`; durability-over-throughput flushing; `FileErrorHandler` reporting; and explicit `flush`/`close` lifecycle. [05-decide-file-logger-behavior.md](issues/05-decide-file-logger-behavior.md)
- 2026-12-01 — v2 extensibility uses controlled `Logger` inheritance, ordered `CompositeLogger` fan-out, bounded drop-oldest `AsyncLogger` delivery, and `CallbackLogger` custom output; `Record` and serialization utilities remain public while Handler/sinks/StreamPolicy become internal. [06-decide-extensibility-composition.md](issues/06-decide-extensibility-composition.md)
- 2026-12-01 — v2 makes a clean major-version break: no v1 pipeline API remains exported; `logsmith.dart` is the primary API and `serialization.dart` the advanced serialization seam; compatibility is API semver plus stable-additive machine schema; migration requires a structured changelog and exhaustive task-oriented guide mapping every removed export. [07-decide-v2-migration-public-api.md](issues/07-decide-v2-migration-public-api.md)
- 2026-12-01 — The v2 decision spec is assembled at [spec.md](spec.md), compiling shared interface, use-case logger behavior, extensibility/composition, public API, migration mapping, documentation impact, and implementation test requirements; `SilentLogger` is the minimal validating null-object logger. [08-assemble-use-case-logger-spec.md](issues/08-assemble-use-case-logger-spec.md)

## Not yet specified

- Exact public names for any less-common logger implementations.
- Whether `Emitter`, sinks, or color policy remain public extension utilities, become implementation details, or are split into separate API layers.
- Whether composition/fan-out is a first-class logger, a wrapper, or an advanced custom-implementation concern.
- How asynchronous delivery should be exposed, if at all, in the use-case-oriented API.

## Out of scope

- Implementing the v2 API; implementation is a later effort after this decision spec exists.
- Keeping or redesigning a package-owned global logger; removal is already settled.
- Public Handler constructor ergonomics; Handler is intended to become internal machinery.
- Flutter support, network sinks, aggregation integrations, and other work already ruled out of logsmith v1.
