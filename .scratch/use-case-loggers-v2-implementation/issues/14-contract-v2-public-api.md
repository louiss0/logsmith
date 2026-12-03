# 14: Contract to the v2 public API

**What to build:** The primary package API becomes the v2 use-case-oriented API: all v2 loggers and adapters are exported, temporary parallel exposure is removed, and the v1 pipeline API is removed or hidden with the test suite migrated to v2.

**Blocked by:** 03, 05, 08, 10, 12, 13

**Status:** resolved
**Labels:** ready-for-agent

- [ ] The primary import exports Logger, Record, levels, use-case loggers, adapters, and normal configuration types.
- [ ] The advanced serialization import remains the only advanced serialization seam.
- [ ] Package-owned global logging and top-level logging methods are removed.
- [ ] Handler, sink types, StreamPolicy, and user-assembled pipeline machinery are removed or no longer exported.
- [ ] Examples, tests, and package documentation compile against the v2 API.
- [ ] Public export tests verify both intended exports and absence of internal machinery.
- [ ] The package analyzer, formatter, and full test suite pass after the contract.

## Answer

Contracted the primary package API to the v2 use-case-oriented API. `package:logsmith/logsmith.dart` now exports the v2 `Logger`, `Record`, levels, use-case loggers, composition/async/callback adapters, and normal configuration/theme surface. `package:logsmith/serialization.dart` remains the sole advanced serialization seam. The temporary `lib/v2.dart` export, package-owned top-level logging, v1 pipeline implementations, v1-only tests/goldens/showcase examples, and the old public logger/sink modules were removed or internalized. README, example code, and tests now compile against v2, and `test/public_api_test.dart` verifies both intended exports and the absence of internal machinery.

Verification evidence from the ticket branch:

- `dart format --output=none --set-exit-if-changed .` — formatted 46 files, 0 changed.
- `dart analyze` — no issues found.
- `dart test` — 181 tests passed, all tests passed.

- Final implementation commit: `9bdd5abcf98e4c7ab07efd8b1012c09f9daa1a33` (`Contract the public API to v2 use-case loggers`).
