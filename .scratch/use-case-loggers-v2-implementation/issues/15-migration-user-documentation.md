# 15: Write migration guide, changelog, and user documentation

**What to build:** Users receive complete v2 documentation: README quickstart, use-case guides, migration guide, structured changelog, compile-checked examples, and explicit migration or no-replacement notes for every removed v1 export.

**Blocked by:** 14

**Status:** resolved
**Labels:** ready-for-agent

- [ ] README quickstart demonstrates method-first logging with TerminalLogger and injection through Logger.
- [ ] Use-case documentation covers terminal, machine, file, silent, composite, async, callback, and custom logger behavior.
- [ ] Machine documentation covers schema stability and logfmt continuation caveats.
- [ ] File documentation covers format framing, rotation, durability cost, lifecycle, error behavior, and same-path limitations.
- [ ] Migration guide contains before-and-after examples for every documented v1 migration path.
- [ ] Structured changelog organizes removed, replaced, and added APIs.
- [ ] Every removed public v1 export has a migration path or explicit no-replacement note.
- [ ] Examples are executable or compile-checked where practical.

## Answer

Completed the v2 user-documentation and migration surface. The repository now includes a README quickstart and documentation links, use-case guides for terminal, machine, file, and composition/custom logging, a structured v2 changelog, and a v1-to-v2 migration guide with exhaustive removed-export coverage. Migration examples cover terminal/injection, machine/file/async, and composition/custom serialization paths and are compile-checked or executable where practical. API documentation was added across the public v2 surface, and documentation-contract tests guard the migration/export coverage.

Verification evidence from the ticket branch:

- `dart format --output=none --set-exit-if-changed .` — passed with 0 changes.
- `dart analyze` — no issues found.
- `dart test` — 187 tests passed, all tests passed.
- The composition/custom and machine/file/async migration examples ran successfully.

- Final implementation commit: `12424839c507357954fc9dd797dbe0eb93db9bf7` (`Document the v2 migration and use-case APIs`).
- The changelog intentionally remains under `Unreleased` until an actual v2 release version is chosen.
