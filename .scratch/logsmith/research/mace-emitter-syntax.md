# Research: Mace emitter syntax for `MaceFormatter`

**Ticket**: `issues/02-research-mace-emitter-syntax.md`
**Question**: What exactly must a `MaceFormatter` emit to produce valid Mace?
**Date**: 2026-11-25

## Sources

Primary sources only:

- Mace 1.0 spec (normative; embeds `mace.ebnf` verbatim): http://mace-docs.onrender.com/reference/spec/
- Reference pages: /reference/string/, /reference/number/, /reference/records/, /reference/arrays/, /reference/interoperability/
- How-to: /how-to/print-canonical-mace-output/
- Go codec + processor source, `github.com/louiss0/mace` @ main (cloned 2026-11-25):
  - `codec/pkg.go` — `Marshal`, `MarshalOutput`, `importDocument`, `marshaller` (the canonical value→Mace emitter, lines 118–134, 270–295, 624–852)
  - `internal/processor/pkg.go` — `stringifyValue` / `formatHexInt` / `formatHexFloat` (lines 3595–3662)
  - `internal/processor/scalar_values.go` — `decimalFloatLiteral` (lines 52–58)
  - `internal/processor/processor_output_data_test.go` — conformance expectations for `null` and empty records (lines 365–384)

---

## Findings

### 1. A Mace file is one output record — not a stream

From the canonical grammar (spec §2):

```ebnf
mace_file      = ws0 , [ script_block , ws0 ] , output_block , ws0 ;
output_block   = [ output_directive_list , ws0 ] ,
                 "{" , ws0 , [ output_field_list ] , ws0 , "}" ;
data_output_field =
    identifier , [ "?" ] , ws0 , ":" , ws0 , ( expression | null_literal ) ,
      [ ws0 , inline_description ]
  | identifier , [ ws0 , inline_description ] ;              (* shorthand *)
```

Normative semantics (spec §1): a processor "MUST emit exactly one fully validated record or schema result, or an error. It MUST NOT emit partial output. Output roots MUST be records."

Consequences for emission shape:

- A **bare `{ ... }` record literal is a complete, valid Mace file** — with no directives, output mode defaults to `data` (spec §6).
- A **full canonical document** is `[output = 'data']\n{ ... }` — this is what `mace output` prints and what the codec's `importDocument` prepends (`codec/pkg.go:286`: `return "[output = 'data']\n" + output, nil`).
- **There is no multi-record/stream framing in Mace.** Two `{...}` blocks concatenated is a syntax error. The only stream precedent is the YAML importer, which folds a multi-document stream into ONE record with synthetic `document_1`, `document_2`, ... fields (interop page, YAML section). So a log stream of one record per entry is an *application-level* framing (each entry = one complete Mace document, e.g. one compact record per line), not a Mace-defined construct. Alternative: wrap entries as `{ entries: [ {..}, {..} ] }` — conformant but not incrementally writable.
- `[output = 'data']` is only needed if the emitter also wants a script block (variables/schemas) or other directives; a plain record needs no directive.

### 2. Record literal and field syntax

```ebnf
record_literal = "{" , ws0 , [ record_field , { "," , record_field } , [ "," ] ] , "}" ;
record_field   = identifier , ws0 , ":" , ws0 , expression , [ inline_description ]
               | identifier , [ inline_description ] ;       (* shorthand *)
```

- Fields are `name: value`, comma-separated, optional trailing comma allowed.
- Shorthand `{ name }` = `{ name: name }` — resolves a *variable*, not a literal value. An emitter of literal values must always write the `name: value` form.
- Whitespace is free-form (`ws0` includes spaces, tabs, newlines, `//` and `/* */` comments).
- Canonical layout (Go codec `formatRecord`, `codec/pkg.go:774–790`, and `mace output` examples): 2-space indent per depth, one field per line, `name: value`, commas between fields, **no trailing comma on the last field**, empty record prints as `{}`. Map keys are **sorted alphabetically** (`slices.Sort`, `codec/pkg.go:690`); struct fields keep declaration order.
- Duplicate field names are errors; identifier equality is on NFC-normalized spelling (spec §3.1).

### 3. Key (identifier) rules

```ebnf
identifier = unicode_letter , { identifier_part } ,
             { "-" , identifier_part , { identifier_part } } ;
identifier_part = unicode_letter | unicode_digit | unicode_mark | "_" ;
```

- Must **start with a Unicode letter** — not a digit, not `_` (leading `_foo` is invalid; hyphens are allowed only *between* segments: `foo-1`, `naïve-value` valid).
- **Globally reserved words cannot be field names** (spec §3.1): `from`, `import`, `bind`, `alias`, `schema`, `gen_doc`, `schema_doc`, `array`, `record`, `fusion`, `variant`, `choice`, `match`, `string`, `int`, `float`, `hex_int`, `hex_float`, `boolean`, `true`, `false`, `null`. A log key like `record` or `schema` is a syntax error and must be renamed by the formatter.
- Contextual keywords (`output`, `data`, `description`, `summary`, `fields`, `parse`, `parse_file`, `schema_file`) MAY be field names where unambiguous — spec's positive example: `{ matcher: 1, output: 2, }`.
- The Go codec's JSON importer uses a stricter ASCII normalization (`^[A-Za-z_][A-Za-z0-9_]*$` after whitespace→`_`, `codec/pkg.go:32,592–606`) and rejects on collision — a reasonable sanitization model, though note it permits leading `_` which the grammar itself forbids.

### 4. Strings

Three literal forms: `'single'` (no interpolation, single line), `"double"` (interpolates `$(...)`, single line), `"""block"""` (interpolates, multiline). Escape set is identical in all forms:

```
\\  \'  \"  \n  \r  \t  \uXXXX  \UXXXXXXXX
```

- No `\x`, `\0`, `\b`, `\f`, `\v`, `\a` escapes exist. Other control characters must go through `\uXXXX`.
- Single/double strings cannot contain a raw line terminator — newlines MUST be emitted as `\n` (or use `"""` block form).
- **`$(` hazard**: inside `"..."` and `"""..."""`, the two characters `$(` start interpolation and there is NO escape for a literal `$`. The canonical emission fix is to break the token: emit `$` as `\u0024` whenever it is followed by `(` (`"cost: \u0024(x)"` lexes as literal text). A `$(` left intact will either parse-error or silently interpolate.
- **Safest emission form is `'...'` single-quoted**: no interpolation possible; only `'`, `\`, and control chars need escaping. The canonical printer/codec uses `"..."` (`strconv.Quote`, `codec/pkg.go:638`) — see caveat below.
- Unicode may be emitted raw (source is UTF-8); `\u` escapes must encode a scalar value — surrogates `U+D800–U+DFFF` and values > `U+10FFFF` are errors.

**Go-codec caveat for a Dart port**: `strconv.Quote` can emit `\xNN` for control bytes (e.g. `\v` → `\x0b`), which is not valid Mace, and it does not neutralize `$(`. Port the *shape* (double-quoted, sorted keys, 2-space indent), not `strconv.Quote` verbatim. Escape table for Dart: `\\`, `\"` (or `\'` if single-quoted), `\n`, `\r`, `\t`, everything else control/non-printable via `\uXXXX`/`\UXXXXXXXX`, plus `\u0024` before `(` if using double quotes.

### 5. Numbers

```ebnf
int_literal        = digit , { digit } ;
float_literal      = digit , { digit } , "." , digit , { digit } ;
hex_int_literal    = ( "0x" | "0X" ) , hex_digit , { hex_digit } ;
hex_float_literal  = ( "0x" | "0X" ) , hex_digit , { hex_digit } ,
                     "." , hex_digit , { hex_digit } ;
```

- **No sign in the literal** — `-7` is unary minus applied to `7`; emit it as the two tokens `-` + digits (valid in an expression position).
- **No exponent notation anywhere** — no `1e3`, no `0x1p4`. Decimal floats are always `digits.digits`; hex floats are fixed-point too.
- Canonical float output (spec §3.2/§9): "the shortest fixed-point decimal representation that round-trips to the same binary64 value." Go codec: `strconv.FormatFloat(v, 'f', -1, 64)`; processor interpolation: same via `stringifyValue` (`internal/processor/pkg.go:3605`).
- **Whole-valued floats must keep a fractional part** or they re-parse as `int`: the processor's display helper appends `.0` when the formatted float lacks `.`/`e` (`scalar_values.go:52–58`). The codec marshaller (`'f', -1`) does *not* do this — `Marshal(1.0)` yields `1`, a type-losing quirk a Dart port should fix (emit `1.0`).
- `int`/`hex_int` are signed 64-bit. Dart `int` is fine; `BigInt` or unsigned values ≥ 2^63 cannot be represented — decide a policy (error, stringify, or clamp — Go codec silently wraps `uint64` to `int64`, `codec/pkg.go:646–647`).
- **NaN and infinities cannot be written** (spec §9); non-finite values are an evaluation error, and `stringifyValue` refuses them (`"cannot format non-finite float"`, `internal/processor/pkg.go:3602–3603`). The codec's `Marshal` does not guard this — `FormatFloat(NaN,'f',-1,64)` produces `NaN`, unparseable. Precedent for a fallback: the YAML importer converts `.nan`/`.inf`/`-.inf` to the *strings* `"NaN"`, `"Infinity"`, `"-Infinity"`.
- Canonical hex: `0x` + uppercase digits; negative as `-0x...`; `hex_float` uppercase, exact binary64 fixed-point expansion, `.0` retained (`formatHexInt`/`formatHexFloat`, `internal/processor/pkg.go:3620–3662`).
- Booleans: `true` / `false` only.

### 6. Absence — what `null` means for a log field

`null` is **not a value** (spec §6): "It is legal only as the direct value of a data-output field... The field expression is not evaluated and no null value is created. The field is omitted before final output-schema validation."

- `{ obsolete: null }` at the output-block top level = "pretend this field was never written." It is the *parser-facing* way to delete a field a template/schema would otherwise produce.
- Illegal everywhere else: nested (`{ nested: { value: null } }`), in arrays (`[null]`), in conditionals, in `??`, in comparisons, in interpolation — all errors (`null is only allowed in output`; verified in `processor_output_data_test.go:367–369`).
- **Implication: a Mace log record cannot contain a null value at all.** Absence is expressed by *not emitting the key*. Dart-side, a `null` attr should be dropped entirely (the codec does exactly this: Go `nil` → `omittedValue` → key skipped, `codec/pkg.go:495–504,562–565`; `Marshal` outright rejects nil with "marshal mace: nil is not supported", `codec/pkg.go:626,631`). Emitting `foo: null` at top level is legal but semantically identical to omitting `foo` — simpler to omit.
- The same omission semantics apply to optional fields: `?` on an output field marks optionality *for importers*, never a runtime nullable.

### 7. Empty-record and other emission gotchas

- **Nested empty record `{}` in data output is an error** — "an empty record in data output needs an output schema or other expected record shape" (spec §4); conformance-tested: `{ nested: {} }` fails with "requires an output schema" (`processor_output_data_test.go:380–384`). Yet the Go marshaller happily emits `{}` for an empty map. A Dart port emitting `{ ctx: {} }` produces Mace that fails validation unless the document also selects an output schema. Options: drop empty-map attrs, emit `[output='data', schema = X]`/`schema_file`, or accept the limitation.
- An **empty root record** in data output likewise needs schema context; the codec's `importDocument` refuses to emit one at all (`codec/pkg.go:280–282`). Not an issue for real log records, which always carry level/message/timestamp.
- `??` is for resolving *possible absence* (optional access), never `null` — irrelevant to a literal emitter, but explains why no "nullable" syntax exists downstream either.

### 8. Framing a log stream — conformant or not?

- A single `{ ... }` (optionally prefixed `[output = 'data']`) per entry **is** a conformant Mace document. Since whitespace is free-form, each entry can be emitted compact on one line: `{ level: "info", msg: "...", ... }` — an "NDMace" line-delimited stream where **each line is a complete valid Mace file** is the natural framing, analogous to NDJSON. It is conformant per-entry; the *stream as a whole* simply isn't a Mace concept, so no spec framing is required.
- Pretty multi-line records per entry also work, but then a reader needs record-boundary detection (matching `}`), so single-line emission is the pragmatic choice for a logging library — aligns nicely with logsmith's single-line logger kind.
- Do **not** concatenate pretty documents without a delimiter, and there is no spec-supported document separator (`---` is not Mace).

---

## Grammar-level emission summary (what a Dart emitter needs)

```
document      := [ "[output = 'data']\n" ] record            // directive optional
record        := "{" [ field { "," field } [","] ] "}"        // canonical: \n + 2-space indents,
                 //   "name: value" lines, no trailing comma, "{}" when empty
field         := identifier ":" value
identifier    := Unicode letter, then letters/digits/marks/"_",
                 with "-"-joined segments; not a reserved word; NFC
value         := string | number | boolean | array | record   // NO null, NO identifiers
string        := "'" {char | escape} "'"                       // safest
               | '"' {char | escape} '"'                       // canonical; escape "$( as \u0024(
escape        := \\ \' \" \n \r \t \uXXXX \UXXXXXXXX           // no \x, \0, \b...
int           := ["-"] digit+                                  // unary minus, not part of literal
float         := ["-"] digit+ "." digit+                       // shortest round-trip; always keep ".N"
hex_int       := ["-"] "0x" hex+                               // canonical uppercase
hex_float     := ["-"] "0x" hex+ "." hex+                      // fixed-point, exact binary64
boolean       := "true" | "false"
array         := "[" [ value {"," value} [","] ] "]"           // "[]" ok (defaults array<string>)
absence       := omit the key entirely   // "name: null" only legal at top-level
                                          // output fields and only means "omit"
```

## Example: a log record as Mace

Compact (recommended per-entry framing — one complete Mace document per line):

```mace
{ ts: "2026-11-25T14:03:11.482Z", level: "warn", msg: "retrying upstream", attempt: 3, backoff_ms: 250.0, err: { kind: "io", detail: "connection reset" }, tags: ["http", "upstream"] }
```

Canonical multi-line document form (what `mace output` / the Go codec would produce):

```mace
[output = 'data']
{
  attempt: 3,
  backoff_ms: 250.0,
  err: {
    detail: "connection reset",
    kind: "io"
  },
  level: "warn",
  msg: "retrying upstream",
  tags: ["http", "upstream"],
  ts: "2026-11-25T14:03:11.482Z"
}
```

(Sorted keys and no trailing comma mirror the codec's `formatRecord` + `slices.Sort`.)

## Implications for logsmith

1. **Framing**: Mace is one-record-per-file by spec; there is no stream syntax. Emit **one complete `{...}` document per log entry** (compact single line = "Mace-lines" framing, a logsmith convention) or pretty-print per entry. An alternative conformant envelope — `{ entries: [...] }` — can't be written incrementally, so per-entry documents are the right call. This should be stated in the v1 spec as an application-level framing decision.
2. **No nulls, ever.** Absent attrs must be *omitted*, not nulled. If logsmith wants to mark "key present but empty", that's unrepresentable — document it (or use `""`/sentinel). Top-level `foo: null` is legal-but-pointless; never emit it.
3. **Key sanitization is required.** Attr keys like `user.id`, `match`, `schema`, `_private`, `1st` are not valid Mace identifiers (hyphens *are* legal mid-name, e.g. `http-status`). Adopt the codec's model: normalize (whitespace/`.`→`_` or split into nested records — `{ http: { status: 200 } }` is arguably *better* Mace), reject/rename reserved words and leading non-letters, detect collisions after normalization + NFC.
4. **`$(` escaping bug-class.** If emitting `"..."`, a literal `$(` must be escaped as `\u0024(`; `'...'` quoting avoids the whole problem but still can't hold raw newlines. Canonical output uses `"..."`, so recommend `"` + a proper Mace-specific escaper (NOT a port of `strconv.Quote`, which emits invalid `\xNN` and leaves `$(` live).
5. **Floats**: always include a fractional part (`250.0`, not `250`); shortest round-trip fixed-point; **policy needed for non-finite doubles** (reject vs. `"NaN"`/`"Infinity"` strings per the YAML-importer precedent).
6. **Empty maps/groups**: `{ ctx: {} }` is invalid Mace in data mode without a schema — drop empty-group attrs or attach `[output='data', schema = ...]`/`schema_file`.
7. **Integers**: int64 only — `BigInt`/unsigned overflow needs a policy (the Go codec silently truncates uint64; don't copy that).
8. **Optional schema support**: a `MaceFormatter` could optionally emit `[output='data', schema_file='logsmith.mace']` referencing a shipped log-entry schema — this is the spec-sanctioned way to make optional fields and empty records meaningful, and enables `mace`-side validation of emitted lines.
9. Nice extras if wanted later: `/#` inline descriptions can annotate fields (no `,` `;` `}` or newline in the text); the `description` directive can carry a stream title.

## Correction (2026-11-25)

The docs' bindings page listed only Node/Python/Go, but an official Dart binding exists: `mace_dart` 2.0.0 on pub.dev — FFI bindings to the Mace processor shared library (`github.com/louiss0/mace-bindings`). It is **evaluation-only** (`json(path)`, `transform(source)` → Dart values; the 2.0 CLI-backed `import*` converters were removed) — no Dart→Mace encoder — so it does not replace this emitter design, but it serves as a dev-test conformance oracle: emitted records can be validated by evaluating them with `transform()`. Caveats: requires a staged native library in `bin/<target>/`; platforms are darwin-amd64/arm64, windows-amd64, linux-amd64/arm64-glibc (no musl, no windows-arm64); `dart compile exe` unsupported; remote imports are unsandboxed. Keep it a dev-dependency.

## Open questions

- Whether a bare per-entry `{...}` stream should also work when piped to `mace` tooling — each line is a valid file but the stream as a whole isn't; if we want `mace`-processable output we'd need the `entries: [...]` envelope written at stream close, or per-line processing (`xargs`-style).
- Reserved-key policy for common log names (`error` is fine — not reserved; `record`, `schema`, `match` are not).
