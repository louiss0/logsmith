# 07: Implement FileLogger text and logfmt formats

**What to build:** FileLogger.text and FileLogger.logfmt write complete plain file output end to end with their resolved layout and newline-mode configuration.

**Blocked by:** 06

**Status:** resolved
**Labels:** ready-for-agent

- [ ] FileLogger.text singleLine escapes embedded newlines and emits one physical line per event.
- [ ] FileLogger.text multiline preserves multiline content using the specified continuation style.
- [ ] FileLogger.logfmt visual mode matches MachineLogger visual continuation behavior by default.
- [ ] Escaped newline mode keeps each logfmt event on one physical line.
- [ ] Raw newline mode emits literal newlines without adding visual markers.
- [ ] Both constructors preserve rotation, lifecycle, metadata, error, and append behavior from the file core.
- [ ] Output contains no logger-added ANSI or OSC sequences.

## Answer

Implemented and merged FileLogger text and logfmt formats for the parallel v2 API. `lib/src/v2/file_text_encoder.dart` now encodes fully plain file text without invoking terminal theme machinery or generating ANSI/OSC sequences: `FileTextLayout.singleLine` escapes embedded newlines into one physical line, while `FileTextLayout.multiline` preserves multiline messages, values, errors, and stack text with `  │ ` visual continuations. `lib/src/v2/logfmt_encoder.dart` now factors the shared v2 machine logfmt representation into an encoder with visual, escaped, and raw newline modes; the visual default preserves MachineLogger continuation behavior, escaped mode keeps each event on one physical line, and raw mode emits literal newlines without visual markers. `lib/src/v2/machine_schema.dart` holds the unchanged shared logical machine schema, and `MachineLogger.logfmt` uses the same encoder default, preserving machine logfmt behavior. `FileLogger.text` and `FileLogger.logfmt` write complete event frames through the existing file-core resource, preserving eager open, accepted-order writes, strict size rotation, append/truncate behavior, shared-resource lifecycle and derivation, metadata capture, durability-oriented flushing, and contained serialization/output error reporting. `lib/v2.dart` exports `FileTextLayout` and `LogfmtNewlineMode`; `test/v2_file_logger_test.dart` covers layout/newline modes, schema and metadata behavior, rotation composition, append/truncate behavior, derivation and shared close semantics, plain output, and error containment.

Merge review found the branch scoped to the ticket claim, the v2 text/logfmt encoder and constructor implementation, shared machine-schema/logfmt factoring, additive v2 exports, and focused tests. No v1 pipeline files were modified. The integration branch already contained tickets 08 and 09; because the implementation branch had merged integration before reporting, the merge was conflict-free and preserved the complete-frame YAML/TOML/Mace constructors and strict whole-event size-rotation behavior alongside the new text/logfmt formats.

Verification evidence on the merged `integration/use-case-loggers-v2` branch:

- `dart analyze` — no issues found.
- `dart test --timeout 2x` — 330 tests passed, all tests passed. The extended timeout accommodates known Windows concurrent-load 30 second default timeouts in pre-existing v1 showcase generator tests; no timeout or failure occurred in this run.

- Implementation commit: `76f195823b15b97b9a45fe36aac8a08eee071817` (`Implement v2 FileLogger text and logfmt formats`).
- Implementation branch tip merged: `d5f0c08816da575a9c8afcbeb228bffc21387842` (`Merge branch 'integration/use-case-loggers-v2' into ticket/07-file-text-logfmt`).
- Merge commit: `101123420faff7e67509564546630ec995d7663f` (`Merge v2 file text and logfmt formats`).
- No integration fix commit was needed.
