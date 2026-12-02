# 02: Implement core TerminalLogger output

**What to build:** TerminalLogger singleLine, multiline, and boxed constructors produce complete human-oriented terminal text end to end with static default theming, routing, widths, border selection, metadata capture, and immutable child loggers.

**Blocked by:** 01

**Status:** resolved
**Labels:** ready-for-agent

- [ ] All three terminal rendering constructors emit the specified text shapes through stdout/stderr.
- [ ] TerminalLogger remains human-oriented text even when output is redirected or piped.
- [ ] singleLine defaults message and scalar attr widths to 120 terminal cells; multiline and boxed default unlimited.
- [ ] Embedded-newline escaping, multiline continuation, boxed headings, and explicit border overrides match the spec.
- [ ] stderrThreshold routing, including null and custom numeric levels, matches the spec.
- [ ] captureCaller, captureIsolate, and zoneAttrs behave with shared precedence rules.
- [ ] withAttrs preserves terminal rendering kind and every constructor configuration.

## Answer

Implemented and merged core TerminalLogger output for the parallel v2 API. `lib/src/v2/terminal_logger.dart` now provides single-line, multiline, and boxed terminal constructors with static Catppuccin Mocha default theming, human-oriented text through stdout/stderr, newline escaping or continuations, bordered headings and explicit border overrides, message/scalar-value terminal-cell widths with constructor-specific defaults, warning-threshold stream routing including nullable and custom numeric thresholds, caller/isolate/zone metadata behavior, immutable `withAttrs` derivation that preserves rendering kind and constructor configuration, and contained output failures. `lib/src/text_encoder.dart` gained additive message-width and explicit-border options used by TerminalLogger without changing existing v1 defaults; `lib/v2.dart` exports the terminal API and its theme/border configuration types alongside the previously integrated MachineLogger and FileLogger exports. `test/v2_terminal_logger_test.dart` verifies all rendering shapes, widths, routing, metadata, precedence, and derivation behavior, while existing v1 text emitter tests continue to cover prior behavior.

The merge review found the implementation branch scoped to this ticket claim, the additive text encoder support, the new terminal logger, the additive temporary v2 export, and the focused tests. The only merge conflict was the additive `lib/v2.dart` export list; resolution preserved both ticket-02 exports and the already integrated FileLogger/MachineLogger exports. No v1 pipeline behavior or prior integrated v2 machine/file implementation was regressed.

Verification evidence on the merged `integration/use-case-loggers-v2` branch:

- `dart analyze` — no issues found.
- `dart format --output=none --set-exit-if-changed lib test` — 48 files, 0 changed.
- `dart test test/v2_terminal_logger_test.dart test/text_emitter_test.dart` — 34 tests passed.
- `dart test --timeout 2x` — 290 tests passed. The extended timeout accommodates known Windows concurrent-load 30 second default timeouts in pre-existing v1 showcase generator tests; no timeout or integration-caused failure occurred in this run.

- Implementation commit: `683555026b60d29bc0d7f03a25aa85e11cfc6988` (`Implement v2 terminal core output`).
- Merge commit: `4d6f7c97c3958522b70534c24752aee0fba3ecc1` (`Merge v2 TerminalLogger core output`).
- No integration fix commit was needed.

Adaptive theme/color modes, process-lifetime probe behavior, and `TERM=dumb` ASCII fallback intentionally remain ticket 03 scope.
