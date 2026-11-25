# Decide top-level API ergonomics

Type: grilling
Status: resolved
Blocked by: 04, 01

## Question

Design the call-site experience: default/global logger (slog's `slog.Info(...)` package-level funcs and `slog.Default()` — Dart analogue: top-level functions? a `Log` static?), `logger.with(...)` naming and chaining, the printf-sugar method shapes (`log.info('user $name')` — does sugar accept attrs too?), and level-specific method names. Confirm the package name `logsmith` is what ships.

## Answer

Resolved 2026-11-25 via grilling round:

- **Global surface**: top-level functions — `info(...)`, `warning(...)`, etc. delegate to a swappable `defaultLogger` (Dart-idiomatic, `print()` precedent).
- **Persistent attrs**: `logger.withAttrs({'key': v})` → new Logger. (`with` is a Dart reserved word — `withAttrs` is the replacement.)
- **Call shape**: unified sugar + structured — `info('user $name', attrs: {'id': 7}, error: e, stackTrace: s)`; named params carry attrs, error, stackTrace.
- **Level methods**: `trace`(-8), `debug`, `info`, `warning`, `error`, `fatal`, `success` — plus generic `log(level, msg, ...)` for custom levels. (Adds `Level.trace`(-8) and, by later amendment, `Level.success` to the ticket-04 const set.)
- **Package name**: confirmed `logsmith` — free on pub.dev per the landscape research.
