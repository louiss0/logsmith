# 03: Implement TerminalLogger theme and color adaptation

**What to build:** TerminalLogger supports the complete adaptive, passive, and static theme model plus auto, always, and never color behavior without exposing Handler or probe machinery.

**Blocked by:** 02

**Status:** claimed
**Labels:** ready-for-agent

- [ ] Adaptive mode probes OSC-11, falls back through COLORFGBG, then dark, and reuses one process-lifetime result.
- [ ] Passive mode avoids active probing; static mode uses the exact selected variant.
- [ ] Unpaired themes fall back to the Catppuccin pair and inverse themes are not synthesized.
- [ ] Probe buffering, timeout, drop-oldest reporting, and fatal bypass match the fixed internal contract.
- [ ] Auto, always, and never color modes implement the specified machine-consumer and SGR-only stripping behavior.
- [ ] Hyperlinks and non-color terminal sequences follow the ADR-preserving contract.
- [ ] TERM=dumb forces ASCII border fallback even over explicit border selection.
