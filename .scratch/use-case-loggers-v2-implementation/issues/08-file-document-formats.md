# 08: Implement FileLogger YAML, TOML, and Mace formats

**What to build:** FileLogger.yaml, FileLogger.toml, and FileLogger.mace write valid format-aware file artifacts end to end using the shared logical event schema and format-native data representation.

**Blocked by:** 06

**Status:** resolved
**Labels:** ready-for-agent

- [ ] YAML output begins every event with a document marker and forms a valid multi-document stream.
- [ ] TOML output appends array-of-tables event entries and remains one valid TOML document.
- [ ] Mace output writes canonical multiline balanced documents with specified event-boundary semantics.
- [ ] Structured multiline strings use format-native faithful representations.
- [ ] JSON and YAML preserve explicit null attrs; TOML and Mace omit null attrs as specified.
- [ ] Optional metadata and structured normalization match the shared logical schema.
- [ ] All three constructors preserve rotation, lifecycle, metadata, error, and append behavior.

## Answer

Implemented and merged FileLogger document formats for the parallel v2 API. `lib/src/v2/document_encoders.dart` now encodes YAML events as `---`-prefixed documents in a valid multi-document stream and TOML events as `[[event]]` array-of-tables entries that keep the artifact one valid TOML document; both use the shared machine logical schema and format-native faithful multiline strings. YAML preserves explicit null attrs, while TOML recursively omits nulls because TOML has no null literal. `lib/src/v2/mace_file_encoder.dart` now emits canonical multiline balanced Mace documents with sorted fields, sanitized collision-safe keys, format-native multiline strings, and null/recursively empty nested records omitted because they are not valid Mace data output. `lib/src/v2/file_logger.dart` now routes JSON, YAML, TOML, and Mace through complete-event encoder frames while preserving eager open, append/truncate, shared-resource lifecycle, accepted-order writes, flush/close behavior, metadata capture, derivation, and contained error reporting. `test/v2_file_document_formats_test.dart` verifies schema normalization, optional metadata, null and multiline representation, stream/document validity, append behavior, shared lifecycle, and output-failure containment.

Merge review found the implementation branch scoped to the ticket claim, the v2 file-format implementation, and focused tests; it did not alter v1 pipeline behavior. The only merge conflict was `lib/src/v2/file_logger.dart` because ticket 09 had independently added strict size rotation. Conflict resolution preserved the existing `_FileResource` rotation state machine unchanged, kept JSON event framing on the new encoder seam, added `rotation` to the YAML/TOML/Mace constructors, and passed every constructor's policy into the shared strict-rotation resource. Existing numbered-backup, strict whole-event UTF-8 byte-cap, oversized-event reporting, and append-false behavior were therefore preserved while adding document formats.

Verification evidence on the merged `integration/use-case-loggers-v2` branch:

- `dart test test/v2_file_document_formats_test.dart --timeout 2x` — 6 tests passed.
- `dart test test/v2_file_rotation_test.dart --timeout 2x` — 7 tests passed.
- `dart analyze` — no issues found.
- `dart test --timeout 2x` — 319 tests passed, all tests passed. The extended timeout accommodates known Windows concurrent-load 30 second default timeouts in pre-existing v1 showcase generator tests; no timeout or failure occurred in this run.

- Implementation commit: `a61466b47f394806ff8fdc468f9c714d58916a91` (`Implement v2 file document formats`).
- Implementation branch tip merged: `37b3c185082e0c3a3a6949f7ed7f57f4ee50b492`.
- Merge commit: `e53155cfa15702e7779f83e67117bfb6ae08df3f` (`Merge v2 file document formats`).
- No separate integration fix commit was needed; rotation integration was resolved within the merge commit.
