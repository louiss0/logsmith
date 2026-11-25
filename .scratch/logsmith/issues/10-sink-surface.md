# Decide the v1 non-terminal sink surface

Type: grilling
Status: resolved
Blocked by: 04, 06

## Question

File sinks (+rotation), async/batched handlers, and network sinks were left in scope at charting. Decide which ship in v1 versus get deferred: does v1 include a file sink, rotation policy, an async/offloaded handler, any network sink? For each that ships, define it at spec level (options, failure behaviour, interaction with StreamPolicy). For each deferred, name it so it lands in the spec's future-work section.

## Answer

Resolved 2026-11-25 via grilling round:

- **Ship in v1**: `FileSink(path, {append: true, flushOn: Level.error})` — IOSink-backed, buffered, flushes on error/fatal and on close. `RotatingFileSink(path, {maxBytes, maxFiles})` — rolls `app.log` → `app.1.log` on size, retains N files. `AsyncHandler` — a wrapper buffering records into a bounded queue drained off the call path; drop-oldest when full, flush on exit/fatal; no isolate spawn in v1.
- **Deferred to future-work**: all network sinks (HTTP, syslog — the StringSink/Handler seam leaves the seam open; aggregation adapters remain ruled out entirely); time-based rotation; isolate-offloaded formatting.
- **Failure behaviour**: sink errors never throw into app code. Optional `onSinkError` callback receives failures (default: fallback line to stderr); AsyncHandler reports queue-drops through the same hook.
- **StreamPolicy interaction**: a policy resolves to one sink per record; FileSink/RotatingFileSink are ordinary policy targets, so e.g. `byLevel({Level.fatal: fileSink})` composes.
