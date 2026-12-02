# 03: Implement TerminalLogger theme and color adaptation

**What to build:** TerminalLogger supports the complete adaptive, passive, and static theme model plus auto, always, and never color behavior without exposing Handler or probe machinery.

**Blocked by:** 02

**Status:** resolved
**Labels:** ready-for-agent

- [ ] Adaptive mode probes OSC-11, falls back through COLORFGBG, then dark, and reuses one process-lifetime result.
- [ ] Passive mode avoids active probing; static mode uses the exact selected variant.
- [ ] Unpaired themes fall back to the Catppuccin pair and inverse themes are not synthesized.
- [ ] Probe buffering, timeout, drop-oldest reporting, and fatal bypass match the fixed internal contract.
- [ ] Auto, always, and never color modes implement the specified machine-consumer and SGR-only stripping behavior.
- [ ] Hyperlinks and non-color terminal sequences follow the ADR-preserving contract.
- [ ] TERM=dumb forces ASCII border fallback even over explicit border selection.

## Answer

Implemented and merged TerminalLogger theme and color adaptation for the v2 API. `lib/src/v2/terminal_logger.dart` now supports `TerminalThemeMode` adaptive/passive/static and `TerminalColorMode` auto/always/never: adaptive mode probes OSC-11 once per process, falls back through COLORFGBG then dark, and reuses the shared process-lifetime result with v1-shaped buffering, timeout, drop-oldest reporting, and fatal bypass; passive mode avoids active probing; static mode uses the exact selected variant. Unpaired theme seeds fall back to the Catppuccin pair and inverse themes are not synthesized. Color modes implement machine-consumer detection with probe suppression per ADR 0001, SGR-only stripping that preserves hyperlinks and other non-color terminal sequences, and `TERM=dumb` forces ASCII borders even over explicit border selection. `lib/v2.dart` exports the new `TerminalThemeMode` and `TerminalColorMode` types, and `test/v2_terminal_logger_test.dart` covers all of the above through the internal sink/probe test seam without exposing Handler or probe machinery publicly.

The merge review found the branch scoped to this ticket: only the ticket file, `lib/src/v2/terminal_logger.dart`, the additive `lib/v2.dart` export list, and `test/v2_terminal_logger_test.dart` changed. The branch already contained the integration tip `86aa690c255020823ae659202a1fd5acd9987e66`, so the `--no-ff` merge applied with no conflicts. ADR 0001 machine-consumer color detection is preserved, and no v1 pipeline or prior integrated v2 behavior was regressed.

Verification evidence on the merged `integration/use-case-loggers-v2` branch:

- `dart analyze` — no issues found.
- `dart test --timeout 2x` — 359 tests passed, no failures. The extended timeout accommodates known Windows concurrent-load default timeouts in pre-existing v1 showcase generator tests; no timeout or integration-caused failure occurred in this run.

- Implementation commit: `7b5aa2a7f57a072aa114d0a248bdb5a50cf263ec` (`Implement v2 terminal theme and color adaptation`).
- Final branch commit: `8dc8c12bdd3876dc7136bcafb160a617a37aa43e` (integration merge into the ticket branch).
- Merge commit: `d4c8645bb7e3041ca8677212808cd5abf350b99c` (`Merge v2 terminal theme and color adaptation`).
- No integration fix commit was needed.
