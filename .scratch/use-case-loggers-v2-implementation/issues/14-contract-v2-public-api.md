# 14: Contract to the v2 public API

**What to build:** The primary package API becomes the v2 use-case-oriented API: all v2 loggers and adapters are exported, temporary parallel exposure is removed, and the v1 pipeline API is removed or hidden with the test suite migrated to v2.

**Blocked by:** 03, 05, 08, 10, 12, 13

**Status:** claimed
**Labels:** ready-for-agent

- [ ] The primary import exports Logger, Record, levels, use-case loggers, adapters, and normal configuration types.
- [ ] The advanced serialization import remains the only advanced serialization seam.
- [ ] Package-owned global logging and top-level logging methods are removed.
- [ ] Handler, sink types, StreamPolicy, and user-assembled pipeline machinery are removed or no longer exported.
- [ ] Examples, tests, and package documentation compile against the v2 API.
- [ ] Public export tests verify both intended exports and absence of internal machinery.
- [ ] The package analyzer, formatter, and full test suite pass after the contract.
