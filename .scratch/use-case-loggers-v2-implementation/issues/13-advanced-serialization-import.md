# 13: Publish the advanced serialization import

**What to build:** Advanced users can import public Record serialization utilities for all supported formats without gaining access to Handler, sinks, StreamPolicy, or pipeline assembly machinery.

**Blocked by:** 03, 05, 08

**Status:** claimed
**Labels:** ready-for-agent

- [ ] The advanced import exposes serialization utilities covering text, JSON, logfmt, YAML, TOML, and Mace behavior.
- [ ] Serialization utilities operate on public v2 Records rather than requiring Handler wiring.
- [ ] Format-specific options needed by the v2 contracts are exposed deliberately and documented.
- [ ] The primary import remains usable without depending on advanced serialization concepts.
- [ ] No Handler, sink, StreamPolicy, probe, or delivery machinery is exported through the advanced import.
- [ ] Serialization behavior is covered by golden or conformance tests for every supported format.
