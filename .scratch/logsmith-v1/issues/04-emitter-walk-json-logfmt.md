# Implement Emitter facade skeleton + shared value walk + JSON & logfmt emitters

Type: task
Status: resolved
Blocked by: 01

Implement spec §3.1 (`docs/spec-v1.md`), the foundation other emitters hang off:

- `Emitter` class — one method per format, all tear-off-able as `String Function(Record)`. This ticket delivers the facade skeleton plus `json` and `logfmt`; `text`, `yaml`, `toml`, `mace` land in later tickets (leave clear seams/TODO-free extension points, e.g. per-format encoder classes behind the facade).
- Shared **recursive value-tree walk**: normalizes a Record (level, time, message, name, attrs incl. nested maps, error, stackTrace, caller) into a plain Dart value tree used by all structured formats.
- `json(record, {indent})`: `dart:convert` `JsonEncoder.withIndent`; `indent: null` → compact. Kind-agnostic (always escapes).
- `logfmt(record)`: `k=v`, charm-style quoting (quote when value contains space/`=`/`"`); honors `boxed` kind with the border frame like text — coordinate: border rendering comes with the theme system (ticket 08); until then throw/ fall back cleanly per spec ("formatters declare supported kinds"; boxed support declared by text+logfmt only). Simplest compliant move: logfmt declares singleLine+multiline now, adds boxed in ticket 08's merge.

TDD: golden assertions on emitted strings for both kinds.

## Answer

`Emitter` facade with `json`/`logfmt`; shared `recordToValueTree` walk in `lib/src/value_tree.dart`; logfmt declares singleLine+multiline (boxed deferred to ticket 08 as planned).

Verification: `dart analyze` clean; tests green post-merge.
Commit: `fe85658` (merged into `integration/logsmith-v1`).
