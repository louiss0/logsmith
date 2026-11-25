# Implement the themed text emitter (all three kinds)

Type: task
Status: resolved
Blocked by: 04, 07

Implement spec §3.1 `text` row (`docs/spec-v1.md`):

- `emitter.text(record, {theme: Themes.catppuccinMocha})` — own renderer consuming the shared value walk + Theme slots from ticket 07.
- singleLine: escapes embedded `\n` in message/values to literal `\n`.
- multiline: `  │ ` continuation indent on message AND value lines.
- boxed: full border frame; top rule carries heading (level badge + logger name + timestamp) placed per `BorderTheme`; border fg defaults to the record's level color.
- Error rendering via error sub-slots (exc type/message, frames, note).
- Caller slot populated when `record.caller` non-null.
- Wire `boxed` support into `logfmt` now that border rendering exists (ticket 04 left the seam).

TDD: ANSI-stripped goldens per kind + style-position assertions on a small test theme.

## Answer

`Emitter.text` + `TextRecordEncoder`: all three kinds, themed slots, `  │ ` continuations, boxed frame w/ heading + level-colored border, error/caller slots; boxed wired into logfmt; `defaultLogger` uses real emitter. Note: frame width counts runes (CJK/emoji may misalign).

Verification: `dart analyze` clean; tests green post-merge.
Commit: `6de2569` (merged into `integration/logsmith-v1`).
