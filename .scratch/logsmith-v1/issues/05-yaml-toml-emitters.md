# Implement YAML + TOML emitters

Type: task
Status: resolved
Blocked by: 04

Implement spec §3.1 (`docs/spec-v1.md`):

- `emitter.yaml(record)` via `package:yaml_writer` (^2.1) — kind-aware: multiline/boxed → `|` block scalars, single-line → escaped strings.
- `emitter.toml(record)` via `package:toml` (^0.18, `TomlDocument.fromMap`) — kind-aware: multiline/boxed → `"""` multiline strings vs escaped.
- Both consume the shared value-tree walk from ticket 04; hang off the `Emitter` facade as methods.

TDD: golden strings per kind + parse-back tests (re-parse emitted output with real parsers and compare values).

## Answer

`Emitter.yaml`/`Emitter.toml` via `yaml_writer`/`toml`, kind-aware via tree transforms (single-line escapes `\n`; multiline/boxed → block/`'''` scalars); parse-back tests with real parsers. Null attrs omitted in TOML (no null literal). Dev-dep `yaml` added for parse-back.

Verification: `dart analyze` clean; 85/85 pass post-merge.
Commit: `979fdc5` (merged into `integration/logsmith-v1`).
