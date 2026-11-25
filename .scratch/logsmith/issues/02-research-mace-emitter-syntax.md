# Research Mace output-record syntax for a Dart emitter

Type: research
Status: resolved
Blocked by: none

## Question

What exactly must a `MaceFormatter` emit to produce valid Mace? From the spec at http://mace-docs.onrender.com (reference: records, strings, numbers, booleans, arrays, schemas, spec): pin down record literal syntax, key rules, string escaping, number/hex literal forms, how absence is expressed (`null` is only an output-field omission marker — what does that mean for a log field?), and whether a stream of one record per entry is conformant or needs framing. Check the Mace spec/how-to pages and the Go codec's encoder for a canonical emission shape a Dart port could follow.

## Answer

**Correction (2026-11-25)**: an official Dart binding exists — `mace_dart` 2.0.0 on pub.dev (FFI to the Mace processor library). It is evaluation-only (no encoder), so the own-emitter conclusion stands; it becomes the dev-test conformance oracle. See the correction note in `research/mace-emitter-syntax.md`.

A `MaceFormatter` emits each entry as a record literal `{ key: value, ... }` — a bare record is already a complete conformant Mace data document (optionally prefixed with the canonical `[output = 'data']` line); the canonical shape per the Go codec is sorted keys, 2-space indents, double-quoted strings, no trailing comma. `null` is never a value — it only marks a top-level output field for omission, so absent log attrs must simply not be emitted, and keys must be sanitized to Mace identifiers (letter-led, reserved words like `schema`/`record`/`match` forbidden). Mace is strictly one-record-per-file with no stream framing, so a one-record-per-entry stream is conformant per entry only as an application-level convention (e.g. one compact document per line); awkward edges include the `$(` interpolation hazard in `"` strings, non-finite floats being unwritable, and nested `{}` requiring an output schema. Full grammar, Go-codec emission shape, and examples: `research/mace-emitter-syntax.md`.
