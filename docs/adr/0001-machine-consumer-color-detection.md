# ADR 0001: Per-target color detection for machine consumers

- Status: Accepted
- Date: 2026-11-30

## Context

Log output can be read either by a human in a terminal or by a machine consumer such as an AI coding agent, CI system, pipe, file, daemon, or another program. Terminal capability alone is not always sufficient because some agent harnesses allocate pseudo-terminals. In that case a child process sees a terminal even though the eventual consumer is not a human.

At the same time, terminal hostedness is not audience. IDE terminals normally have human readers, so IDE detection must not disable color.

## Decision

Resolve color policy independently for each output target.

`stdout` and `stderr` use their own terminal and ANSI-capability state. Custom sinks are treated as non-terminals unless they implement `TerminalCapabilities`; an explicitly configured policy or `AnsiSink` policy remains authoritative.

Detection considers both terminal capability and machine-consumer environment markers. Generic markers (`AI_AGENT`, `AGENT`) and high-confidence vendor markers disable styling even when a pseudo-terminal is present. Users may add custom marker names per handler.

The precedence order is:

1. Programmatic `forceColor` configuration.
2. `NO_COLOR` with a non-empty value, or `CLICOLOR=0`.
3. Environment force variables (`FORCE_COLOR`, `CLICOLOR_FORCE`) with active values.
4. Automatic target, ANSI, `TERM=dumb`, and machine-consumer detection.

When color is disabled, emitters remove only SGR styling. Hyperlinks and other non-styling terminal sequences are preserved. The explicit `AnsiSink` wrapper remains the boundary that strips all ANSI and OSC sequences when complete plain output is required.

Detection never changes the log format automatically. JSON and logfmt remain explicit machine-consumer format choices.

## Consequences

- AI agents that allocate pseudo-terminals receive uncolored logs when they advertise themselves through supported environment markers.
- Human IDE terminals are unaffected because IDE environment variables are not machine-consumer markers.
- stdout and stderr can receive different treatment when only one is a terminal.
- Explicit configuration can preserve color for snapshots, tests, demonstrations, or terminal recording pipelines.
- Vendor markers are heuristic and must remain conservative; unrecognized agents can still use `AI_AGENT`, `NO_COLOR`, or explicit configuration.
