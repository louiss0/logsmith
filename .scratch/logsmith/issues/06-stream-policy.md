# Decide the StreamPolicy API for stdout/stderr routing

Type: grilling
Status: resolved
Blocked by: 04

## Question

Make the stdout/stderr distinction categorical by default. Define `StreamPolicy`: the default rule (warning+ → stderr, below → stdout), how the threshold is configured, per-level overrides, and per-handler escape hatches (explicit stream targets). Decide where the policy lives — on the handler, the logger, or both — and what a user does to route everything to one stream.

## Answer

Resolved 2026-11-25 via grilling round:

- **Shape**: a `StreamPolicy` type held on the Handler, with declarative factories: `StreamPolicy.level(threshold: Level.warning)` (the default — the categorical stdout/stderr split), `StreamPolicy.always(sink)` (route everything to one stream), `StreamPolicy.byLevel({...})` (arbitrary per-level routing), plus a custom-function escape hatch.
- **Rule model**: threshold comparison by `Level` int (custom levels route naturally); `byLevel` maps handle arbitrary routings; unmapped levels fall back to the threshold rule.
- **Fan-out**: a policy resolves each record to exactly one sink. Tee/fan-out = attach multiple handlers — keeps the policy a pure routing function.
- **Sink abstraction**: handlers write to `StringSink`/`IOSink`; `stdout`/`stderr` are merely the defaults. Testable via fake sinks (mason_logger `IOOverrides` precedent); file and network sinks slot into the same seam later.
