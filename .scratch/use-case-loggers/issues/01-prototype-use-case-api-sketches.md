# Prototype use-case logger API sketches

Type: prototype
Status: resolved
Blocked by: none

## Question

Prototype concrete v2 call-site sketches for `TerminalLogger`, a machine/stream logger, `FileLogger`, and `SilentLogger` over a shared `Logger` interface. Compare naming and constructor shapes, show simple and advanced call sites, and make the ergonomic consequences visible without implementing the real package.

## Comments

- 2026-12-01: Claimed the ticket and built a throwaway fake implementation in `.scratch/use-case-loggers/prototype/api_sketches/`.
- 2026-12-01: Compared three shapes: named constructors everywhere, parameter-driven constructors, and a hybrid of terse defaults plus targeted constructors/configuration.
- 2026-12-01: Presented the variants to the user. The user selected the hybrid constructor direction, `MachineLogger` as the public machine/stream name, a hidden JSON Lines default for `MachineLogger(...)`, and configurable support for all current v1 formats on `FileLogger`.

## Answer

The prototype resolves in favor of **Variant C: hybrid constructor shape**.

The resulting public API direction is:

- `TerminalLogger` keeps visual rendering-kind constructors: `.singleLine()`, `.multiline()`, and `.boxed()`.
- The machine/stream logger is publicly named `MachineLogger`.
- `MachineLogger(...)` has a hidden JSON Lines default; `MachineLogger.logfmt(...)` is the explicit common alternative.
- `FileLogger(...)` defaults sensibly to JSON Lines, but its format configuration should expose all current v1 formats: text, JSON, YAML, TOML, Mace, and logfmt. Format-specific representation details remain downstream design work.
- Advanced file behavior such as rotation belongs in typed configuration parameters rather than an exploding matrix of named constructors.
- `SilentLogger` remains a minimal deliberate-silence implementation; no additional configuration was selected or rejected by this prototype.

Artifacts:

- [Prototype README and comparison](../prototype/api_sketches/README.md)
- [Variant A — named constructors](../prototype/api_sketches/variant_a_named_constructors.dart)
- [Variant B — parameter-driven constructors](../prototype/api_sketches/variant_b_format_parameters.dart)
- [Variant C — hybrid defaults](../prototype/api_sketches/variant_c_hybrid_defaults.dart)

Verification evidence:

- `dart analyze` reports no issues for each of the three variant files.
- `dart run` completes successfully for each of the three variant files.
- The prototype was intentionally isolated under `.scratch/`; no production `lib/` API was implemented.

Commit pointer: prototype artifacts captured in `df0c2b1` (`Prototype use-case logger API sketches`); this resolution is recorded in the follow-up resolution commit.
