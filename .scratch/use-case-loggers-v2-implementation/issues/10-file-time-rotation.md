# 10: Implement time-based file rotation

**What to build:** FileRotation.time and FileRotation.sizeAndTime provide aligned and rolling time rotation end to end with UTC hybrid timestamp and sequence backup names, correct composition, and bounded retention.

**Blocked by:** 09

**Status:** resolved
**Labels:** ready-for-agent

- [ ] FileRotation.time supports positive periods and aligned or rolling mode.
- [ ] Aligned mode uses UTC epoch-aligned period boundaries; rolling anchors at active-file open and re-anchors after rotation.
- [ ] Rotation is checked only before writes and uses no background timer.
- [ ] Hybrid UTC timestamp and sequence backup names disambiguate repeated rotations.
- [ ] sizeAndTime checks time first and rotates when either limit requires it.
- [ ] Retention counts backups rather than the active file and removes oldest backups.
- [ ] Rotated files remain valid artifacts for every file format.

## Answer

Implemented and merged time-based file rotation for the parallel v2 API. `FileRotation.time` and `FileRotation.sizeAndTime` validate positive periods, size caps, and backup counts. Time-containing policies rotate only before writes, with no background timer: aligned mode uses UTC epoch-aligned period boundaries, while rolling mode anchors when the active file opens and re-anchors after each rotation. Hybrid UTC timestamp/sequence backup names disambiguate repeated rotations, retention counts backups rather than the active file and removes oldest backups across timestamps and sequences, and `sizeAndTime` checks time first before strict whole-event size handling. Rotation preserves complete format frames across JSON, text, logfmt, YAML, TOML, and Mace file output. `lib/v2.dart` additively exports `FileTimeRotationMode`.

The merge review found the implementation branch scoped to this ticket claim, the rotation implementation, the additive v2 export, and focused rotation tests. The merge into `integration/use-case-loggers-v2` was conflict-free and preserved the subsequently integrated ticket 03 terminal theme/color adaptation exports and behavior. No v1 pipeline behavior or prior integrated v2 implementation was regressed.

Verification evidence on the merged `integration/use-case-loggers-v2` branch:

- `dart analyze` — no issues found.
- `dart test --timeout 2x --concurrency 4` — 369 tests passed and 2 pre-existing v1 showcase generator tests failed after the extended one-minute timeout (`test/mace_showcase_test.dart` and `test/showcase_test.dart`) under Windows concurrent load; no ticket-scope test failed.
- `dart test --timeout 3x --concurrency 2` — 371 tests passed, all tests passed. The reduced concurrency accommodates the known Windows concurrent-load showcase timeout behavior without changing product code.

- Implementation commit: `add5b0ff77ddb5317a370ac390f9a0438c7b4a24` (`Implement v2 time-based file rotation`).
- Final branch commit: `f84b4457638ffa687a2cb2afe74d92dc2f483947` (`Merge branch 'integration/use-case-loggers-v2' into ticket/10-file-time-rotation`).
- Merge commit: `be736d823d52fdd54bb62794114788570f09e72f` (`Merge v2 time-based file rotation`).
- No integration fix commit was needed.
