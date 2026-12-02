# 11: Implement SilentLogger, CallbackLogger, and CompositeLogger

**What to build:** Silent, callback, and composite loggers provide the complete small-adapter layer: validating null-object behavior, custom Record output with contained failures, and ordered fan-out with lifecycle forwarding.

**Blocked by:** 01

**Status:** resolved
**Labels:** ready-for-agent

- [ ] SilentLogger accepts and validates events without output or I/O and has no extra configuration surface.
- [ ] CallbackLogger delivers immutable Records, preserves callback behavior through withAttrs, and contains callback exceptions.
- [ ] CompositeLogger rejects empty child lists and permits nested composites.
- [ ] Composite fan-out is ordered and attempts every child even when another child fails.
- [ ] Composite withAttrs derives every child and preserves structure without overriding child names.
- [ ] Composite flush and close attempt every child exposing equivalent lifecycle behavior.
- [ ] Error reporting follows the specified callback and fallback-diagnostic behavior.

## Answer

Implemented and merged the small-adapter layer for the parallel v2 API. `lib/src/v2/adapters.dart` now provides `SilentLogger` as a validating null-object logger with no output, I/O, or extra configuration surface; `CallbackLogger` delivering immutable Records to user callback code with contained callback exceptions routed to an optional `onError` hook and fallback diagnostics; and `CompositeLogger` rejecting empty child lists, permitting nested composites, fanning out in order while attempting every child even when a sibling fails, deriving every child through `withAttrs` without overriding child names, and forwarding flush/close lifecycle attempts to every child exposing equivalent behavior. Fallback diagnostics go to stderr through a zone-based test seam (`runWithAdapterDiagnosticSink`); output failures never escape logging calls. `lib/v2.dart` exports `CallbackErrorHandler`, `CallbackLogger`, `CompositeLogger`, and `SilentLogger` alongside the previously integrated FileLogger, MachineLogger, and TerminalLogger exports. `test/v2_adapters_test.dart` verifies validation, immutability, error containment, ordering, derivation, and lifecycle behavior.

The merge review found the implementation branch scoped to this ticket claim, the new adapters library, the additive v2 export, and the focused tests. The only merge conflict was the additive `lib/v2.dart` export list; resolution preserved both the adapter exports and the already integrated style/theme/themes, FileLogger, MachineLogger, and TerminalLogger exports. No v1 pipeline behavior or prior integrated v2 implementation was regressed.

Verification evidence on the merged `integration/use-case-loggers-v2` branch:

- `dart analyze` — no issues found.
- `dart test test/v2_adapters_test.dart --timeout 2x` — 16 tests passed.
- `dart test --timeout 2x` — 306 tests passed, all tests passed. The extended timeout accommodates known Windows concurrent-load 30 second default timeouts in pre-existing v1 showcase generator tests; no timeout or failure occurred in this run.

- Implementation commit: `c5f224998a9e7e14b8893cb20b65f624b81e0dce` (`Implement v2 silent, callback, and composite loggers`).
- Merge commit: `eb77ff21e9be9aed099fe4504d74f4ee1d4fe6f1` (`Merge v2 silent, callback, and composite adapters`).
- No integration fix commit was needed.
