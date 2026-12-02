# 06: Implement core FileLogger JSON lifecycle

**What to build:** The unnamed FileLogger constructor writes JSON events end to end to a file with eager open, append or truncate behavior, lifecycle methods, error reporting, ordering, and durability-oriented flushing.

**Blocked by:** 01

**Status:** resolved
**Labels:** ready-for-agent

- [ ] Missing files are created eagerly while missing parent directories are not created.
- [ ] append true appends and append false truncates only the active file at open.
- [ ] Compact JSON Lines and explicitly indented JSON value sequences follow the machine-compatible logical schema.
- [ ] flushOn defaults to error, nullable opt-out works, and flush operations use the strongest available disk-flush primitive.
- [ ] flush completes pending output according to the durability policy; close flushes and is idempotent.
- [ ] Logging after close throws StateError; flush after close is a no-op.
- [ ] onError and fallback stderr diagnostics report open, write, and flush failures without throwing through log.
- [ ] Events from one FileLogger are written in accepted order.

## Answer

Implemented and merged the core FileLogger JSON lifecycle for the parallel v2 API. `lib/src/v2/file_logger.dart` now provides the unnamed JSON `FileLogger` with synchronous eager open, append/truncate-at-open behavior, compact JSON Lines or explicitly indented complete JSON values using the machine-compatible logical schema, strongest available synchronous file flushing, severity-triggered flushing with nullable opt-out, idempotent close, `StateError` on post-close logging, shared file resources across `withAttrs`, accepted-order synchronous writes, and `onError`/fallback stderr reporting that contains output failures. `lib/v2.dart` exports `FileLogger` and `FileErrorHandler`; `test/v2_file_logger_test.dart` covers open behavior, append/truncate, schema and normalization, indentation validation, lifecycle, shared resources, ordering, programmer-error validation, serialization failure containment, fallback diagnostics, and throwing error hooks. The merge review found the branch scoped to this ticket claim, the new file logger, the additive temporary v2 export, and the new focused tests; no v1 implementation files or prior v2 core/machine implementation files were modified.

Verification evidence on the merged `integration/use-case-loggers-v2` branch:

- `dart analyze` — no issues found.
- `dart test test/v2_file_logger_test.dart` — 15 tests passed.
- `dart test --timeout 2x` — 267 tests passed.
- Exact default-timeout `dart test` was run three times. No FileLogger, v2, or behavioral regression failed, but the command exited 1 each time because pre-existing v1 showcase generator tests hit their 30 second test timeout under heavy concurrent Windows load: `test/mace_showcase_test.dart: every generated Mace theme example uses the real emitter API` failed in all three runs, and `test/showcase_test.dart: generator emits runnable Dart examples that use the real API` also timed out in one run. A targeted rerun of `dart test test/showcase_test.dart test/mace_showcase_test.dart` passed all 6 tests, and the extended-timeout full suite passed all 267 tests, so no integration-caused failure was found and no integration fix commit was needed.

- Implementation commit: `fd21ffe2d8e0b569fa3c171f29726c0acd0fcfa0` (`Implement v2 FileLogger JSON lifecycle`).
- Merge commit: `9c27834700fa164d62ee8a8bf24aa34b531422c6` (`Merge v2 FileLogger JSON lifecycle`).
- No integration fix commit was needed.
