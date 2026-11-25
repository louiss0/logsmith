# Implement FileSink, RotatingFileSink, AsyncHandler

Type: task
Status: resolved
Blocked by: 03

Implement spec §5 (`docs/spec-v1.md`):

- `FileSink(path, {append: true, flushOn: Level.error})` — IOSink-backed buffered writes; flush on error/fatal and on close. Implements the handler's sink seam.
- `RotatingFileSink(path, {maxBytes, maxFiles})` — `app.log` → `app.1.log` on size; retains N files.
- `AsyncHandler(inner, {capacity})` — wraps a Handler; bounded queue drained off the call path; drop-oldest when full; flush on exit/fatal; no isolate spawn.
- Failure model: sink errors never throw into app code; `onSinkError` hook (default: fallback line to stderr); AsyncHandler reports queue drops through the same hook.

TDD: temp-dir file tests, rotation boundary tests, queue-drop and flush-on-fatal tests, error-swallow tests.

## Answer

`FileSink` (flushOn via new `RecordAwareSink.afterWrite` seam), `RotatingFileSink` (sync RandomAccessFile I/O for Windows-safe rename, maxFiles = retained backups), `AsyncHandler` (bounded drop-oldest queue, sync drain on fatal, `.handler` view for Logger interop). Errors via `onSinkError`, never throw.

Verification: `dart analyze` clean; 117/117 pass post-merge.
Commit: `5272774` (merged into `integration/logsmith-v1`).
