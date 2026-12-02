# 05: Implement MachineLogger logfmt output

**What to build:** MachineLogger.logfmt produces the confirmed v1-style logfmt machine stream end to end using the shared machine schema, metadata behavior, routing, and plain-output guarantees.

**Blocked by:** 04

**Status:** resolved
**Labels:** ready-for-agent

- [ ] logfmt output uses dotted attrs flattening, compact-JSON list values, explicit nulls, and empty-attrs omission.
- [ ] Newline-containing strings use the confirmed visual continuation transformation.
- [ ] level and levelValue are both present with correct custom-level behavior.
- [ ] captureCaller, captureIsolate, and zoneAttrs match shared semantics.
- [ ] stderrThreshold routing and write behavior match MachineLogger JSON.
- [ ] No color, terminal detection, theme, or rendering-kind configuration is exposed.

## Answer

Implemented and merged MachineLogger logfmt output for the parallel v2 API. `lib/src/v2/machine_logger.dart` now provides the `MachineLogger.logfmt` factory emitting v1-style dot-flattened logfmt records: dotted attrs flattening, compact-JSON list values, explicit nulls, empty-attrs omission, visual continuation transformation for newline-containing strings, both `level` and `levelValue` fields with correct custom-level behavior, shared `captureCaller`/`captureIsolate`/`zoneAttrs` semantics, stderrThreshold routing and one-write behavior matching the JSON constructor, and no color, terminal detection, theme, or rendering-kind configuration. The encoder was generalized from a fixed `JsonEncoder` to an `encodeRecord` function shared by both constructors. `test/v2_machine_logger_test.dart` adds focused logfmt coverage for flattening, quoting, null/list/empty-map behavior, custom levels with numeric stderr routing, capture metadata, zone and derived persistent attrs, structured normalization, terminal-control escaping, and output-failure containment. The merge review found the implementation branch scoped to `machine_logger.dart`, its tests, and this ticket's claim state; v1 implementation files and prior integrated v2 behavior were not modified.

Verification evidence on the merged `integration/use-case-loggers-v2` branch:

- `dart analyze` — no issues found.
- `dart format --output=none --set-exit-if-changed lib test` — 46 files, 0 changed.
- `dart test --timeout 2x` — all 274 tests passed, including the pre-existing v1 suite, prior integrated v2 tickets, and the new MachineLogger logfmt tests. The 2x timeout accommodates known Windows concurrent-load 30s default timeouts in v1 showcase generator tests, which are unrelated to this ticket.

- Implementation commit: `8073decd613b1d2ad632a7739fd481ddea9cc065` (`Implement v2 machine logfmt logging`).
- Merge commit: `26b46e2` (`Merge v2 MachineLogger logfmt output`).
- No integration fix commit was needed.
