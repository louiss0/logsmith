# Research: the Dart and Go logging landscape

Ticket: `.scratch/logsmith/issues/01-research-logging-landscape.md`
Date: 2026-11-25
Question: what should logsmith borrow and avoid from `log/slog`, `charmbracelet/log`, Dart `package:logging`/other pub.dev loggers, and Dart ANSI/terminal packages?

Primary sources used:

- `log/slog` — <https://pkg.go.dev/log/slog> (go1.27.4 docs)
- `charmbracelet/log` — <https://github.com/charmbracelet/log> `main` (v2, `charm.land/log/v2`): README + `options.go`, `styles.go`, `level.go`, `formatter.go`, `text.go`, `logger.go`, `logger_121.go`, `context.go`
- `package:logging` — <https://pub.dev/packages/logging> + API docs for `Logger`, `Level`, `LogRecord` (v1.3.0)
- `package:logger` — <https://pub.dev/packages/logger> (v2.8.0) + `Level` enum docs
- `dart:io` — <https://api.dart.dev/dart-io/Stdout-class.html> + `sdk/lib/io/stdio.dart` on `main`
- `package:io` ansi library — <https://pub.dev/documentation/io/latest/ansi/ansi-library.html>
- `package:cli_util` `Ansi` — <https://pub.dev/documentation/cli_util/latest/cli_logging/Ansi-class.html>
- `package:mason_logger` source — <https://github.com/felangel/mason> `packages/mason_logger`
- pub.dev search: `topic:logging` sorted by downloads; `q=logsmith`; `q="ansi terminal"` sorted by downloads

---

## 1. Go `log/slog`

### 1.1 Architecture: Logger → Record → Handler

- `Logger` is the call-site object; an output method builds a `Record` and passes it to the logger's `Handler`. A default logger backs top-level functions (`slog.Info`, `slog.Error`, …) via `slog.Default()` / `slog.SetDefault(l)`. `SetDefault` also reroutes the legacy `log` package's output through the handler.
- `Record` holds the event: public fields `Time time.Time`, `Message string`, `Level Level`, `PC uintptr` (program counter for source location), plus private attr storage. `NewRecord(t, level, msg, pc)`; `r.Add(...)` / `r.AddAttrs(...)` append attrs and **omit empty groups**; `r.Attrs(f)` iterates; `r.NumAttrs()`; `r.Clone()` — copies share internal state, so `Clone()` is required before a handler mutates a record. `r.Source() *Source` (go1.25+) decodes `PC` into `Source{Function, File, Line}`.
- `Handler` is an interface, the seam for all output:

  ```go
  type Handler interface {
      Enabled(ctx context.Context, level Level) bool          // called early, before args are processed
      Handle(ctx context.Context, r Record) error              // only called when Enabled==true
      WithAttrs(attrs []Attr) Handler                          // returns a NEW handler with attrs baked in
      WithGroup(name string) Handler                           // empty name returns receiver
  }
  ```

  Contract details handlers must honor: ignore zero `r.Time` and `r.PC`; resolve attr values; ignore zero `Attr`s; **inline a group whose key is empty**; **drop a group with no attrs**. `Logger` discards `Handle` errors. Handlers must be safe for concurrent use; built-in handlers lock so each `Handle` produces exactly one `io.Writer.Write`.
- `logger.With(args...)` (also `slog` top-level `With`) delegates to `Handler.WithAttrs`, letting handlers pre-format shared attrs once at `With` time — the documented performance optimization.
- Built-ins: `TextHandler` (logfmt `k=v` lines: `time=… level=INFO msg=hello count=3`), `JSONHandler` (line-delimited JSON `{"time":…,"level":"INFO","msg":"hello","count":3}`), `DiscardHandler`, `NewMultiHandler(handlers...)` (fan-out), `NewLogLogger(h, level)` (bridge from `log.Logger`).
- `HandlerOptions{AddSource bool, Level Leveler, ReplaceAttr func(groups []string, a Attr) Attr}` — `Level` accepts a `LevelVar` for dynamic level changes; `ReplaceAttr` rewrites each non-group attr (receives the open group names; returning zero `Attr{}` drops it) and is also applied to the built-in `time`/`level`/`msg`/`source` keys (`TimeKey="time"`, `LevelKey="level"`, `MessageKey="msg"`, `SourceKey="source"`).
- `Attr{Key string, Value Value}`; constructors `String/Int/Int64/Uint64/Bool/Float64/Duration/Time/Group/GroupAttrs/Any`. `Value` is a tagged union over `Kind` = `KindAny|KindBool|KindDuration|KindFloat64|KindInt64|KindString|KindTime|KindUint64|KindGroup|KindLogValuer`, designed to avoid allocation for common types. `LogValuer` interface (`LogValue() Value`) lets types control serialization/redaction; `Value.Resolve()` resolves valuers with cycle/recursion guards.

### 1.2 Level model

- `type Level int`: `LevelDebug = -4`, `LevelInfo = 0`, `LevelWarn = 4`, `LevelError = 8`. Info = 0 so it's the int zero value and the default. Gaps of 4 leave room for custom in-between levels and match OpenTelemetry's mapping (subtract 9 to convert OTel DEBUG/INFO/WARN/ERROR ranges).
- `Level.String()` prints named levels or `NAME±n` (`INFO+2`); `MarshalText/JSON`, `UnmarshalText/JSON` (accepts names case-insensitively and offsets).
- `Leveler` interface (`Level() Level`) and `LevelVar` (atomic, goroutine-safe mutable level; zero value = Info) enable dynamic reconfiguration.

### 1.3 `context.Context` propagation

- `Log`/`LogAttrs` and the `*Context` convenience methods (`InfoContext`, …) take `ctx` first; plain methods use `context.Background()`. Context reaches `Enabled`/`Handle` **solely so handlers can read values** (e.g., trace/span IDs); docs warn cancellation must not affect record processing.
- slog itself puts **nothing** in the context — no logger-in-context, no attr propagation. Attrs travel via `With` → `WithAttrs` on the handler.
- Mapping to Dart: the natural analogue is `Zone` values (see §3.1 — `package:logging` already captures the caller's `Zone` on each `LogRecord`).

### 1.4 Group semantics

- `slog.Group(key, args...)` / `GroupAttrs(key, attrs...)` produce `KindGroup` values. `Logger.WithGroup(name)` qualifies all subsequent attrs under the group; equivalent to wrapping the call's attrs in `slog.Group(name, …)` that ends with the log event.
- Rendering is handler-defined: `TextHandler` flattens to dot-qualified keys (`request.method=GET`), `JSONHandler` nests objects (`"request":{"method":"GET"}`). TextHandler's dotted keys are **ambiguous** — `a.b.c` can't be parsed back into group structure; docs recommend `ReplaceAttr` if you need faithful structure.
- Empty-name `WithGroup` is a no-op; empty groups are dropped; groups with empty keys are inlined.

## 2. `charmbracelet/log` (v2, `charm.land/log/v2`)

### 2.1 Surface

- One `Logger` struct over a `colorprofile.Writer`; a global package logger plus `log.New(w)` / `log.NewWithOptions(w, Options{…})`.
- `Options{TimeFunction, TimeFormat (default "2006/01/02 15:04:05"), Level, Prefix, ReportTimestamp, ReportCaller, CallerFormatter, CallerOffset, Fields []any, Formatter}` — all runtime-mutable afterward via `SetLevel/SetPrefix/SetTimeFormat/SetTimeFunction/SetOutput/SetColorProfile/SetFormatter/SetCallerFormatter/SetCallerOffset/SetStyles/SetReportTimestamp/SetReportCaller`.
- Level methods both plain and printf-style: `Debug/Info/Warn/Error/Fatal` + `Debugf…Fatalf`, `Print/Printf` (level `math.MaxInt`, always prints). `Fatal` logs then calls `os.Exit(1)`. Methods take `msg any` + alternating `keyvals ...any` (no typed attrs).
- `logger.With(kvs...)` returns a new logger carrying fields (shallow-copied styles, own mutex/buffer); `WithPrefix(prefix)`; `Helper()` marks calling functions to skip for caller reporting (testing.TB-style); `StandardLog(…)` adapts to `*log.Logger`.
- `context.go`: `WithContext(ctx, logger)` / `FromContext(ctx)` store/retrieve the logger itself in context — a different context story than slog.

### 2.2 Levels

`type Level int`: `DebugLevel=-4, InfoLevel=0, WarnLevel=4, ErrorLevel=8, FatalLevel=12` — deliberately aligned with slog plus `Fatal`. `noLevel = math.MaxInt` for `Print`. `ParseLevel` for strings. Filtering is a single `atomic` int: drop when `l.level > level`.

### 2.3 Formatter surface

- `type Formatter uint8` — a **closed enum**: `TextFormatter` (default), `JSONFormatter`, `LogfmtFormatter`; dispatch is a `switch` inside `Logger.handle`. Not user-extensible.
- Fixed keys feeding every formatter: `TimestampKey="time"`, `LevelKey="level"`, `CallerKey="caller"`, `PrefixKey="prefix"`, `MessageKey="msg"`. `handle()` assembles `[time, level, caller, prefix, msg, fields…, keyvals…]`; odd keyval counts append an `ErrMissingValue` sentinel.
- The `Logger` itself implements `slog.Handler` (`logger_121.go`): `Enabled`/`Handle` flatten record attrs into keyvals; `WithAttrs` → `With`; **`WithGroup` does not nest — it appends the group name to the logger's *prefix* (`prefix.name`)**, collapsing slog's group semantics into a label.

### 2.4 Styling

- `Styles` struct = fixed slots: `Timestamp, Caller, Prefix, Message, Key, Value, Separator` (`lipgloss.Style`), plus `Levels map[Level]lipgloss.Style` and per-key overrides `Keys`/`Values map[string]lipgloss.Style`. `DefaultStyles()`: keys/separators/caller faint, prefix bold+faint, level badges `SetString(UPPER).Bold().Width(5).Foreground(color)` — the style carries the badge *text* and width, not just color.
- Styling applies only to `TextFormatter`; output is wrapped in `charmbracelet/colorprofile.Writer` which detects the color profile and strips ANSI automatically for non-TTY/limited terminals; `SetColorProfile` forces it. README: "styling is disabled if the output is not a TTY."

### 2.5 Multiline rendering (`text.go`)

- Single-line `k=v` pairs; `=` separator. Values needing quoting (space/`=`/`"`/non-print) are quoted and escaped (`escapeStringForOutput`, hclog-derived); non-printable runes become `\n`-style or `\xNN`/`\uXXXX` escapes.
- **Values containing `\n`** render as a continuation block: `key=` then newline, each subsequent line prefixed with the styled `  │ ` indent separator.
- The **message itself is not split** — `fmt.Sprint(msg)` is rendered inline, so embedded newlines in `msg` leak raw newlines into the line. (logsmith's two logger kinds resolve exactly this ambiguity.)
- Quirk: a `Level` not present in `st.Levels` is silently skipped (no badge) — and an entry in `Levels` with empty rendered string suppresses the level token too.

## 3. Dart `package:logging` and the pub.dev landscape

### 3.1 `package:logging` model (v1.3.0, dart.dev publisher, ~13.9M downloads)

- `Logger` is a named, dot-hierarchical, factory-constructed singleton: `Logger('a.b')` shares parent `Logger('a')` up to `Logger.root`. `Logger.detached(name)` opts out of the hierarchy. `hierarchicalLoggingEnabled` (global bool) enables per-logger `level`/listeners.
- Output is a **stream, not a handler**: `logger.onRecord` (`Stream<LogRecord>`) — you subscribe and format yourself; `log()`/convenience methods (`shout/severe/warning/info/config/fine/finer/finest`, `isLoggable`, `Logger.detached`). `message` may be `Object` or a zero-arg closure evaluated only if the level is enabled (lazy message building — cheap disabled logs).
- `Level(String name, int value)` — `Comparable`, java.util.logging-style scale: `ALL=0, FINEST=300, FINER=400, FINE=500, CONFIG=700, INFO=800, WARNING=900, SEVERE=1000, SHOUT=1200, OFF=2000` (higher = more severe; custom levels allowed). Default root level INFO.
- `LogRecord{level, message, loggerName, time, error, stackTrace, sequenceNumber, zone, object}` — no attrs/fields map; structure is limited to a single `object` payload plus `error`/`stackTrace`. Notably **`zone` captures the caller's `Zone`** and `log()` accepts a `Zone` argument — the ecosystem's existing precedent for Zone-as-context propagation.
- Gaps relevant to logsmith: no structured key-value attrs; no handler/formatter seam (every app hand-rolls `onRecord` formatting — hence `logging_appenders` exists); no stdout/stderr routing; no styling; global mutable singleton state; record mutation model is trivial (immutable fields, no `With`/groups).

### 3.2 Other pub.dev loggers (topic:logging, by downloads)

| Package | Downloads | Model |
|---|---|---|
| `logging` 1.3.0 | 13.7M | above |
| `logger` 2.8.0 (sourcehorizon.org) | 3.53M | `LogFilter`→`LogPrinter`→`LogOutput` pipeline. `PrettyPrinter` (box-drawing, emoji per level, `methodCount`/`errorMethodCount` stack frames, `lineLength`, `colors`, `dateTimeFormat`), `SimplePrinter`, `PrefixPrinter`, `LogfmtPrinter`. `Level` enum `all=0, verbose=999, trace=1000, debug=2000, info=3000, warning=4000, error=5000, wtf=5999, fatal=6000, nothing=9999, off=10000`. Methods `t/d/i/w/e/f`. `DevelopmentFilter` silences everything in release mode. No structured attrs — `LogEvent{level,message,error,stackTrace,time}`; recommends `io.stdout.supportsAnsiEscapes`/`terminalColumns` for auto-detect. |
| `talker`/`talker_logger` 5.x | ~364k | Flutter-oriented: typed log subclasses, filters/formatters, history, error handling. Heavy, widget-ecosystem-coupled. |
| `logging_appenders` 2.x | 13.9k | `onRecord` appenders for `package:logging`: print, file rotation, remote (Loki/Graylog/Logz). Confirms the "no built-in handlers" gap. |
| `simple_logger` | 13.4k | thin wrapper with caller info. |
| `mason_logger` | — | CLI logger: `LogTheme` of `LogStyle` typedefs over fixed slots (detail/info/err/warn/alert/success); routes `err`/`warn`/`alert` → stderr, `info`/`success`/`detail` → stdout; uses `package:io` `AnsiCode`s; wraps stdio via `dart:io` `IOOverrides` for testability. |

No Dart logger offers: typed attrs, slog-style handler groups, formatter-as-pluggable-typed-class, a stream policy, or a theme corpus. That's the open niche logsmith fills.

### 3.3 Name collision check

- `https://pub.dev/packages/logsmith` → **404** (as of 2026-11-25): the name is available.
- `pub.dev/packages?q=logsmith` returns only fuzzy `-smith` names — `flagsmith`, `smithy`/`smithy_aws` (AWS Smithy runtime), `monosmith`, `depsmith_sdk`, `list_smith` — none logging-related, none visually confusable with "logsmith". `logger`, `logging`, `loggy` (Flutter logger) exist but differ enough. **No collision.**

## 4. Dart ANSI / terminal-capability landscape

### 4.1 `dart:io` built-ins

- `Stdout` (`stdout`, `stderr`): `hasTerminal` (is a TTY attached), `supportsAnsiEscapes`, `terminalColumns`/`terminalLines` (throw `StdoutException` when no terminal), `lineTerminator`, `nonBlocking`.
- `Stdin` mirrors: `hasTerminal`, `supportsAnsiEscapes`, `echoMode`/`echoNewlineMode`/`lineMode`.
- `stdioType(stdin|stdout|stderr)` → `StdioType.{terminal, pipe, file, socket, other}` — precise pipe-vs-terminal detection (throws `FileSystemException` if the handle is closed).
- **`supportsAnsiEscapes` semantics** (from `stdio.dart` docs): best-effort. On stdout, `TERM` containing `xterm` counts as support (stdin additionally accepts `screen`, `rxvt`, `tmux`); on Windows it keys off OS build numbers (≥1511 output, ≥1607 input). **`TERM=dumb` is implicitly handled (absence of a matching TERM), but `NO_COLOR` and `COLORTERM` are not consulted at all** — no Dart core mechanism honors NO_COLOR, and neither `package:io`, `ansicolor`, nor `cli_util` checks it. logsmith must read `Platform.environment['NO_COLOR']` itself (per no-color.org: any non-empty value disables color).

### 4.2 Styling / escape packages

| Package | Notes for logsmith |
|---|---|
| `package:io` (`io/ansi.dart`, dart.dev-adjacent) | `AnsiCode` + constants for 16 fg/16 bg colors and styles (bold, dim, italic, underlined, reverse, blink, crossedOut, hidden + resets); `code.wrap(s)`, `wrapWith(s, codes)`. `ansiOutputEnabled` = `Zone.current[AnsiCode] ?? (stdout.supportsAnsiEscapes && stderr.supportsAnsiEscapes)` — a **Zone-scoped override** (`overrideAnsiOutput(true, body)`) that's a clean testability pattern. 8-color only; no 256/RGB. |
| `ansicolor` 2.0.3 (google) | `AnsiPen` xterm-256 + RGB (`..rgb(r,g,b)`/`..xterm(n)`); global `ansiColorDisabled` kill-switch; relies on stdio detection but admits it can be wrong ("try setting ansiColorDisabled = false"). Mutable global state — the thing to avoid. |
| `cli_util` `Ansi` (tools.dart.dev) | instance `Ansi(bool useAnsi)` with `red/bold/…` getters that return `''` when disabled; `Ansi.terminalSupportsAnsi` wraps `stdout.supportsAnsiEscapes`. Minimal palette; the "return empty string when disabled" trick keeps call sites clean. |
| `ansi_escapes` 2.0.1 | cursor/erase sequences (`cursorUp`, `eraseLines`, …) — for interactive progress UIs, not needed for v1 single/multiline logging. |
| `ansi_escape_codes` 4.x | newer toolkit incl. parsing/stripping ANSI from strings — useful for width-aware truncation or tests that strip styles. |
| `tint`, `chalkdart`, `dart_console`, `console`, `dcli_terminal` | chalk-style `String` extensions / heavier console frameworks; more surface than a logging library should depend on. |
| `mason_logger` | precedent for a `LogTheme` (typedef styles per slot) + `IOOverrides`-based stdio injection for tests. |

## 5. Implications for logsmith

**Borrow:**

- slog's skeleton almost verbatim: `Logger` → `Record(time, level, message, attrs, source?)` → `Handler` interface (`enabled`/`handle`/`withAttrs`/`withGroup`); `logger.with(...)` producing a new logger whose attrs are pre-rendered once by the handler; `Attr{key, value}` + typed constructors; `LogValuer`-style deferred values (Dart: a `ValueResolver`/callable) so expensive values aren't computed for disabled levels; `LevelVar`-style mutable level for dynamic reconfiguration; `ReplaceAttr`-style rewrite hook for redaction; empty-group drop / empty-key inline rules; built-in keys (`time`/`level`/`msg`/`source`) as overridable constants.
- slog's int `Level` with 4-wide gaps (`-4/0/4/8`) — Dart int with custom-nameable levels; charm's `Fatal=12` as an optional extra. Both align, making logsmith's level story familiar.
- charm's `Options`-style logger construction + runtime setters, `Helper()`-style caller-frame skipping, prefix support, and the `colorprofile`-inspired **wrap-the-sink** approach so ANSI is stripped when the target isn't a TTY.
- charm's `Styles` fixed-slot shape for the Theme (level badge, timestamp, key, value, message, separator/caller/prefix) — matches the already-settled Theme definition — but as a *typed* Dart class, and **port the badge-text-in-style idea** (`SetString`+`Width`) so themes control level label text and padding.
- charm's `  │ `-indented continuation lines for multiline values.
- `package:logging`'s lazy-message closure idea generalized to lazy *attrs*; its `LogRecord.zone` precedent supports using Zones for context-style propagation.
- `package:io`'s Zone-scoped `overrideAnsiOutput` and `mason_logger`'s `IOOverrides` patterns for testability and forced color.
- `mason_logger`'s per-method stream routing as prior art for the settled `StreamPolicy` (though logsmith's is level-threshold based, which is better).

**Avoid:**

- package:logging's global-singleton/hierarchical-by-name registry, stream-not-handler output seam (forces every consumer to re-implement formatting), and absence of structured attrs.
- `package:logger`'s enum-only levels (no custom levels), `DevelopmentFilter` silent-in-release behavior, and monolithic `PrettyPrinter` where styling, layout, and emission are fused.
- charm's closed `Formatter` enum + `switch` dispatch — logsmith's formatters should be typed classes (pluggable), not an enum. Also charm's conflation of `WithGroup` into the *prefix* (it discards group structure); keep slog's real group semantics. And the charm quirk where a missing style-map entry silently drops the level badge — make slot absence an explicit "no badge" vs "default style" decision.
- slog TextHandler's ambiguity: dot-flattened group keys can't be round-tripped. For structured formatters (JSON/YAML/TOML/Mace) emit real nesting; document flattening where used.
- `ansicolor`'s mutable global `ansiColorDisabled`; prefer per-handler/per-formatter capability detection + an explicit override.
- `Fatal` calling `os.Exit(1)` from a library (charm): if logsmith offers a fatal level, keep exit policy the app's choice — a handler option, not a hard exit.
- Assuming `supportsAnsiEscapes` suffices: it ignores `NO_COLOR`/`COLORTERM` and only knows `xterm` on POSIX. Capability detection = `stdioType(…) == terminal` + `supportsAnsiEscapes` + explicit `NO_COLOR` check + optional `FORCE_COLOR`/`COLORTERM` handling, overridable per handler.
- charm styling tied to TextFormatter only is fine for v1, but keep the theme application inside the *text formatter*, not the logger, so other formatters can't be polluted by ANSI.
