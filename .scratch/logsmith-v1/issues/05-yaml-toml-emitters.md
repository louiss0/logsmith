# Implement YAML + TOML emitters

Type: task
Status: claimed
Blocked by: 04

Implement spec §3.1 (`docs/spec-v1.md`):

- `emitter.yaml(record)` via `package:yaml_writer` (^2.1) — kind-aware: multiline/boxed → `|` block scalars, single-line → escaped strings.
- `emitter.toml(record)` via `package:toml` (^0.18, `TomlDocument.fromMap`) — kind-aware: multiline/boxed → `"""` multiline strings vs escaped.
- Both consume the shared value-tree walk from ticket 04; hang off the `Emitter` facade as methods.

TDD: golden strings per kind + parse-back tests (re-parse emitted output with real parsers and compare values).
