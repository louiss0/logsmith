# Assemble the logsmith v1 spec

Type: task
Status: resolved
Blocked by: 04, 05, 06, 07, 08, 09, 10, 11

## Question

Compile every resolved decision on this map into the v1 spec document (the destination): API surface with Dart signatures, record/level model, logger kinds, StreamPolicy, formatter set + typed options, theme system + default set, sink surface, and a deferred-work section. Write it to the location the spec-consuming session expects (propose `docs/spec-v1.md` or a pub.dev-style design doc — decide in the ticket).

## Answer

Resolved 2026-11-25: written to `docs/spec-v1.md`. Nine sections cover the core model (Level/Attr/Record), Logger (kinds, withAttrs, call sites, defaultLogger, zone reading), pipeline (Handler + Emitter facade, per-format table incl. Mace rules), StreamPolicy, sinks (File/Rotating/Async + failure model), themes (Style/slots/variants/color policy/bundled set), testing+performance notes, deferred work, ruled-out scope, and a provenance appendix mapping each section to its ticket.
