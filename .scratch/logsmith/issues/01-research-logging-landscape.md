# Research the Dart and Go logging landscape

Type: research
Status: resolved
Blocked by: none

## Question

What should logsmith borrow and avoid from existing logging libraries? Survey: (1) Go `log/slog` — Record/Attr/Handler architecture, level model, `context.Context` propagation, group semantics; (2) `charmbracelet/log` — formatter surface, styling approach, multiline rendering; (3) Dart `package:logging` and other pub.dev loggers — their model, gaps, and whether `logsmith` collides with existing names; (4) Dart ANSI/terminal packages usable for styling and capability detection (NO_COLOR, TERM).

## Answer

Borrow slog's skeleton nearly intact — Logger → Record → `Handler` interface (`enabled`/`handle`/`withAttrs`/`withGroup`), `logger.with(...)`, int levels at -4/0/4/8 with room for custom values — plus charm's fixed-slot `Styles` shape (theme-able level badge incl. text/width) and `  │ `-indented multiline value blocks. Avoid charm's closed `Formatter` enum and its prefix-collapsed `WithGroup`, and avoid `package:logging`'s named-singleton/stream model: no Dart logger offers typed attrs, a real handler seam, or a theme corpus — that's the niche. The name `logsmith` is free on pub.dev (404; only fuzzy `-smith` names exist). For ANSI, `dart:io`'s `stdioType` + `supportsAnsiEscapes` suffice for TTY/`TERM` detection but `NO_COLOR` is not honored anywhere in the ecosystem — logsmith must check it itself; `package:io`'s `AnsiCode` + Zone-scoped `overrideAnsiOutput` is the best-fit styling/override dependency. Full details: [`../research/logging-landscape.md`](../research/logging-landscape.md).
