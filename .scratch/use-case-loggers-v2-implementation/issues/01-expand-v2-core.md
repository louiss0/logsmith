# 01: Expand the v2 core beside v1

**What to build:** A parallel v2 logging core exists beside the unchanged v1 public API: the shared Logger base type, level convenience methods, immutable attr behavior, record-building and validation machinery, metadata capture plumbing, and test-only in-memory implementations are verifiable end to end.

**Blocked by:** None (can start immediately)

**Status:** resolved
**Labels:** ready-for-agent

- [ ] v2 Logger uses controlled inheritance and exposes only the shared primitive interface plus name.
- [ ] Level extension methods forward trace through fatal calls unchanged and custom levels remain available through generic log.
- [ ] Attrs validate, normalize, snapshot, and merge with the specified precedence; explicit null remains structured null.
- [ ] withAttrs returns immutable derived loggers while preserving implementation configuration.
- [ ] Caller, isolate, zone, time, error, and stack-trace metadata behavior matches the v2 decision spec.
- [ ] v2 Record no longer carries terminal rendering kind; rendering kind is logger configuration.
- [ ] Existing v1 public behavior and tests remain unchanged.

## Answer

Implemented and merged the parallel v2 logging core beside the unchanged v1 API. `lib/v2.dart` temporarily exports the v2 `Logger`, level conveniences, and rendering-kind-free `Record`; `lib/src/v2/logger_core.dart` provides shared validation, immutable attr snapshotting/merging, zone lookup, caller/isolate capture, timestamping, and error-without-stack completion machinery; `test/v2_core_test.dart` verifies controlled inheritance, exact level forwarding, custom levels, precedence, immutability, metadata capture, and derived `withAttrs` behavior through a test-only in-memory implementation. The merge review found the branch scoped to the ticket files and new v2/test files only, with no v1 implementation edits.

Verification evidence on the merged `integration/use-case-loggers-v2` branch:

- `dart analyze` — no issues found.
- `dart test` — 242 tests passed, including the pre-existing v1 suite and new v2 core tests.

- Implementation commit: `e1e659a3e93e2d82487315eb70089f100761ecb0` (`Implement the v2 logging core`).
- Merge commit: `b545d058e231d27ba5093f862a7f496d620471ca` (`Merge v2 logging core expansion`).
- No integration fix commit was needed.

Known limitation recorded from implementation verification: Dart zone lookup cannot distinguish an absent zone key from a key explicitly set to null, so configured zone attrs with null zone values are omitted like absent keys.
