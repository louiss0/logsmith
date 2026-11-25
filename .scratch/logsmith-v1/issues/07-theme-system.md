# Implement Style/Theme/BorderTheme + color policy

Type: task
Status: resolved
Blocked by: 01

Implement spec §6 (`docs/spec-v1.md`):

- `const class Style`: fg/bg colors in 16/256/truecolor, attrs (bold, dim, italic, underline, …), `String apply(String text)` emitting ANSI.
- `const class Theme`: ~20 style slots per spec — level badge (style+label+padding+bg), glyph/icon, timestamp, logger name, message, attr key, attr value, separators, `  │ ` marker, muted, emphasized, connector labels, brackets, caller, line gutter, ellipsis, hyperlink, typed value split (number/string/bool/null/url/duration), per-key overrides, error sub-slots (exc type/message, frame fn/location, note, gutter), `border` style + `BorderTheme`.
- `BorderTheme`: 25 bundled sets porting `example/prototype_border_themes.dart` — 8 glyphs each + heading placement (left/center/right) + weight hint (bold on thin sets, overridable by border style). ASCII `+-|` fallback set.
- Variants: `Theme.pair` declares dark/light sibling; level colors incl. border fg default to the record's level color from the active variant's accent palette; light variants never copy dark accents.
- Color policy: ANSI-stripping wrapper for non-TTY; manual `NO_COLOR`; force-color override; Zone-scoped override for tests; quantization truecolor → 256 → 16.

TDD: ANSI-stripped goldens + style-position assertions; quantization unit tests; NO_COLOR honored.

## Answer

`Style`, `Theme` (~slots incl. error/value sub-slots, `pair`, level-derived border fg), `BorderTheme` 25 sets, color policy (NO_COLOR/force/Zone override/quantization/AnsiSink). Not implemented: OSC-11 probing — `forVariant` accepts detected/manual variant; follow-up noted.

Verification: `dart analyze` clean; 71/71 pass post-merge.
Commit: `2c0b189` + merge `71ba753` into `integration/logsmith-v1`.
