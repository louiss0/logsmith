# Research: styleable-slot vocabularies in other ecosystems' logging/output theming

Ticket: `.scratch/logsmith/issues/13-research-theme-slot-designs.md`
Date: 2026-11-25

## Question

What named *styleable slots* do other ecosystems' logging/output theming systems define, beyond logsmith's current list — per-level badge (text + padding), timestamp, logger name, message, attr key, attr value, separators/punctuation, ` │ ` continuation marker, error/stackTrace? Survey: Rust (owo-colors, yansi, termcolor, tracing-subscriber, pretty_env_logger, fern, Cargo/rustc diagnostics), Python (rich, structlog), JS (chalk, pino-pretty), Go (lipgloss/charm).

## TL;DR

Slot vocabularies range from ~5 (fern: level colors only) to ~170 named styles (rich's `DEFAULT_STYLES`). The most instructive for logsmith are **structlog's `ColumnStyles`** (12 slots, almost a 1:1 analog of our list), **charmbracelet/log's `Styles`** (10 slots + *per-key override maps* — the only system with attr-level theming granularity), **tracing-subscriber's fmt formatters** (span scope, thread, and connector-label styling), **annotate-snippets/rustc's `Stylesheet`** (11 slots covering severity levels + gutter + diff addition/removal + emphasis), and **rich's `log.*` / `logging.*` / `traceback.*` namespace** (typed-value styling and a whole error-sub-slot family). Things logsmith's current list is missing: a **caller/source-location slot**, **typed attr-value styling** (number/string/bool/null), **per-key attr overrides**, **error sub-slots** (exc type / exc message / stack frame / frame location / error note), **connector-label and bracket/wrapper styles** (`at`, `in`, `with`, `[time]`, `[logger]`, `{…}` span braces), **scope/span names**, **diff addition/removal**, **emphasis/highlight within message**, **hyperlink/url**, **level glyph/icon**, and an explicit **dim/secondary ("muted") slot family** vs **emphasized** counterpart.

## Per-system slot inventory

### Rust — style primitives (no semantic slots, but define the attribute vocabulary)

These crates expose *style objects*, not named slots. Their attribute vocabularies bound what a logsmith `Style` can express:

- **termcolor `ColorSpec`** (docs.rs/termcolor 1.4.1): `fg`, `bg`, `bold`, `dimmed`, `italic`, `underline`, `strikethrough`, `intense`, `reset`. 9 attributes.
- **owo-colors `Style`** (docs.rs/owo-colors 4.4.0): fg/bg in 16 named + bright + `truecolor` + `default_color`; effects `bold`, `dimmed`, `italic`, `underline`, `blink`, `blink_fast`, `reversed`, `hidden`, `strikethrough`; generic `fg::<C>`/`bg::<C>`; `remove_*` for layering. Also `DynColors`/runtime parsing for theme files.
- **yansi `Style`/`Paint`** (docs.rs/yansi 1.0.1): same color + attribute set (`bold`, `dimmed`, `italic`, `underline`, `blink`, `invert`, `conceal`, `strike`, `bright`), plus unique **quirks**: `mask()` (omit a segment entirely when styling is off — e.g. emoji badges), `wrap()` (override inner resets so an opaque value is uniformly styled — *very* relevant to logsmith styling pre-styled message text), `linger()`/`resetting()` (style persists across values), and conditional `whenever()`. Experimental hyperlink support.
- **chalk** (JS, for comparison): modifiers `reset, bold, dim, italic, underline{,Double,Curly,Dotted,Dashed}, overline, inverse, hidden, strikethrough, visible` (visible = same trick as yansi mask — print only when colors enabled); 16 colors + bright, `rgb`/`hex`/`ansi256`, and a separate **underline color channel** (`underlineRed`, `underlineHex`…).

### Rust — logging formatters

- **fern `ColoredLevelConfig`** (src/colors.rs): the minimum viable slot system — exactly 5 named slots `error`, `warn`, `info`, `debug`, `trace`, each a `colored::Color` applied to the level word (or reused for whole-line tinting, see `examples/pretty-colored.rs`). Everything else in a fern line is plain format-args text.
- **pretty_env_logger** (src/lib.rs, v0.6): format `{time} {LEVEL} {target:>w$} > {msg}`. Slots: timestamp (plain), **level** per-level color (TRACE magenta, DEBUG blue, INFO green, WARN yellow, ERROR red), **target** bold and auto-padded to the widest seen (`max_target_width` — an interesting "align columns over time" trick), `>` separator, message. 4 styled elements.
- **env_logger** (basis of the above): writes `timestamp LEVEL target> args` with per-level styles; kv-pair support (`key=value` in record args).
- **tracing-subscriber `fmt`** (`src/fmt/format/mod.rs`, `pretty.rs`) — the richest Rust log formatter:
  - `Full`: **timestamp** = dimmed; **level** = per-level color (TRACE purple, DEBUG blue, INFO green, WARN yellow, ERROR red); **span scope** = `span-name{fields}` with name and `{`/`}` braces **bold**; `:` separators, **target**, **filename**, `file:line` colon, **line number** all **dimmed**; thread name/id; field `=` **dimmed**.
  - `Compact`: same dimmed vocabulary, abbreviated 1-char level, span fields appended dimmed.
  - `Pretty`: **whole-line level tint** (everything in the first line takes the level color; field names additionally bold); continuation block lines indented with connector words **`at`** (file:line), **`on`** (thread), **`in`** (span scope), **`with`** (span fields) rendered dimmed+italic; span names bold. This is the clearest precedent for logsmith's ` │ ` continuation marker having its own style plus *connector labels*.

### Rust — rustc/Cargo diagnostics (the gold standard)

- **annotate-snippets `Stylesheet`** (rust-lang/annotate-snippets-rs `src/renderer/stylesheet.rs` + `mod.rs`) — rustc's current renderer, 11 named slots:
  `error`, `warning`, `info`, `note`, `help` (5 annotation severities, each BrightX+bold), `line_num` (gutter line numbers, bright-blue bold), `emphasis` (bold; used for the `primary_title`), `none` (explicit no-style slot), `context` (contextual/`AnnotationKind::Context` marks, bright-blue bold), `addition` (suggested-added text, bright-green), `removal` (suggested-removed text, bright-red).
  Report-level elements styled through these: title `level: message` + `[code]` id (e.g. `E0432`), ` --> origin:line:col` origin line, `|`/`│` gutters, `^^^`/`---`/underlined primary vs secondary annotations, `= note:`/`= help:` footers, suggestion diffs. Also `DecorStyle::Unicode|Ascii` — decor glyph set is theme-able.
- **Legacy rustc `Style` enum** (rustc_errors `src/snippet.rs`, ≤1.78) — the pre-vendor vocabulary: `MainHeaderMsg`, `HeaderMsg`, `LineAndColumn`, `LineNumber`, `Quotation`, `UnderlinePrimary`, `UnderlineSecondary`, `LabelPrimary`, `LabelSecondary`, `NoStyle`, `Level(Level)`, `Highlight`, `Addition`, `Removal`. Notable ideas still useful: **primary vs secondary underline/label pair** and a distinct **Quotation** slot for back-quoted code spans inside messages.
- **Cargo `cargo-util-terminal` `style.rs`** — ~20 named styles: `NOP`, `HEADER`/`USAGE`/`GOOD`/`VALID` (bright-green/cyan bold status words like "Compiling"), `LITERAL`, `PLACEHOLDER`, `ERROR`, `WARN`, `NOTE`, `INVALID`, `TRANSIENT`, `CONTEXT`, `UPDATE_ADDED/REMOVED/UPGRADED/DOWNGRADED/UNCHANGED` (a diff/patch family), `DEP_NORMAL/BUILD/DEV/FEATURE` (category-tagged entries). Demonstrates styling **status/badge words** and **dependency-update categories**, not just log fields.

### Python — rich `DEFAULT_STYLES` (rich/default_styles.py)

A flat namespaced dict, ~170 style names; `Style` = fg color, bgcolor, bold, dim, italic, underline, blink, blink2, reverse, conceal, strike. Relevant namespaces:

- **Logging handler**: `log.time` (cyan dim), `log.level` (null), `log.message` (null), `log.path` (dim — caller file), `logging.keyword` (bold yellow — extra kwargs), `logging.level.{notset,dim | debug green | info blue | warning yellow | error red bold | critical red bold reverse}` — **per-level styles are named tokens in the theme**, user-overridable.
- **Traceback**: `traceback.{error, border, border.syntax_error, text, title, exc_type, exc_value, offset, error_range, note, group.border}` — a whole sub-theme for errors: exception type vs value vs file offset vs offending range vs note lines vs frame border.
- **Typed value reprs**: `repr.{number, str, bool_true, bool_false, none, url, uuid, call, path, filename, ellipsis, indent, error, brace, comma, tag_*, attrib_*}` and `json.{brace, comma, colon, key, str, number, bool_true, bool_false, null}` — **value styling by data type**, including distinct true/false and punctuation slots.
- **Structure/navigation**: `repr.indent` (green dim), `tree.line`, `scope.{border, key, key.special, equals}`, `iso8601.{date, time, timezone}` (timestamp sub-parts!), `rule.line`, `markdown.*` (a full element theme incl. `markdown.hr` dim, `markdown.item.bullet`), `progress.*`/`bar.*`/`spinner`, `prompt.{default, invalid, choices}`, `inspect.*`.

### Python — structlog `dev.ConsoleRenderer` (src/structlog/dev.py)

**`ColumnStyles` dataclass (25.5+) — the closest analog to logsmith's Theme**: `reset`, `bright`, `level_{critical, exception, error, warn, info, debug, notset}`, `timestamp`, `logger_name`, `kv_key`, `kv_value`. Defaults: timestamp=DIM, logger_name=BLUE, kv_key=CYAN, kv_value=MAGENTA, levels colored + `bright`.

Rendering model is a **column list** (`Column(key, ColumnFormatter)`): timestamp, `[level]` (bracketed, padded to longest level name — `pad_level`), **event** (message, `bright`, padded to `pad_event_to` = 30 chars — column alignment!), `[logger]`/`[logger_name]` (bracketed via formatter `prefix`/`postfix`), then default `key=value` columns (`key_style` + literal `=` + `value_style`, optional `width`, `prefix`/`postfix`), then `stack` and exception via a pluggable `exception_formatter` (plain / `RichTracebackFormatter` / better_exceptions). `KeyValueColumnFormatter` is essentially a **per-key slot object**: key style, value style, reset, repr fn, width, prefix, postfix — and `key_style=None` renders value-only.

### JS — pino-pretty (lib/colors.js, lib/pretty.js, lib/utils/prettify-*.js)

Named colorizer slots: **per-level-number** colors (10 trace gray … 60 fatal bgRed) + `default` (white fallback/`USERLVL`), `message` (cyan), **`greyMessage`** (gray — a dimmed *secondary message* variant, unique to pino-pretty), `property` (magenta). `customColors` overrides any of these; `useOnlyCustomProps` restricts to them.

Rendered elements: `[time]` (bracketed; per-key `customPrettifiers.time`), level label (`levelFirst` option swaps order), **metadata group** `(name/pid on hostname)` and **`<caller>`** (both per-key prettifiable: `name`, `pid`, `hostname`, `caller`), `: msg`, indented `key: value` object dump (per-key prettifiers for any field incl. `err`), error `stack` indented under the line, `errorProps` siblings as `key: value`. Notable: **customPrettifiers receive the whole log + a `colors` palette handle**, i.e. slots double as per-key formatting hooks.

### Go — charmbracelet

- **lipgloss `Style`** (set.go): the attribute vocabulary — fg/bg color, `bold`, `italic`, `faint` (≙ dim), `underline` + **UnderlineStyle** (single/double/curly/dotted/dashed) + **UnderlineColor**, `strikethrough`, `reverse`, `blink`, width/height, align h/v, padding (+padding char), margin (+margin char + margin bg), **border** (Normal/Rounded/Thick/Double/Block/Hidden + per-side fg/bg), max width/height, tab width, `Transform` (arbitrary string→string per slot!), `link`/linkParams (hyperlinks). `AdaptiveColor`/`LightDark` = paired light/dark variants.
- **charmbracelet/log `Styles`** (styles.go) — *the* log-slot vocabulary: `Timestamp`, `Caller` (faint), `Prefix` (bold+faint — logger prefix/scope), `Message`, `Key` (faint), `Value`, `Separator` (faint), `Levels map[Level]Style` (SetString'd to fixed `Width(5)` + per-level color), **`Keys map[string]Style`** and **`Values map[string]Style`** — per-attribute-name style overrides, unique to charm.
- **glamour styles/*.json** (dark.json shown): a markdown-rendering theme keyed by element — `document`, `block_quote` (`indent_token: "│ "` — the same continuation-glyph idea), `list` (`level_indent`), `heading`/`h1`–`h6` (per-level prefix/suffix/fg/bg/bold), `text`, `emph`, `strong`, `strikethrough` (`crossed_out`), `hr` (`format` string), `item` (`block_prefix "• "`), `enumeration`, `task` (`ticked "[✓] "`/`unticked` glyphs), `link`/`link_text`, `image`/`image_text`, `code`/`code_block` + nested **`chroma.*` syntax-token styles** (`keyword`, `literal_string`, `name_function`, … **`generic_inserted`/`generic_deleted` for diffs**), `table`, `definition_*`. Shows how deep a "slot per rendered element" scheme can go.

## Consolidated candidate slot list for logsmith

| # | Slot | Status | Best precedent |
|---|---|---|---|
| 1 | Per-level badge (text, padding, width, per-level style) | ✅ existing | every system; charm `Levels` map, structlog `level_*` |
| 2 | Timestamp | ✅ existing | structlog `timestamp`, rich `log.time`, tracing dimmed |
| 3 | Logger name / target | ✅ existing | structlog `logger_name`, charm `Prefix`/target, tracing dimmed target |
| 4 | Message | ✅ existing | pino `message`, structlog `event` (bright + padded) |
| 5 | Attr key | ✅ existing | charm `Key`, structlog `kv_key` |
| 6 | Attr value | ✅ existing | charm `Value`, structlog `kv_value` |
| 7 | Separators/punctuation | ✅ existing | charm `Separator`, tracing dimmed `:`/`=`/`{`/`}` |
| 8 | Continuation marker ` │ ` | ✅ existing | glamour `indent_token "│ "`, tracing Pretty indented lines |
| 9 | Error/stackTrace | ✅ existing | pino error stack, rich `traceback.*`, structlog exception_formatter |
| 10 | **Caller / file:line location** | 🆕 new | charm `Caller` (faint), rich `log.path` (dim), tracing dimmed `file:line`, pino `<caller>` |
| 11 | **Dimmed secondary/meta style family** ("muted") | 🆕 new | tracing dimmed connectors, charm `Faint` on Caller/Key/Separator/Prefix, rich `log.path`, pino `greyMessage` |
| 12 | **Emphasized style** (bold accent inside message/meta) | 🆕 new | rustc `emphasis`/`Highlight`, rich `strong`, charm `Prefix` bold, tracing bold span names |
| 13 | **Connector labels** (`at`, `in`, `with`, `on`, `›`) | 🆕 new | tracing Pretty dimmed-italic `at`/`on`/`in`/`with`, pino ` on ` inside metadata |
| 14 | **Brackets/wrappers** (`[time]`, `[LEVEL]`, `[logger]`, `(pid on host)`, `<caller>`, `{attrs}`) | 🆕 new | structlog prefix/postfix, pino `[time]`/`<caller>`, tracing `{fields}` bold braces |
| 15 | **Scope/span name + scope attrs** | 🆕 new | tracing span name bold + `{k=v}`, charm `Prefix` |
| 16 | **Per-key attr overrides** | 🆕 new | charm `Keys`/`Values` maps, structlog `Column`/`KeyValueColumnFormatter` |
| 17 | **Typed attr values** (number/string/bool/null/url/duration) | 🆕 new | rich `repr.*`/`json.*` vocabulary |
| 18 | **Error sub-slots**: exc type, exc message, stack frame fn, frame location, error note, frame gutter/border | 🆕 new (refinement of #9) | rich `traceback.{exc_type, exc_value, offset, error_range, note, border}` |
| 19 | **Level glyph/icon** (✓ ✗ ⚠ ℹ ●, or masked emoji) | 🆕 new | glamour `task.ticked`, yansi `mask()`, rich `logging.level.*` reverse critical |
| 20 | **Badge background/border** | 🆕 new | pino level 60 `bgRed`, rich `code` reverse, lipgloss border props on a slot |
| 21 | **Thread/isolate name + id** | 🆕 new | tracing `display_thread_name/_id`, pino `pid` |
| 22 | **Hostname/pid metadata group** | 🆕 new | pino `(name/pid on hostname)` |
| 23 | **diff.addition / diff.removal** | 🆕 new | annotate-snippets `addition`/`removal`, cargo `UPDATE_*`, chroma `generic_inserted/deleted` |
| 24 | **Quotation / inline-code highlight inside message** | 🆕 new | rustc `Quotation`, rich `repr.str`/`markdown.code` |
| 25 | **URL / hyperlink** | 🆕 new | rich `repr.url` + `link`, lipgloss `link`, yansi hyperlink, chalk `visible` |
| 26 | **Line-number/gutter slot** (for block-style multi-line output) | 🆕 new | rustc `line_num`/`LineAndColumn`, rich `repr.indent` |
| 27 | **Ellipsis / truncation marker** | 🆕 new | rich `repr.ellipsis`/`live.ellipsis` |
| 28 | **Whole-line level tint** | 🆕 new | tracing `Pretty` (fields take level color), fern `pretty-colored.rs` example |
| 29 | **`reset`/`none` explicit slot** | 🆕 new | structlog `reset`, annotate-snippets `none` |
| 30 | **Per-slot transform/hook** (string→string) | 🆕 new (mechanism) | lipgloss `Transform`, pino `customPrettifiers`, structlog `value_repr` |

## What logsmith's list is missing (flagged)

- **Caller/file:line slot** — present in charm (`Caller`, faint), rich (`log.path`, dim), tracing (dimmed `file:line`), pino (`<caller>`). Highest-value addition.
- **A "muted/secondary" vs "emphasized" axis** — every serious system distinguishes dimmed meta-punctuation (tracing's dimmed `:`/`=`/filename, charm's `Faint` defaults) from bold emphasis (tracing span names, structlog `bright` event, rustc `emphasis`). logsmith's flat list has no secondary-text slot beyond generic "separators".
- **Connector labels** — tracing Pretty's `at`/`in`/`with`/`on` are styled separately (dim+italic); our ` │ ` marker covers the glyph but not any accompanying words.
- **Brackets/wrappers as slots** — `[time]`, `[LEVEL]`, `[logger]`, `{k=v}` braces are independently styled in structlog (prefix/postfix), pino, tracing.
- **Scope/span names & fields** — tracing's whole span-scope concept (bold name, bold braces) has no counterpart; if logsmith ever adds scoped/grouped logging it needs `scope.name`, `scope.brace`, `scope.field` slots.
- **Per-key overrides** — charm's `Keys`/`Values` maps and structlog's per-`Column` formatters let users recolor a specific attribute name; worth a slot-lookup hook rather than a slot.
- **Typed attr values** — rich's repr/json namespace styles values by type; a `value.number/string/bool/null` split would be novel-ish but cheap.
- **Error sub-structure** — rich's `traceback.*` (exc_type, exc_value, offset, error_range, note, border) shows error/stackTrace should be ~5–6 slots, not one.
- **Diff slots** (`addition`/`removal`) — rustc, cargo, and glamour/chroma all carry them; matters if logsmith themes structured `expected`/`actual` or suggestion output.
- **Level glyph/icon + badge background** — only glyph precedent is glamour task ticks and ANSI tricks (reverse for critical, bgRed for fatal); a `level.icon` string + `badge.bg` would round out the badge slot.
- **Thread/isolate, pid, hostname** — modest; tracing and pino both carry them.
- **URL/hyperlink slot** — rich, lipgloss, yansi all support OSC-8 links; useful for clickable file paths / docs links in errors.
- **Truncation/ellipsis** — rich `repr.ellipsis`; cheap slot for overlong attrs.

## Implications for logsmith

- **Adopt the structlog/charm "slots-struct" shape**: a flat `Theme`/`Styles` object with ~15–20 named fields (per-level map + meta fields + overrides maps). charm/log's `Styles` struct is the best single prior art — it even covers `Prefix` and per-key `Keys`/`Values` maps; structlog's `ColumnStyles` confirms the same vocabulary independently in Python.
- **Split "separators/punctuation" into more precise slots**: `attr_separator` (`=`), `pair_separator`, `wrapper`/`bracket` (shared style for `[…]`, `{…}`, `(…)`, `<…>`), `connector` (words like `at`/`in`/`with`), and `gutter`/`indent` for block layout. One "separators" slot is too coarse to port themes onto.
- **Model muted vs emphasized as first-class**: default muted = `dim`/`faint`, emphasized = `bold`; every surveyed system uses this axis for timestamp/caller/punctuation vs span names/event. A single `muted` + `emphasis` pair (in addition to per-slot colors) ports cleanly to base16 (`base03`/`base05`) and Gogh palettes (cf. theme-corpora findings on slot derivation).
- **Add `caller` (file:line) and optional `thread`/`pid` slots now** — cheap, and every comparable logger has them.
- **Explode error/stackTrace into sub-slots**: `error.type`, `error.message`, `stack.frame` (fn name), `stack.location` (file:line), `error.note`, `error.gutter` — following rich's `traceback.*`. Keeps themes expressive for the error path without complicating the happy path.
- **Reserve extension points rather than slots**: per-key override maps (charm), per-slot `Transform`/prettifier hooks (lipgloss/pino), and a `decor`/`glyph` set (annotate-snippets `DecorStyle` unicode|ascii, level icons, continuation glyph) — these three mechanisms absorb most "new slot" requests without schema churn.
- **Level badge needs `text` + `width/pad` + `icon` + `fg` + `bg` + `attrs`** — pino's `bgRed` fatal and rich's `reverse` critical show badges want background/reverse, not just fg; charm's `Width(5)` shows fixed-width level columns are the norm (also `pad_level`/`pad_event_to` in structlog — **column alignment is a cross-cutting formatting option, not a style**).
- **Diff + quotation + url are niche-but-cheap**: include `addition`/`removal`, `quotation`, `url` as optional slots; rustc/rustfmt-adjacent tooling in Dart will want them eventually.
- **Whole-line level tint** (tracing Pretty) is a *mode*, not a slot — keep it out of the slot list; note it as a formatter option.

## Sources

- rich `rich/default_styles.py` (Textualize/rich @ master) — full DEFAULT_STYLES dict
- structlog `src/structlog/dev.py` (hynek/structlog @ main) — `ColumnStyles`, `KeyValueColumnFormatter`, `LogLevelColumnFormatter`, `ConsoleRenderer._configure_columns`
- charmbracelet/log `styles.go` (@ main) — `Styles` struct + `DefaultStyles`
- charmbracelet/lipgloss `set.go` (@ main) — Style property setters
- glamour `styles/dark.json` (@ master) — element keys + chroma token styles
- pino-pretty `index.js`, `lib/colors.js`, `lib/pretty.js`, `lib/utils/prettify-{message,metadata,time,error-log}.js` (@ master)
- tracing-subscriber `src/fmt/format/mod.rs`, `src/fmt/format/pretty.rs` (@ master) — dimmed/bold/italic usage, level color fns
- pretty_env_logger `src/lib.rs` v0.6 (docs.rs source view)
- fern `src/colors.rs` + docs.rs `ColoredLevelConfig`
- termcolor docs.rs `ColorSpec`; owo-colors docs.rs `Style`; yansi docs.rs crate docs
- annotate-snippets `src/renderer/{mod.rs,stylesheet.rs}` (@ master); rustc_errors `src/snippet.rs` `Style` enum (rust 1.78 tag); cargo `crates/cargo-util-terminal/src/style.rs` (@ master)
- chalk `readme.md` (@ main) — modifiers/colors list
