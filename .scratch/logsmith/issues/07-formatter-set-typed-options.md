# Decide the v1 formatter set and their typed options

Type: grilling
Status: resolved
Blocked by: 04, 01, 02

## Question

Which formatters ship in v1 — themed text, plain text, JSON (compact + pretty), TOML, YAML, Mace, logfmt? For each, define the typed options object (indent, key ordering, time format, level rendering, emitter choices) and the shared Formatter interface. Decide how TOML/YAML emission works dependency-wise (own emitters vs `package:yaml`-style deps — note YAML/TOML are superset-adjacent; emitter deps may be heavy). Resolve how formatters interact with the two logger kinds.

## Answer

Resolved 2026-11-25 via grilling round:

- **v1 set**: Themed `TextFormatter` (Theme + level badges + `  │ ` blocks; unthemed text = a no-style theme), `JsonFormatter`, `YamlFormatter`, `TomlFormatter`, `MaceFormatter`, and `LogfmtFormatter`.
- **Options model — amended same session**: consolidated facade instead of per-format classes. One `Emitter` class with a method per format — `json(Record, {int? indent, ...})`, `yaml(...)`, `toml(...)`, `mace(...)`, `logfmt(...)`, `text(...)` — options passed as method params and forwarded to an underlying per-format encoder class (the "systems"; the recursive value-tree walk is shared across formats). The Formatter seam = the function abstraction `String Function(Record)`: `emitter.json` tears off directly (optional params subtype fine), and a closure binds options — `Handler(format: (r) => emitter.json(r, indent: 4), kinds: {...})`. Supported-kinds declaration lives on the Handler wiring.
- **Dependencies**: emit via packages — `toml` 0.18 (`TomlDocument.fromMap`) and `yaml_writer` 2.1 (BSD-3); `dart:convert` for JSON; own emitters for Mace and logfmt. Swappable later behind the Formatter API.
- **Kind interaction**: structured formatters are **kind-aware** where the format gives a choice — multiline kind renders YAML `|` block scalars / TOML `"""` multiline strings / Mace multiline strings; single-line kind forces escaped strings. JSON has no such choice (escapes always) — effectively kind-agnostic.
