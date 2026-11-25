# Decide the Theme system architecture

Type: grilling
Status: resolved
Blocked by: 07, 03, 13

## Question

Define the typed `Theme`: the fixed slot list (level badge per level, timestamp, key, value, message, brace/punctuation?), the `Style` primitive (color space: 16/256/truecolor; attrs: bold/italic/dim/underline), light/dark variants, and terminal capability detection (NO_COLOR, TERM=dumb, `stdout.supportsAnsiEscapes`, forced-color flags, background detection). Decide where themes apply — text formatter only — and whether themes are const data or code.

## Answer

Resolved 2026-11-25 (slot list finalized after ticket 13's cross-ecosystem survey):

- **Style primitive**: immutable const-constructible `Style` class — fg/bg colors across 16/256/truecolor + attributes (bold, dim, italic, underline…), `.apply(text)` wraps text in codes.
- **Light/dark**: themes ship as **paired dark/light variants**; logsmith probes terminal background (OSC 11 query) and auto-switches, with the variant tag as metadata and manual override as fallback for bad probes.
- **Color policy**: auto-strip sink wrapper — ANSI removed when the sink isn't a TTY (charm colorprofile approach); `NO_COLOR` honored manually; force-color override; Zone-scoped override for tests (`package:io` precedent).
- **Theme representation**: const data — `Theme` is a const-constructible class of `Style` slots; the ~50 bundled themes are const objects.
- **Final slot list**:
  - Core: per-level badge (style + label text + padding + bg/border), level glyph/icon, timestamp, logger name, message, attr key, attr value, separators/punctuation, `  │ ` continuation marker
  - The axis: `muted` (dim meta) + `emphasized` (bold accent) — inspired by tracing/charm Faint/rich
  - Structure: connector labels (`at`/`in`/`with`), brackets/wrappers, caller location, isolate name/id, line-number gutter, ellipsis marker, URL/hyperlink
  - Values: typed split `value.number/string/bool/null/url/duration` + per-key style overrides map
  - Errors: exc type, exc message, frame function, frame location, note, gutter/border (rich `traceback.*` precedent)
  - **Amendment 2026-11-25 — border frame**: a `border` style slot + a per-theme **glyph set** (rounded `╭╮╰╯`, square `┌┐└┘`, heavy `┏┓┗┛`); ASCII `+-|` auto-fallback on limited terminals. Serves the `boxed` logger kind (ticket 05): frame + top-rule heading (level badge + name + timestamp).
  - **Amendment 2026-11-25 — level-adaptive color**: the border's fg **defaults to the record's level color** (error frame red, success light green), overridable via the border slot. Level colors come from the **active variant's accent palette** — light variants don't copy dark-variant level colors (yellow-on-white is invisible); pairing a dark/light sibling supplies the light-safe accents. **Adaptive = variant pairing + color-depth quantization**: emitted colors quantize down to the terminal's profile (truecolor → 256 → 16) so no theme emits codes the terminal can't render.
- **Deferred slots**: scope/span (no counterpart in our model), diff add/remove, per-slot transform hooks, whole-line tint, hostname/pid.
- **Note**: caller slot requires caller capture — ticket 04 amended: capture is opt-in (lazy frame walk, off by default).
