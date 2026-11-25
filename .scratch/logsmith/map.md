# logsmith — Wayfinder Map

Label: wayfinder:map

## Destination

A written spec for logsmith v1 — API surface, formatter/theme architecture, and stream policy — ready to hand off to an implementation session. This map resolves decisions, not code.

## Notes

Domain: Dart package for pub.dev. Terminal-only for v1 (pure Dart, `dart:io`, ANSI).

Settled at charting time (2026-11-25 grilling round):

- v1 output is a **spec**, not code — implementation is a later effort.
- Pure Dart / terminal only; Flutter support deferred to a later version.
- "Typed" = typed API: typed log attributes (`Attr<T>`) + typed formatter classes with typed options. No runtime schema validation.
- Mace support = a `MaceFormatter` emitting Mace-syntax records per entry. No schema export, no live `mace` binary. (Corrected fact: Mace HAS an official Dart binding — `mace_dart` on pub.dev, FFI to the processor library, but it's evaluation-only (no encoder), so the own-emitter decision stands; it serves as the dev-test conformance oracle.)
- stdout/stderr: categorical level-based routing (warning+ → stderr) with configurable threshold and per-handler overrides — a `StreamPolicy`.
- ~50 default themes **ported from an existing corpus**; a theme is a typed bundle of ANSI styles over fixed slots (level badge, timestamp, key, value, message).
- Single-line vs multiline = **two logger kinds** chosen at construction, not a formatter mode.
- Core model = slog skeleton (Logger → Record → Handlers, `logger.with(...)` attrs, custom levels) + thin printf-style convenience methods.
- Inspired by Go's `log/slog` and `charmbracelet/log`.
- Standing preference: APIs must be **declarative and Dart-idiomatic** (named params, immutable config, no Go-isms that fight the language).

Skills to consult per ticket: `grilling` + `domain-modeling` for grilling tickets, `research` for research tickets, `prototype` for prototype tickets.

## Decisions so far

<!-- one line per closed ticket: gist + link -->

- [Research the Dart and Go logging landscape](issues/01-research-logging-landscape.md): slog's Handler contract, level ints, and group semantics mapped; charm's closed formatter enum and fixed-slot Styles studied; `package:logging`/`package:logger` leave the typed-attrs + handler + theme niche open and `logsmith` is free on pub.dev; NO_COLOR needs manual handling, `package:io` AnsiCode/`mason_logger` are the best-fit patterns. Detail: [logging-landscape.md](research/logging-landscape.md)
- [Research theme corpora with 50+ named schemes](issues/03-research-theme-corpora.md): base16 (373 MIT schemes, explicit `variant: dark\|light`) recommended as primary corpus, supplemented by catppuccin (4 flavors) and picks from Gogh (1,257 themes); iTerm2-Color-Schemes is a bulk-import trap (GPL contamination, no dark/light metadata). Detail: [theme-corpora.md](research/theme-corpora.md)
- [Research Mace output-record syntax for a Dart emitter](issues/02-research-mace-emitter-syntax.md): a bare `{ key: value }` literal is valid Mace (canonical print: sorted keys, 2-space indents, double-quoted strings); absence = omit the key (`null` is top-level only); one-record-per-file means a log stream needs application-level "Mace-lines" framing; gotchas: letter-led NFC keys, `$(` interpolation hazard, no NaN/Inf floats. Detail: [mace-emitter-syntax.md](research/mace-emitter-syntax.md)
- [Decide the core Record, level, and Attr model](issues/04-core-record-level-model.md): `Level` wraps an int (trace/debug/info/success/warning/error/fatal + custom — success is info-valued with a distinct identity); `Attr<T>` over a closed serializable set + `Attr.any` escape hatch; Record carries optional name + error/stackTrace (+ opt-in caller); nesting is data (Map attrs), no WithGroup; no context param — opt-in zone-reading maps zone keys to attrs.
- [Decide the logger kinds: single-line, multiline, boxed](issues/05-logger-kinds-singleline-multiline.md): one `Logger` class with `singleLine`/`multiline`/`boxed` named constructors; single-line escapes `\n`; multiline renders `  │ ` continuation indent on message AND values; **boxed** (added later) frames the entry with a heading top-rule (level+name+time), honored by text+logfmt; `kind` flag rides on the Record, formatters declare supported kinds and mismatches fail fast.
- [Decide the StreamPolicy API for stdout/stderr routing](issues/06-stream-policy.md): `StreamPolicy` on the Handler — `level(threshold: Level.warning)` default, `always(sink)`, `byLevel({...})`, custom-function escape hatch; one sink per record (fan-out = multiple handlers); handlers target `StringSink`/`IOSink` so stdout/stderr are just defaults.
- [Decide the v1 formatter set and their typed options](issues/07-formatter-set-typed-options.md): six formats — themed text, JSON, YAML, TOML, Mace, logfmt — consolidated into one `Emitter` facade with a method per format (`emitter.json(record, indent: 2)`); options are method params forwarded to underlying per-format encoders over a shared recursive value-walk; the Formatter seam is `String Function(Record)` (tear-off or option-binding closure); YAML/TOML emit via `yaml_writer`/`toml`; structured formats are kind-aware (multiline → block scalars, single-line → escaped strings).
- [Decide the v1 non-terminal sink surface](issues/10-sink-surface.md): ships `FileSink(flushOn:)` + `RotatingFileSink(maxBytes, maxFiles)` + `AsyncHandler` (bounded queue, drop-oldest, flush-on-exit); sink errors never throw — `onSinkError` hook, stderr fallback; network sinks, time-based rotation, and isolate-offloaded formatting deferred to future-work.
- [Research theme slot designs in other ecosystems](issues/13-research-theme-slot-designs.md): surveyed rustc diagnostics, rich, structlog, pino-pretty, tracing-subscriber, fern, lipgloss/charm — consolidated 30-row slot table; notable gaps in our list: caller location, muted-vs-emphasized axis, connector labels, error sub-slots, per-key overrides, transform hooks. Detail: [theme-slot-designs.md](research/theme-slot-designs.md)
- [Decide the Theme system architecture](issues/08-theme-system-architecture.md): const `Style` (16/256/truecolor + attrs) and const `Theme` of ~20 slots — core slots + muted/emphasized axis + connectors/brackets/caller + typed value split + error sub-slots + **border style + per-theme glyph set** (rounded/square/heavy/ASCII) for the boxed kind; themes ship paired dark/light with OSC-11 auto-switch; border fg defaults to the record's level color drawn from the active variant's accents; adaptive = pairing + color-depth quantization (truecolor→256→16); ANSI auto-strip wrapper honors NO_COLOR + Zone-scoped override; caller capture made opt-in to feed the caller slot.
- [Select the ~50 default themes](issues/09-default-theme-set.md): ~40 base16 (favoring dark+light families) + 4 catppuccin + ~6 Gogh; flat `Themes.catppuccinMocha`-style names; default = catppuccin mocha↔latte pair; documented base16→slot derivation table + per-theme overrides; themes declare their `pair`, auto-switch follows it with catppuccin fallback.
- [Decide top-level API ergonomics](issues/11-api-ergonomics.md): top-level `info(...)`/`warning(...)` etc. delegate to swappable `defaultLogger`; `withAttrs()` replaces reserved `with()`; `info(msg, attrs:, error:, stackTrace:)` unifies sugar+structured; six level methods incl. `trace`(-8) + generic `log()`; package name `logsmith` confirmed.
- [Assemble the logsmith v1 spec](issues/12-assemble-v1-spec.md): destination reached — `docs/spec-v1.md` written; nine sections compile all ten decisions with Dart signatures + a provenance appendix. Perf targets deferred to implementation-phase (spec §7 notes), golden tests specified, time-rotation deferred to future-work.
- [Prototype the ~25 border theme set](issues/14-prototype-border-themes.md): all 25 ship — `BorderTheme` = 8 glyphs + heading placement + weight hint (`bold` recommended on the 14 thin sets, overridable by Theme's border style). Prototype: `example/prototype_border_themes.dart`.

## Not yet specified

<!-- empty: all fog graduated or was folded into the spec as decisions/deferrals -->

## Out of scope

- Log aggregation integrations (Datadog/Sentry/etc. adapters) — ruled out at charting.
- Flutter/widget theming — deferred to a later version; v1 is terminal-only.
