# Decide the two logger kinds: single-line and multiline

Type: grilling
Status: resolved
Blocked by: 04

## Question

The user wants two logger *kinds* chosen at construction, not a formatter mode. Define them: what does the single-line logger do to newlines in messages and attr values (escape as `\n`? truncate?)? What does the multiline logger render (expanded blocks, Charm-style)? Are they two classes, one class with a flag, or two factories? Do both kinds share the same Handler/Formatter pipeline, and can a formatter refuse a kind?

## Answer

Resolved 2026-11-25 via grilling round:

- **API shape**: one `Logger` class, kind chosen via named constructors — `Logger.singleLine(...)` / `Logger.multiline(...)`. One type flows through the whole pipeline.
- **Single-line semantics**: embedded newlines in the message and in string attr values are escaped to the literal `\n`. Every emitted entry is exactly one line — grep-safe, data preserved.
- **Multiline semantics**: Charm-style continuation indent `  │ ` applied to *both* message lines and multiline attr values — fixing charm's raw-newline leak in messages.
- **Amendment 2026-11-25 — third kind `Logger.boxed`**: kinds are now `singleLine | multiline | boxed`. Boxed renders a full border frame around the entry; the top border rule carries a **heading = level badge + logger name + timestamp**. Border glyphs are a theme concern (see ticket 08 amendment). Boxed is honored by **text and logfmt** formatters; structured formats (JSON/YAML/TOML/Mace) treat boxed like multiline (block-scalar kind-awareness — machine output stays frame-free).
- **Pipeline mechanics**: the Record carries a `kind` flag; the record keeps raw data (escaping is presentation, not data — the same record can render differently per handler). `Formatter` declares which kinds it supports (default: all); wiring a kind/formatter mismatch fails fast at construction.
