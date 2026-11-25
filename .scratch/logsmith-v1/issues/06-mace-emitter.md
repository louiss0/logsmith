# Implement the Mace emitter

Type: task
Status: claimed
Blocked by: 04

Implement spec §3.2 (`docs/spec-v1.md`). Full emission grammar, key-sanitization algorithm and worked examples: `.scratch/logsmith/research/mace-emitter-syntax.md`.

- `emitter.mace(record)`: one Mace-syntax output record per entry — bare `{ key: value }` literal; canonical print: sorted keys, 2-space indents, double-quoted strings, no trailing comma.
- Absence = omit key; `null` never nested.
- Keys: letter-led NFC identifiers — sanitize attr keys at emit time.
- Escape `$(` inside double-quoted strings as `$(` → `\u0024(` hazard mitigation per research note.
- Non-finite numbers → documented fallback representation.
- Document the application-level "Mace-lines" framing (one record per entry).
- Kind-aware like yaml/toml (multiline/boxed → block-style where the grammar allows).
- Consumes the shared value walk from ticket 04; `Emitter` facade method.

Conformance oracle `mace_dart` is blocked upstream (see pubspec comment) — TDD with golden strings + hand-checked parse-back fixtures instead; note the gap in the ticket Answer.
