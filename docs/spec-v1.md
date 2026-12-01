# logsmith v1 — Specification

A Dart structured-logging library inspired by Go's `log/slog` and `charmbracelet/log`. Terminal-first, declarative, Dart-idiomatic. Compiled from the logsmith wayfinding map (`.scratch/logsmith/`) — every section traces to a resolved ticket.

Design tenets: **declarative** (named params, immutable const config) and **Dart-idiomatic** (top-level functions, named constructors, no Go-isms). Pure Dart, `dart:io` — no Flutter in v1.

## 1. Core model

### 1.1 `Level`

Wraps an `int` for ordering; slog-compatible values plus `trace` and `fatal`:

```dart
abstract final class Level {
  static const trace   = Level._(-8, 'TRACE');
  static const debug   = Level._(-4, 'DEBUG');
  static const info    = Level._(0,  'INFO');
  static const success = Level._(0,  'SUCCESS'); // info-valued, distinct identity
  static const warning = Level._(4,  'WARN');
  static const error   = Level._(8,  'ERROR');
  static const fatal   = Level._(12, 'FATAL');
  const factory Level.custom(int value, String name);
}
```

Custom levels route and filter by int comparison. `success` shares info's severity (int 0) but keeps a distinct identity — it filters like info yet renders its own light-green badge/glyph.

### 1.2 Attributes

Attrs are string-keyed map entries over a **closed serializable set**:

- values ∈ `String`, `num`, `bool`, `DateTime`, `Duration`, `Uri`, and `Iterable`/`Map` thereof
- custom objects are serialized explicitly by the caller before being added as attrs
- Map-valued attrs express nesting — **no group machinery** (`withGroup` does not exist); structured formats nest, text/logfmt dot-flatten

### 1.3 `Record`

Immutable value produced by a logger, consumed by handlers:

```dart
class Record {
  final DateTime time;
  final Level level;
  final String message;
  final Map<String, Object?> attrs;     // normalized closed-set values
  final String? name;                   // logger name, e.g. 'my.service'
  final Object? error;
  final StackTrace? stackTrace;
  final LoggerKind kind;                // singleLine | multiline | boxed
  final String? caller;                 // populated only when capture is enabled
  final IsolateIdentity? isolate;       // populated only when capture is enabled
  final Zone zone;                      // caller's Zone.current
}
```

Caller-frame capture is **opt-in** (lazy frame walk, off by default) — it feeds the theme's caller slot. Isolate identity capture is likewise opt-in and layered: a stable process-local numeric token is always present, the VM service ID is included when the runtime exposes it, and `debugName` is included when assigned. Dart does not expose guaranteed ordinal isolate IDs, so the numeric token is identity data rather than a monotonic sequence.

`Record.copyWith` uses an internal sentinel for nullable metadata: omitting an argument preserves the field, while passing `null` explicitly clears it.

## 2. Logger

One `Logger` class; **kind chosen at construction** via named constructors:

```dart
final log = Logger.multiline(
  name: 'billing',
  handlers: [...],
  captureCaller: false,
  captureIsolate: false,
);

// call sites — sugar and structured unified
log.info('charged ${user.id}', attrs: {'amount': 19.99});
log.error('charge failed', error: e, stackTrace: s);
log.trace('entering retry loop');

// persistent attrs — `with` is reserved; this is the Dart spelling
final req = log.withAttrs({'request_id': id});
req.info('still structured');
```

- **Kinds**: `Logger.singleLine` escapes embedded `\n` in message/values to the literal `\n` (one line per entry). `Logger.multiline` renders `  │ ` continuation indent on message **and** value lines. `Logger.boxed` wraps the entry in a full border frame — the top rule carries a heading: level badge + logger name + timestamp. Boxed is honored by the **text and logfmt** formatters; structured formats treat it like multiline (block scalars — machine output stays frame-free).
- **Level methods**: `trace debug info success warning error fatal` + generic `log(level, msg, {attrs, error, stackTrace})`.
- **Global surface**: top-level functions `info(...)`, `warning(...)`, … delegate to a swappable `defaultLogger` (`print()`-style convenience).
- **Context**: no `context` parameter. Explicit scoping = `withAttrs`. Opt-in **zone reading**: a handler option maps chosen `Zone.current` keys into record attrs (precedent: `LogRecord.zone`, `package:io` zone-scoped ANSI). Isolate capture records identity metadata only; it is not context propagation.

## 3. Pipeline

```dart
Handler(
  format: emitter.json,                  // String Function(Record)
  kinds: {LoggerKind.singleLine, LoggerKind.multiline},
  policy: const StreamPolicy.level(),
  sink: stdout,
)
```

- **`format`** — the formatter seam is the function signature `String Function(Record)`. Anything with that shape works.
- **`kinds`** — declared supported logger kinds; a kind/format mismatch fails fast at wiring (default: both).
- **Fan-out** — a handler resolves each record to exactly one sink; tee = multiple handlers.

### 3.1 `Emitter` — the format facade

One class, a method per format; options are method params forwarded to underlying per-format encoders over a shared recursive value-tree walk. Structured timestamps normalize to UTC ISO 8601 so local `DateTime` values remain unambiguous:

```dart
final emitter = Emitter();

emitter.text(record, theme: Themes.catppuccinMocha);
emitter.text(record, maxValueLength: 120);  // terminal-only scalar truncation
emitter.json(record, indent: 2);        // indent: null → compact
emitter.yaml(record);
emitter.toml(record);
emitter.mace(record);
emitter.logfmt(record);

// tear-off into a handler, or bind options with a closure
Handler(format: emitter.json, ...);
Handler(format: (r) => emitter.json(r, indent: 4), ...);
```

| Format | Emission | Notes |
|---|---|---|
| `text` | own renderer | themed; `\n` escapes (single), `│` blocks (multiline), full border frame + heading (boxed) |
| `json` | `dart:convert` | `JsonEncoder.withIndent`; always escapes — effectively kind-agnostic |
| `yaml` | own emitter | kind-aware: multiline/boxed → `|` block scalars, single-line → escaped; arbitrary string keys are quoted faithfully |
| `toml` | `package:toml` 0.18 (`TomlDocument.fromMap`) | kind-aware: multiline/boxed → `"""` multiline strings vs escaped |
| `mace` | own emitter | kind-aware like yaml/toml; see §3.2 |
| `logfmt` | own emitter | `k=v`, charm-style quoting; honors boxed kind with the border frame like text |

### 3.2 Mace specifics

Each entry emits one Mace-syntax output record — bare `{ key: value }` literals are valid Mace documents. Canonical print: sorted keys, 2-space indents, double-quoted strings, no trailing comma. Rules from the Mace spec:

- Absence = omit the key; `null` never appears nested (it's a top-level omission marker only)
- Keys must be letter-led NFC identifiers — sanitize attr keys at emit time
- `$(` inside double-quoted strings is an interpolation hazard — escape as `\u0024(`
- No `NaN`/`Inf`/sign-prefix literals — non-finite numbers fall back to a documented representation
- Mace is one-record-per-file: a log stream is an **application-level "Mace-lines" framing** (one record per entry), documented as such

Emitter implementers: `.scratch/logsmith/research/mace-emitter-syntax.md` holds the full emission grammar, worked examples, the key-sanitization algorithm, and open questions; the Go codec's encoder (`github.com/louiss0/mace`, `codec/pkg.go` + `internal/processor`) is the reference implementation.

**Conformance oracle**: `mace_dart` (pub.dev, official FFI bindings — `transform(source)` evaluates Mace to Dart values). It is evaluation-only (no encoder), so it can't emit for us — but conformance tests should feed emitted Mace records through `transform()` to prove parse-back conformance. Caveats: requires a staged native lib (`bin/<target>/`), no musl/windows-arm64, `dart compile exe` unsupported, and a newer Dart SDK than logsmith itself. It therefore lives in the isolated `tool/mace_conformance` harness rather than the package's dev dependencies; logsmith's emitter stays pure Dart so no runtime dep lands on users.

## 4. `StreamPolicy` — the stdout/stderr rule

Held on the Handler; the **categorical default** is level routing:

```dart
const StreamPolicy.level(threshold: Level.warning);   // warning+ → stderr
StreamPolicy.always(sink);                            // everything → one stream
StreamPolicy.byLevel({Level.fatal: fileSink, ...});   // arbitrary per-level
StreamPolicy.custom((record) => sink);                // escape hatch
```

Unmapped levels fall back to the threshold rule; custom `Level`s compare by int.

## 5. Sinks

Handlers write to `StringSink`/`IOSink` — `stdout`/`stderr` are just defaults (testable via fake sinks).

| Sink | Behavior |
|---|---|
| `FileSink(path, {append: true, flushOn: Level.error})` | IOSink-backed buffered writes; flush on error/fatal and on close |
| `RotatingFileSink(path, {maxBytes, maxFiles})` | `app.log` → `app.1.log` on size; retains N files |
| `AsyncHandler(inner, {capacity})` | wraps a handler; bounded queue drained off the call path; **drop-oldest** when full; flush on exit/fatal; no isolate spawn |

**Failure model**: sink errors never throw into app code. Optional `onSinkError` callback (default: fallback line to stderr); `AsyncHandler` reports queue-drops through the same hook.

## 6. Themes

```dart
const class Style {
  final fg, bg;                    // 16 / 256 / truecolor
  final bold, dim, italic, underline; // …
  String apply(String text);
}

const class Theme { /* ~20 Style slots below */ }
```

**Slots**: per-level badge (style + label + padding + bg/border), level glyph/icon, timestamp, logger name, message, attr key, attr value, separators/punctuation, `  │ ` marker, `muted`, `emphasized`, connector labels (`at`/`in`/`on`/`with`), brackets/wrappers, caller, isolate name/id, line-number gutter, ellipsis, hyperlink; typed value split `value.number/string/bool/null/url/duration` + per-key overrides; error sub-slots (exc type, exc message, frame fn, frame location, note, gutter/border); **`border`** style + a **`BorderTheme`** (25 bundled sets — rounded, light-square, heavy, double, single/double mixes, outer-block, full-block, 3 shaded, 4 dashed, corners-only, brackets, parens, star, diamond, circle, asterisk, ascii, ascii-equals, hash): each declares its 8 glyphs, heading placement in the top rule (left/center/right), and a weight hint (`bold` recommended on thin sets, overridable by the border style). ASCII `+-|` is the limited-terminal fallback. Prototype: `example/prototype_border_themes.dart`.

**Slot inheritance**: secondary metadata slots inherit unset style properties from `muted`; important content slots such as `message` and `error.type` inherit from `emphasized`. Explicit slot values — including explicit false booleans — always win.

**Variants**: themes ship **paired dark/light**; `Theme.pair` declares the sibling. `Handler.adaptiveText` performs the OSC-11 background probe automatically: it is skipped for non-terminal/color-disabled/machine-consumer output, buffers initial records for a bounded 50ms window, falls back to `COLORFGBG` and then the configured variant, and lets fatal records bypass adaptation. Manual override remains available through `ThemePair.forVariant` / `Theme.forVariant`. Level colors (incl. the border frame's fg, which defaults to the record's level color — error red, success light green, theme-overridable) draw from the **active variant's accent palette** — light variants never copy dark-variant accents (yellow-on-white is illegible).

**Color policy**: Per-output-target detection combines Terminal capability with Output audience. `stdout`/`stderr` use their own terminal state; custom sinks are non-terminal unless they implement `TerminalCapabilities`. Machine-consumer markers (`AI_AGENT`, `AGENT`, and supported vendor variables) disable styling even when a harness allocates a pseudo-terminal. Precedence is programmatic force > `NO_COLOR`/`CLICOLOR=0` > environment force variables (`FORCE_COLOR`/`CLICOLOR_FORCE`) > automatic detection. Disabled color removes SGR styling only, preserving hyperlinks; the explicit `AnsiSink` wrapper remains the all-ANSI/OSC stripping boundary (ADR 0001). Zone-scoped override for tests. **Adaptive**: variant pairing adapts to background, and emitted colors quantize down to the terminal's actual color profile (truecolor → 256 → 16) — no theme emits codes the terminal can't render.

**Bundled set** (~50): ~40 base16 + 4 catppuccin + ~6 Gogh. Flat names — `Themes.catppuccinMocha`, `Themes.base16Dracula`. Default: **catppuccin mocha ↔ latte**. Slots derive from a documented base16→slot table + per-theme overrides.

## 7. Testing & performance (spec-level)

- Golden-file tests per format per kind (six formats × two kinds), plus parse-back conformance: YAML/TOML output re-parses with real parsers, **Mace output validates through `mace_dart.transform()`** in the isolated `tool/mace_conformance` harness (native lib, platform- and SDK-limited); theme output tested with ANSI-stripped golden + style-position assertions
- Performance note for the spec's own honesty: v1 targets "no pathological allocation" — buffering writers, lazy message evaluation considered but not mandated; hard numeric targets are implementation-phase work

## 8. Future work (explicitly deferred)

- Flutter/widget theming — terminal-only v1
- Network sinks (HTTP, syslog) — the `StringSink`/Handler seam leaves the door open
- Time-based file rotation; isolate-offloaded formatting
- Scope/span theme slots, diff slots, per-slot transform hooks, whole-line tint
- Caller capture is implemented but **off by default** — enabling UX may evolve

## 9. Ruled out (out of scope)

- Log-aggregation integrations (Datadog/Sentry/etc.)

## Appendix — provenance

Each section traces to a resolved ticket in `.scratch/logsmith/issues/` (see `.scratch/logsmith/map.md` → Decisions so far): core model (04), logger kinds (05), StreamPolicy (06), emitter/formats (07), theme architecture (08), theme set (09), sinks (10), ergonomics (11); research: landscape (01), Mace syntax (02), theme corpora (03), slot designs (13).
