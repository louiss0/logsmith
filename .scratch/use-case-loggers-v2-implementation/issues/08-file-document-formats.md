# 08: Implement FileLogger YAML, TOML, and Mace formats

**What to build:** FileLogger.yaml, FileLogger.toml, and FileLogger.mace write valid format-aware file artifacts end to end using the shared logical event schema and format-native data representation.

**Blocked by:** 06

**Status:** claimed
**Labels:** ready-for-agent

- [ ] YAML output begins every event with a document marker and forms a valid multi-document stream.
- [ ] TOML output appends array-of-tables event entries and remains one valid TOML document.
- [ ] Mace output writes canonical multiline balanced documents with specified event-boundary semantics.
- [ ] Structured multiline strings use format-native faithful representations.
- [ ] JSON and YAML preserve explicit null attrs; TOML and Mace omit null attrs as specified.
- [ ] Optional metadata and structured normalization match the shared logical schema.
- [ ] All three constructors preserve rotation, lifecycle, metadata, error, and append behavior.
