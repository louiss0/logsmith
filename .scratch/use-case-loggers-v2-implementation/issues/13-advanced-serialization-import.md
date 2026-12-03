# 13: Publish the advanced serialization import

**What to build:** Advanced users can import public Record serialization utilities for all supported formats without gaining access to Handler, sinks, StreamPolicy, or pipeline assembly machinery.

**Blocked by:** 03, 05, 08

**Status:** resolved
**Labels:** ready-for-agent

- [ ] The advanced import exposes serialization utilities covering text, JSON, logfmt, YAML, TOML, and Mace behavior.
- [ ] Serialization utilities operate on public v2 Records rather than requiring Handler wiring.
- [ ] Format-specific options needed by the v2 contracts are exposed deliberately and documented.
- [ ] The primary import remains usable without depending on advanced serialization concepts.
- [ ] No Handler, sink, StreamPolicy, probe, or delivery machinery is exported through the advanced import.
- [ ] Serialization behavior is covered by golden or conformance tests for every supported format.

## Answer

Implemented the advanced v2 serialization seam. `package:logsmith/serialization.dart` now exposes `RecordSerializer` plus JSON, logfmt, text, YAML, TOML, and Mace serializers together with the stable machine-schema utility. The serializers operate on public v2 `Record` values without Handler wiring, expose the format-specific options required by the v2 contracts, and are reused inside `MachineLogger` and `FileLogger` so built-in output and advanced serialization remain consistent. `jsonIndent` validation is preserved. Export-surface tests verify that the advanced import does not expose Handler, sink, StreamPolicy, probe, or delivery machinery, while conformance tests cover the supported formats.

Verification evidence from the ticket branch after merging `integration/use-case-loggers-v2`:

- `dart analyze` — no issues found.
- `dart test` — 382 tests passed, all tests passed.

- Implementation commit: `33cad1ed34f68919eee25dc0f5cb00b551caaddc` (`Publish v2 record serialization utilities`).
- Final ticket branch commit: `0bda358f8597b7298e4fa8773d43268758639659` (`Merge branch 'integration/use-case-loggers-v2' into ticket/13-advanced-serialization-import`).
- Integrated into the ticket-14 chain through `5a4be3f0a53b32b1b683907c5f50582391f50b9f` (`Merge branch 'ticket/13-advanced-serialization-import' into ticket/14-contract-v2-public-api`).
