# 12: Implement AsyncLogger

**What to build:** AsyncLogger wraps any logger with bounded asynchronous delivery, drop-oldest backpressure, fatal draining, explicit flush and close lifecycle, and contained error reporting.

**Blocked by:** 11

**Status:** resolved
**Labels:** ready-for-agent

- [ ] Constructor validates positive capacity and preserves the inner logger name.
- [ ] Events are delivered in accepted order through a bounded queue off the logging call path.
- [ ] A full queue drops the oldest event and reports the drop through the async error path.
- [ ] Fatal records drain queued events synchronously before returning.
- [ ] flush drains all queued events and close drains then closes the inner logger where possible.
- [ ] Logging after close follows the specified lifecycle and error-reporting behavior.
- [ ] withAttrs preserves async capacity, inner delivery behavior, and persistent attrs.

## Answer

Implemented and merged the v2 `AsyncLogger` for the parallel v2 API. `lib/src/v2/adapters.dart` now provides `AsyncLogger` as a bounded asynchronous delivery wrapper around any logger: the constructor validates positive capacity and preserves the inner logger name; events are snapshotted with immutable normalized attrs at the logging call and delivered in accepted order through a bounded queue drained off the logging call path via microtask scheduling; a full queue drops the oldest event and reports the drop through the optional `onError` async error hook with stderr fallback diagnostics; fatal records drain queued events synchronously before returning; `flush` drains all queued events and `close` drains, stops accepting events, and closes the inner logger where it exposes equivalent lifecycle behavior; logging after close drops the record and reports it through the error path; `withAttrs` shares the async state and capacity while deriving the inner logger so persistent attrs are preserved. Delivery failures and hook failures are contained and reported without escaping logging calls. `lib/v2.dart` exports `AsyncErrorHandler` and `AsyncLogger` alongside the previously integrated adapter exports. `test/v2_adapters_test.dart` verifies validation, ordering, backpressure drops, fatal draining, flush/close lifecycle, post-close behavior, error containment, and derivation.

The merge review found the implementation branch scoped to this ticket claim, the async adapter addition in the v2 adapters library, the additive v2 export, and the focused tests. The merge applied cleanly with no conflicts (`ort` strategy). No v1 pipeline behavior or prior integrated v2 implementation was regressed.

Verification evidence on the merged `integration/use-case-loggers-v2` branch:

- `dart analyze` — no issues found.
- `dart test --timeout 3x` — 346 tests passed, all tests passed. The extended timeout accommodates known Windows concurrent-load 30 second default timeouts in pre-existing v1 showcase generator tests; no timeout or failure occurred in this run.

- Implementation commit: `6237411bd7b4d1acf0cf39cc7c9bc70f80811088` (`Implement v2 AsyncLogger`).
- Final branch commit: `ac3b07b049055aa07b03221906c38a6913882839` (`Merge branch 'integration/use-case-loggers-v2' into ticket/12-async-logger`).
- Merge commit: `414df8bdb18ca2f4cd7cd61e24551c8c0242bfd9` (`Merge v2 AsyncLogger`).
- No integration fix commit was needed.
