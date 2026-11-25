# logsmith

A Dart structured-logging library inspired by Go's `log/slog` and `charmbracelet/log`. Terminal-first; produces single-line or multiline output in multiple typed formats.

## Language

**Record**:
A single log event: level, message, timestamp, and a set of typed attributes. Created by a logger, consumed by handlers.

**Attr**:
A typed key-value pair attached to a Record.
_Avoid_: field, tag, property

**Logger**:
The call-site object that creates Records. Comes in two kinds chosen at construction: single-line and multiline.

**Single-line logger**:
A logger kind whose Records always render on exactly one line; embedded newlines are escaped.

**Multiline logger**:
A logger kind whose Records render as expanded blocks, preserving newlines in messages and values via `  │ ` continuation indent.

**Boxed logger**:
A logger kind whose Records render inside a full border frame; the top rule carries a heading (level badge + logger name + timestamp). Honored by the text and logfmt formatters; structured formats treat it like multiline.

**Handler**:
The pluggable pipeline stage that formats a Record and routes it to a stream. The seam for all output behaviour.

**Formatter**:
The component inside a Handler that serializes a Record to bytes in a specific format (text, JSON, TOML, YAML, Mace). A typed class with typed options.

**StreamPolicy**:
The rule that decides whether a Record goes to stdout or stderr. Defaults to level-based routing (warning+ → stderr) with configurable threshold and overrides.

**Theme**:
A typed bundle of ANSI styles over fixed slots (level badge, timestamp, key, value, message), applied by the text formatter.
_Avoid_: color scheme, palette

**MaceFormatter**:
A formatter that emits each Record as a Mace-syntax output record. Emits syntax only — no `mace` binary involvement.
