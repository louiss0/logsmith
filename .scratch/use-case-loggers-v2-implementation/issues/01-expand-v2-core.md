# 01: Expand the v2 core beside v1

**What to build:** A parallel v2 logging core exists beside the unchanged v1 public API: the shared Logger base type, level convenience methods, immutable attr behavior, record-building and validation machinery, metadata capture plumbing, and test-only in-memory implementations are verifiable end to end.

**Blocked by:** None (can start immediately)

**Status:** claimed
**Labels:** ready-for-agent

- [ ] v2 Logger uses controlled inheritance and exposes only the shared primitive interface plus name.
- [ ] Level extension methods forward trace through fatal calls unchanged and custom levels remain available through generic log.
- [ ] Attrs validate, normalize, snapshot, and merge with the specified precedence; explicit null remains structured null.
- [ ] withAttrs returns immutable derived loggers while preserving implementation configuration.
- [ ] Caller, isolate, zone, time, error, and stack-trace metadata behavior matches the v2 decision spec.
- [ ] v2 Record no longer carries terminal rendering kind; rendering kind is logger configuration.
- [ ] Existing v1 public behavior and tests remain unchanged.
