# 04: Implement MachineLogger JSON output

**What to build:** MachineLogger default construction produces machine-oriented JSON output end to end, including compact JSON Lines, explicit indented JSON, stable schema fields, metadata, stream routing, and plain output guarantees.

**Blocked by:** 01

**Status:** resolved
**Labels:** ready-for-agent

- [ ] Default output is compact JSON Lines with one physical line per event.
- [ ] jsonIndent validates nonnegative values and produces explicit multiline JSON when non-null.
- [ ] Output schema includes level, levelValue, UTC time, message, attrs, and optional metadata exactly as specified.
- [ ] Structured normalization handles null, dates, durations, URIs, non-finite numbers, maps, and lists.
- [ ] stderrThreshold routing and per-stream ordering behavior match the spec.
- [ ] Each event plus newline is written as one sink write where possible.
- [ ] No ANSI or OSC sequences or machine-detection behavior affect output.

## Answer

Implemented and merged MachineLogger JSON output for the parallel v2 API. `lib/src/v2/machine_logger.dart` now provides the hidden-default JSON constructor with compact JSON Lines, nonnegative indented multiline JSON, stable machine schema fields including `levelValue`, structured value normalization, caller/isolate/diagnostic metadata, warning-threshold stdout/stderr routing, one-frame event writes, immutable `withAttrs` derivation, and output-failure containment without terminal detection or logger-added control sequences. `lib/v2.dart` exports `MachineLogger`, while `test/v2_machine_logger_test.dart` verifies schema shape, metadata, normalization, routing and ordering, physical line guarantees, indentation validation, attr precedence, plain output, and invalid-attr/error behavior. The merge review found the implementation branch scoped to the new machine logger, its focused tests, the temporary v2 export, and this ticket's claim state; v1 implementation files and ticket-01 core files were not modified.

Verification evidence on the merged `integration/use-case-loggers-v2` branch:

- `dart analyze` — no issues found.
- `dart test` — 252 tests passed, including the pre-existing v1 suite, the ticket-01 v2 core tests, and 10 new MachineLogger tests.

- Implementation commit: `3040fefb7994276d13670af82ad4ec0f86cd68af` (`Implement v2 machine JSON logging`).
- Merge commit: `9b8584478ef7e3dbd46947d23cad297866f6b1a2` (`Merge v2 machine JSON output`).
- No integration fix commit was needed.
