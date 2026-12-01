# 02: Implement core TerminalLogger output

**What to build:** TerminalLogger singleLine, multiline, and boxed constructors produce complete human-oriented terminal text end to end with static default theming, routing, widths, border selection, metadata capture, and immutable child loggers.

**Blocked by:** 01

**Status:** claimed
**Labels:** ready-for-agent

- [ ] All three terminal rendering constructors emit the specified text shapes through stdout/stderr.
- [ ] TerminalLogger remains human-oriented text even when output is redirected or piped.
- [ ] singleLine defaults message and scalar attr widths to 120 terminal cells; multiline and boxed default unlimited.
- [ ] Embedded-newline escaping, multiline continuation, boxed headings, and explicit border overrides match the spec.
- [ ] stderrThreshold routing, including null and custom numeric levels, matches the spec.
- [ ] captureCaller, captureIsolate, and zoneAttrs behave with shared precedence rules.
- [ ] withAttrs preserves terminal rendering kind and every constructor configuration.
