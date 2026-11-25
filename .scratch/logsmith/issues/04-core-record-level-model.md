# Decide the core Record, level, and Attr model

Type: grilling
Status: resolved
Blocked by: 01

## Question

Pin down the slog skeleton for Dart: the level set (slog's Debug/Info/Warn/Error? Charm's Fatal? custom level arithmetic?), Record fields (timestamp, message, attrs — caller info? error/stack attachment?), and `Attr<T>` typing rules (which Dart types are legal attr values, how are arbitrary objects serialized, nested/grouped attrs slog-style?). Also decide whether context-style attr propagation uses Dart Zones.

## Answer

Resolved 2026-11-25 via grilling round (all picks lean declarative / Dart-idiomatic):

- **Context**: no `context` parameter anywhere — that's a Go-ism. `logger.with(...)` is the explicit mechanism. In addition, an **opt-in zone-reading** feature: Record captures `Zone.current`, and a handler-level option maps chosen zone keys to attrs (ecosystem precedent: `LogRecord.zone`, `package:io` zone-scoped ANSI override). Isolates are not involved — they don't propagate context.
- **Levels**: `Level` wraps an int, slog-compatible ordering — `const Level.debug` (-4), `.info` (0), `.warning` (4), `.error` (8), `.fatal` (12) — plus `const Level.custom(n, 'name')` for user levels.
- **Amendment 2026-11-25 — `Level.success`**: a success level, **info-valued** (int 0 — success is severity-equivalent to info, not more severe) but a *distinct identity* so renderers give it its own light-green badge/glyph; `log.success()` convenience method added.
- **Attrs**: closed serializable set — `Attr<T>` where T ∈ String, num, bool, DateTime, Duration, Uri, and Iterable/Map thereof; `Attr.any(obj, toJson:)` is the typed escape hatch for arbitrary objects.
- **Record fields**: time, level, message, attrs, plus first-class optional `name` (logger name — `Logger('my.service')` idiom) and `error`/`stackTrace` fields matching the `catch (e, s)` idiom. Caller-frame capture is **opt-in** (lazy frame walk, off by default — amended after the theme architecture added a caller-location slot).
- **Groups**: no WithGroup ceremony — nesting is data, not logger state. Map-valued attrs nest naturally in JSON/YAML/TOML/Mace; text/logfmt formatters dot-flatten them.
