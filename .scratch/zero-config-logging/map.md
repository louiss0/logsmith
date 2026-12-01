# zero-config-logging — Wayfinder Map

Label: wayfinder:map

## Destination

A decision spec for logsmith v1.1's zero-friction logging interface: constructor and format-selection ergonomics that let users log without wiring a `Handler` or touching `Emitter`, plus the compatibility and migration contract. This map resolves decisions, not implementation.

## Notes

Domain: Dart package; v1.0.0 is tagged. The core `Logger → Record → Handler` pipeline is considered sound and should be preserved behind a smaller interface.

Settled at charting time (2026-11-30 grilling rounds):

- The destination is a **decision/spec first**, not implementation in place.
- Target **v1.1 with one deliberate behavior correction**: omitted handlers should become useful rather than silent.
- Scope is narrow-to-medium: hide the pipeline behind a smaller default interface without redesigning it.
- Preferred direction: `Logger.singleLine()` with no `handlers` argument emits static themed terminal text, without OSC-11/stdin probing.
- Preferred direction: users can choose built-in formats directly on `Logger` rather than constructing a `Handler` for that purpose.
- Preferred direction: deliberate silence is expressed with a self-documenting `Logger.silent` constructor.
- Preferred direction: `Logger` exposes format selection only; themes, sinks, routing, color, async, fan-out, and other output configuration remain in `Handler`.

Skills to consult per ticket: `grilling` + `domain-modeling` for grilling tickets, `prototype` for prototype tickets. Use `codebase-design` vocabulary when comparing interface depth and seam placement.

## Decisions so far

<!-- one line per closed ticket: gist + link -->

- [Prototype zero-config constructor shapes](issues/01-prototype-zero-config-constructor-shapes.md): constructor separation is the preferred ideal end-state; nullable handlers are the acceptable v1.1 compatibility fallback; `Logger.silent()` is the readable silence spelling. Prototype: [constructor shape comparison](prototype/constructor_shapes/README.md), commit `983cedc`.

## Not yet specified

- Whether built-in format selection is a fixed choice only or carries typed per-format options before users drop down to `Handler`.
- How `defaultLogger`, the top-level functions, examples, and the README quick start should converge once zero-config construction exists.
- The precise shape of the decision spec: design-doc section, v1.1 spec amendment, or replacement API-reference chapter.

## Out of scope

- Implementing the v1.1 API; implementation is a later effort after this decision spec exists.
- Re-architecting the core Logger/Handler/Emitter pipeline.
- Changing the adaptive-text probing behavior or making OSC-11 probing the default.
- Flutter support, network sinks, aggregation integrations, and other work already ruled out of logsmith v1.
- [Decide zero-config constructor semantics](issues/02-decide-zero-config-constructor-semantics.md): superseded when the destination was redrawn as a v2 use-case-oriented logger redesign.
- [Prototype Logger-level format selection](issues/03-prototype-logger-format-surface.md): superseded; format selection will be reconsidered per use-case logger rather than as one Logger-level parameter.
- [Decide convenience lowering and conflict rules](issues/04-decide-convenience-lowering-and-conflicts.md): superseded because Handler is now intended to become internal machinery rather than a user-facing constructor concern.
- [Decide the v1.1 compatibility and migration contract](issues/05-decide-v1-1-compatibility-migration.md): superseded because the redesigned effort is explicitly v2, not v1.1.
- [Assemble the zero-config logging API spec](issues/06-assemble-zero-config-api-spec.md): superseded by the fresh use-case-logger map.
