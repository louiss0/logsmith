# 04: Implement MachineLogger JSON output

**What to build:** MachineLogger default construction produces machine-oriented JSON output end to end, including compact JSON Lines, explicit indented JSON, stable schema fields, metadata, stream routing, and plain output guarantees.

**Blocked by:** 01

**Status:** claimed
**Labels:** ready-for-agent

- [ ] Default output is compact JSON Lines with one physical line per event.
- [ ] jsonIndent validates nonnegative values and produces explicit multiline JSON when non-null.
- [ ] Output schema includes level, levelValue, UTC time, message, attrs, and optional metadata exactly as specified.
- [ ] Structured normalization handles null, dates, durations, URIs, non-finite numbers, maps, and lists.
- [ ] stderrThreshold routing and per-stream ordering behavior match the spec.
- [ ] Each event plus newline is written as one sink write where possible.
- [ ] No ANSI or OSC sequences or machine-detection behavior affect output.
