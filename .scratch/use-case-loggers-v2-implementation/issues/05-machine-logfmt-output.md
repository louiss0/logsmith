# 05: Implement MachineLogger logfmt output

**What to build:** MachineLogger.logfmt produces the confirmed v1-style logfmt machine stream end to end using the shared machine schema, metadata behavior, routing, and plain-output guarantees.

**Blocked by:** 04

**Status:** claimed
**Labels:** ready-for-agent

- [ ] logfmt output uses dotted attrs flattening, compact-JSON list values, explicit nulls, and empty-attrs omission.
- [ ] Newline-containing strings use the confirmed visual continuation transformation.
- [ ] level and levelValue are both present with correct custom-level behavior.
- [ ] captureCaller, captureIsolate, and zoneAttrs match shared semantics.
- [ ] stderrThreshold routing and write behavior match MachineLogger JSON.
- [ ] No color, terminal detection, theme, or rendering-kind configuration is exposed.
