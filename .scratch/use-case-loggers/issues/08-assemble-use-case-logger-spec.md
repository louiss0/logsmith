# Assemble the use-case logger v2 spec

Type: task
Status: resolved
Blocked by: 07

## Question

Compile the resolved interface, use-case behavior, extensibility, composition, public API, and migration decisions into the destination document: a v2 decision spec with Dart signatures, before/after call sites, behavior rules, documentation impact, and implementation test requirements. Choose the spec location as part of the ticket.

## Comments

- 2026-12-01: Claimed after ticket 07. The unresolved `SilentLogger` blocker was explicitly cleared: the user chose the minimal null-object contract `SilentLogger({super.name})` with validation/snapshotting but no output, lifecycle, capture knobs, zone knobs, error hooks, or enable switch.
- 2026-12-01: The user chose `.scratch/use-case-loggers/spec.md` as the destination, following the repo feature-spec convention.

## Answer

The v2 decision spec is assembled at [../spec.md](../spec.md).

The spec compiles:

- shared `Logger` interface and behavioral contract;
- `TerminalLogger`, `MachineLogger`, `FileLogger`, and `SilentLogger` signatures/behavior;
- file rotation, lifecycle, durability, and error behavior;
- `CompositeLogger`, `AsyncLogger`, and `CallbackLogger`;
- public/internal API boundary and import layout;
- v1→v2 migration mapping with before/after call sites;
- documentation impact;
- implementation test requirements;
- explicit exclusions and later-work boundaries.

Verification evidence:

- Content was compiled directly from resolved tickets 01–07 and the confirmed SilentLogger decision.
- The spec is a decision document only; no production `lib/` implementation was changed.
- The custom-inheritance migration example avoids implying that `withAttrs` may return the same object without applying attrs.

Commit pointer: resolution recorded in the commit that resolves this ticket.
