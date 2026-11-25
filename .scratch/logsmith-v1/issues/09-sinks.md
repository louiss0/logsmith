# Implement FileSink, RotatingFileSink, AsyncHandler

Type: task
Status: claimed
Blocked by: 03

Implement spec §5 (`docs/spec-v1.md`):

- `FileSink(path, {append: true, flushOn: Level.error})` — IOSink-backed buffered writes; flush on error/fatal and on close. Implements the handler's sink seam.
- `RotatingFileSink(path, {maxBytes, maxFiles})` — `app.log` → `app.1.log` on size; retains N files.
- `AsyncHandler(inner, {capacity})` — wraps a Handler; bounded queue drained off the call path; drop-oldest when full; flush on exit/fatal; no isolate spawn.
- Failure model: sink errors never throw into app code; `onSinkError` hook (default: fallback line to stderr); AsyncHandler reports queue drops through the same hook.

TDD: temp-dir file tests, rotation boundary tests, queue-drop and flush-on-fatal tests, error-swallow tests.
