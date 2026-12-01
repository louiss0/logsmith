# 06: Implement core FileLogger JSON lifecycle

**What to build:** The unnamed FileLogger constructor writes JSON events end to end to a file with eager open, append or truncate behavior, lifecycle methods, error reporting, ordering, and durability-oriented flushing.

**Blocked by:** 01

**Status:** claimed
**Labels:** ready-for-agent

- [ ] Missing files are created eagerly while missing parent directories are not created.
- [ ] append true appends and append false truncates only the active file at open.
- [ ] Compact JSON Lines and explicitly indented JSON value sequences follow the machine-compatible logical schema.
- [ ] flushOn defaults to error, nullable opt-out works, and flush operations use the strongest available disk-flush primitive.
- [ ] flush completes pending output according to the durability policy; close flushes and is idempotent.
- [ ] Logging after close throws StateError; flush after close is a no-op.
- [ ] onError and fallback stderr diagnostics report open, write, and flush failures without throwing through log.
- [ ] Events from one FileLogger are written in accepted order.
