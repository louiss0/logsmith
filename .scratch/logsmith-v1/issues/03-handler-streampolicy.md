# Implement Handler pipeline + StreamPolicy

Type: task
Status: resolved
Blocked by: 01

Implement spec §3 and §4 (`docs/spec-v1.md`):

- `Handler({required String Function(Record) format, Set<LoggerKind> kinds, StreamPolicy policy, sink})` — writes formatted string + newline to resolved sink. Kind/format mismatch fails fast at wiring.
- One record → exactly one sink per handler; fan-out = multiple handlers.
- `StreamPolicy`: `const StreamPolicy.level({threshold: Level.warning})` (default, warning+ → stderr), `StreamPolicy.always(sink)`, `StreamPolicy.byLevel({...})` (unmapped levels fall back to threshold rule), `StreamPolicy.custom(fn)`.
- Sinks are `StringSink`/`IOSink`; stdout/stderr are defaults; testable via fake `StringSink`s.
- `onSinkError` hook; sink errors never throw (default: fallback line to stderr).

TDD with fake sinks asserting routing per level/threshold/overrides.

## Answer

`Handler` (format tear-off, kinds fail-fast, policy, sink, `onSinkError`) + `StreamPolicy` (.level/.always/.byLevel/.custom, threshold fallback). Additive deviation: `errorSink` test seam; `custom` fn may return null → threshold fallback.

Verification: `dart analyze` clean; tests green post-merge.
Commit: `2eb0117` (merged into `integration/logsmith-v1`).
