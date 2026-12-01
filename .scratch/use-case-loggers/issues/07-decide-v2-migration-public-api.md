# Decide the v2 migration and public API contract

Type: grilling
Status: resolved
Blocked by: 03, 04, 05, 06

## Question

Decide the v2 migration contract: which v1 APIs are removed, retained, or hidden; how users migrate top-level logging, explicit handlers, Emitter tear-offs, file sinks, async output, and custom formatters; what the changelog and migration guide must show; and what compatibility promises v2 makes.

## Comments

- 2026-12-01 round 1: The user chose a clean major-version break, basic+advanced imports, semver plus stable-additive schema, and migration guide plus changelog documentation.
- 2026-12-01 round 2: The user chose `serialization.dart` as the advanced import, approved the core migration mapping, chose custom/callback loggers for custom formatters, and required every removed export to have a migration path or explicit no-replacement note. The complete contract was confirmed.

## Answer

v2 is a clean major-version break. No v1 pipeline API remains exported for source compatibility: package-owned global/top-level logging, `Handler`, sink types, `StreamPolicy`, and user-assembled formatting/routing pipelines are removed or hidden.

Public imports:

- `package:logsmith/logsmith.dart` — primary API: levels, `Logger`, `Record`, use-case loggers, composition/async/callback adapters, and normal configuration/theme types.
- `package:logsmith/serialization.dart` — advanced Record serialization utilities and format-specific serialization types.

Compatibility promise:

- The v2 public API follows semantic versioning.
- Machine structured schema is stable-additive as decided in ticket 04.
- v1→v2 is explicitly breaking; compatibility is provided through documentation, not parallel pipeline APIs.

Required migration documentation:

- structured changelog organized by removed/replaced/added APIs;
- task-oriented migration guide with before/after examples;
- every removed public v1 export has either a documented migration path or an explicit “no replacement” note;
- examples are executable or compile-checked where practical.

Core migration mapping:

| v1 | v2 |
|---|---|
| top-level/default logger | create or inject a use-case logger |
| visual Logger + text Handler | `TerminalLogger.singleLine/multiline/boxed` |
| machine stdout/stderr Handler wiring | `MachineLogger` or `MachineLogger.logfmt` |
| `FileSink`/`RotatingFileSink` + Handler | `FileLogger` + `FileRotation` |
| `AsyncHandler` | `AsyncLogger` |
| multiple Handlers/fan-out | `CompositeLogger` |
| custom Handler/sink/formatter | controlled custom `Logger` or `CallbackLogger` |
| Emitter tear-off pipeline | built-in use-case logger or advanced serialization utility |

Custom v1 formatters do not get a built-in delivery pipeline in v2. They migrate into controlled custom `Logger` implementations or `CallbackLogger`, optionally using public serialization utilities as building blocks.

Unresolved dependency: exact `SilentLogger` configuration was not decided in tickets 03–06 and must be resolved or explicitly treated as a blocker during final spec assembly in ticket 08.

Verification evidence:

- Decision was checked against tickets 01–06 and v1 public exports in `lib/logsmith.dart`.
- No production `lib/` implementation was changed.

Commit pointer: resolution recorded in the commit that resolves this ticket.
