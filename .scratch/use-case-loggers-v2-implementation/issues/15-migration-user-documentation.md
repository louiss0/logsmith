# 15: Write migration guide, changelog, and user documentation

**What to build:** Users receive complete v2 documentation: README quickstart, use-case guides, migration guide, structured changelog, compile-checked examples, and explicit migration or no-replacement notes for every removed v1 export.

**Blocked by:** 14

**Status:** claimed
**Labels:** ready-for-agent

- [ ] README quickstart demonstrates method-first logging with TerminalLogger and injection through Logger.
- [ ] Use-case documentation covers terminal, machine, file, silent, composite, async, callback, and custom logger behavior.
- [ ] Machine documentation covers schema stability and logfmt continuation caveats.
- [ ] File documentation covers format framing, rotation, durability cost, lifecycle, error behavior, and same-path limitations.
- [ ] Migration guide contains before-and-after examples for every documented v1 migration path.
- [ ] Structured changelog organizes removed, replaced, and added APIs.
- [ ] Every removed public v1 export has a migration path or explicit no-replacement note.
- [ ] Examples are executable or compile-checked where practical.
