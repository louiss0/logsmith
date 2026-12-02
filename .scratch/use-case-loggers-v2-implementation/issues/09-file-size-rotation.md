# 09: Implement strict size-based file rotation

**What to build:** FileRotation.size enforces strict whole-event UTF-8 byte caps end to end, rotating numbered backups, retaining bounded history, and reporting impossible oversized events without corrupting files.

**Blocked by:** 06

**Status:** resolved
**Labels:** ready-for-agent

- [ ] maxBytes and maxFiles validate as positive values.
- [ ] Rotation occurs before a write that would exceed the strict UTF-8 byte cap.
- [ ] Events are never split or byte-truncated across files.
- [ ] An event too large for an empty file is dropped and reported through onError.
- [ ] Size-only backups use numbered names and retain maxFiles backups plus the active file.
- [ ] append false truncates only the active file and does not delete backups.
- [ ] Rotation behavior remains correct across all implemented file formats.

## Answer

Implemented and merged strict size-based file rotation for the parallel v2 API. `lib/src/v2/file_logger.dart` now provides `FileRotation.size` validating `maxBytes` and `maxFiles` as positive values, with `FileLogger` accepting an optional `rotation` policy. Writes count complete event frames as UTF-8 bytes; rotation happens before a write that would exceed the strict byte cap; events are never split or byte-truncated across files; an event too large for an empty file is dropped and reported through `onError` via an `_OversizedFileEventError` description without corrupting files. Size-only backups use numbered names (`app.1.log` style, extension-aware) and retain `maxFiles` backups plus the active file, shifting older backups and deleting the oldest. `append: false` truncates only the active file at open and preserves existing backups. `lib/v2.dart` exports `FileRotation` alongside the existing file logger exports. `test/v2_file_rotation_test.dart` verifies validation, pre-write rotation, byte counting, oversized-event dropping and reporting, backup shifting and retention, append-false semantics, and rotation of complete multiline pretty JSON values without splitting.

Recorded tradeoff: the spec sketches `FileRotation.size` as a `const` constructor, but the ticket requires positive-value validation and Dart const constructors cannot perform runtime argument validation. The implementation is therefore a validating non-const factory backed by a private const constructor; validation behavior takes precedence over const-ness, and the spec's `const FileRotation.size(...)` usage example cannot apply verbatim. This is an inherent spec tension, not an implementation defect.

The merge review found the implementation branch scoped to this ticket claim, the rotation policy, the additive v2 export, and the focused tests. The implementation branch already contained a merge of the integration branch, so the merge into `integration/use-case-loggers-v2` was conflict-free. No v1 pipeline behavior or prior integrated v2 implementation (TerminalLogger, MachineLogger, FileLogger lifecycle, adapters) was regressed.

Verification evidence on the merged `integration/use-case-loggers-v2` branch:

- `dart analyze` — no issues found.
- `dart test --timeout 2x` — 313 tests passed, all tests passed. The extended timeout accommodates known Windows concurrent-load 30 second default timeouts in pre-existing v1 showcase generator tests; no timeout or failure occurred in this run.

- Implementation commit: `8592d0f984e854f117be3f5deb2f8a96f05fc937` (`Implement strict v2 file size rotation`).
- Merge commit: `7e08f273084c294b1e8e4cce6f9c3db0ecdafe11` (`Merge v2 strict size-based file rotation`).
- No integration fix commit was needed.
