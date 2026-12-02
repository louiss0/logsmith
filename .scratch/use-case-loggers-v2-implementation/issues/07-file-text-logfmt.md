# 07: Implement FileLogger text and logfmt formats

**What to build:** FileLogger.text and FileLogger.logfmt write complete plain file output end to end with their resolved layout and newline-mode configuration.

**Blocked by:** 06

**Status:** claimed
**Labels:** ready-for-agent

- [ ] FileLogger.text singleLine escapes embedded newlines and emits one physical line per event.
- [ ] FileLogger.text multiline preserves multiline content using the specified continuation style.
- [ ] FileLogger.logfmt visual mode matches MachineLogger visual continuation behavior by default.
- [ ] Escaped newline mode keeps each logfmt event on one physical line.
- [ ] Raw newline mode emits literal newlines without adding visual markers.
- [ ] Both constructors preserve rotation, lifecycle, metadata, error, and append behavior from the file core.
- [ ] Output contains no logger-added ANSI or OSC sequences.
