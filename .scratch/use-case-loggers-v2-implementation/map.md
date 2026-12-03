# use-case-loggers-v2-implementation — Wayfinder Map

Label: wayfinder:map

## Destination

Implement the v2 use-case-oriented logging API specified in `../use-case-loggers/spec.md`. Work uses expand–contract: build v2 beside the unchanged v1 API, implement each vertical slice, then contract the primary public API to v2 and remove or hide the v1 pipeline.

## Key implementation decision

v2 `Record` drops the v1 rendering-kind field. Visual rendering kind is `TerminalLogger` configuration, not event data.

## Tickets

- [01 — Expand the v2 core beside v1](issues/01-expand-v2-core.md)
- [02 — Implement core TerminalLogger output](issues/02-terminal-core-output.md)
- [03 — Implement TerminalLogger theme and color adaptation](issues/03-terminal-theme-color-adaptation.md)
- [04 — Implement MachineLogger JSON output](issues/04-machine-json-output.md)
- [05 — Implement MachineLogger logfmt output](issues/05-machine-logfmt-output.md)
- [06 — Implement core FileLogger JSON lifecycle](issues/06-file-json-lifecycle.md)
- [07 — Implement FileLogger text and logfmt formats](issues/07-file-text-logfmt.md)
- [08 — Implement FileLogger YAML, TOML, and Mace formats](issues/08-file-document-formats.md)
- [09 — Implement strict size-based file rotation](issues/09-file-size-rotation.md)
- [10 — Implement time-based file rotation](issues/10-file-time-rotation.md)
- [11 — Implement SilentLogger, CallbackLogger, and CompositeLogger](issues/11-silent-callback-composite.md)
- [12 — Implement AsyncLogger](issues/12-async-logger.md)
- [13 — Publish the advanced serialization import](issues/13-advanced-serialization-import.md)
- [14 — Contract to the v2 public API](issues/14-contract-v2-public-api.md)
- [15 — Write migration guide, changelog, and user documentation](issues/15-migration-user-documentation.md)

## Decisions so far

- [01 — Expand the v2 core beside v1](issues/01-expand-v2-core.md): the parallel v2 core now exists under `lib/src/v2/` with a temporary `lib/v2.dart` export, controlled-inheritance `Logger`, rendering-kind-free `Record`, shared immutable attr/metadata machinery, and unchanged v1 behavior.
- [02 — Implement core TerminalLogger output](issues/02-terminal-core-output.md): `TerminalLogger` now renders single-line, multiline, and boxed human terminal text with static default theming, width control, explicit border overrides, stderr-threshold routing, metadata capture, zone/persistent/call-site attr precedence, and immutable configuration-preserving derivation; adaptive theme/color behavior remains ticket 03.
- [03 — Implement TerminalLogger theme and color adaptation](issues/03-terminal-theme-color-adaptation.md): `TerminalLogger` now supports adaptive/passive/static theme modes with one process-lifetime OSC-11 probe falling back through COLORFGBG to dark, auto/always/never color modes with ADR-0001 machine-consumer probe suppression and SGR-only stripping that preserves hyperlinks, Catppuccin fallback for unpaired seeds, v1-shaped probe buffering/drop-oldest/fatal bypass, and `TERM=dumb` ASCII border fallback.
- [04 — Implement MachineLogger JSON output](issues/04-machine-json-output.md): `MachineLogger` now emits plain machine JSON as compact JSON Lines or explicitly indented multiline JSON, with the stable structured schema, internal stdout/stderr threshold routing, shared immutable attr behavior, and no terminal-capability or machine-consumer format adaptation.
- [05 — Implement MachineLogger logfmt output](issues/05-machine-logfmt-output.md): `MachineLogger.logfmt` now emits dot-flattened logfmt records with compact-JSON list values, explicit nulls, visual newline continuations, dual level/levelValue fields, and the shared machine schema, metadata, and stderr-threshold routing semantics of the JSON constructor.
- [06 — Implement core FileLogger JSON lifecycle](issues/06-file-json-lifecycle.md): `FileLogger` now writes machine-schema JSON events to eagerly opened files with append/truncate behavior, shared-resource lifecycle, durability-oriented flushing, accepted-order writes, and contained error reporting; rotation and non-JSON file formats remain later tickets.
- [07 — Implement FileLogger text and logfmt formats](issues/07-file-text-logfmt.md): `FileLogger.text` now writes fully plain single-line or visual-continuation text without ANSI/OSC generation, and `FileLogger.logfmt` writes shared machine-schema logfmt in visual, escaped, or raw newline modes while preserving complete-frame rotation, lifecycle, metadata, derivation, append, and contained-error behavior.
- [08 — Implement FileLogger YAML, TOML, and Mace formats](issues/08-file-document-formats.md): `FileLogger` now writes schema-consistent YAML multi-document streams, whole-file-valid TOML `[[event]]` entries, and canonical balanced Mace documents through complete-event frames, with format-native multiline/null representation and rotation, lifecycle, metadata, error, and append behavior preserved.
- [09 — Implement strict size-based file rotation](issues/09-file-size-rotation.md): `FileRotation.size` enforces strict whole-event UTF-8 byte caps with pre-write rotation, numbered backup shifting bounded by `maxFiles`, oversized-event dropping with `onError` reporting, and append-false truncation of only the active file; the constructor is a validating non-const factory because Dart const constructors cannot validate arguments.
- [10 — Implement time-based file rotation](issues/10-file-time-rotation.md): `FileRotation.time` and `FileRotation.sizeAndTime` now provide validating aligned or rolling pre-write-only time rotation with UTC epoch/anchor boundaries, hybrid UTC timestamp/sequence backups, bounded oldest-first retention, time-first composition with strict size rotation, and complete-frame validity across all file formats.
- [11 — Implement SilentLogger, CallbackLogger, and CompositeLogger](issues/11-silent-callback-composite.md): the v2 small-adapter layer is complete with `SilentLogger` validating without output, `CallbackLogger` delivering immutable Records with contained failures and fallback diagnostics, and `CompositeLogger` providing ordered all-child fan-out, derivation, and lifecycle forwarding without overriding child names.
- [12 — Implement AsyncLogger](issues/12-async-logger.md): `AsyncLogger` now wraps any logger with bounded asynchronous delivery off the logging call path — drop-oldest backpressure reported through the async error hook, synchronous fatal draining, explicit flush and close lifecycle, post-close drop reporting, and shared-state `withAttrs` derivation preserving capacity and persistent attrs.
- [13 — Publish the advanced serialization import](issues/13-advanced-serialization-import.md): `package:logsmith/serialization.dart` now exposes public Record serialization utilities for text, JSON, logfmt, YAML, TOML, and Mace, with built-in loggers reusing the same serializers and no Handler, sink, StreamPolicy, probe, or delivery machinery exported.
- [14 — Contract to the v2 public API](issues/14-contract-v2-public-api.md): the primary `package:logsmith/logsmith.dart` API is now the v2 use-case-oriented surface; temporary parallel exports, package-owned global logging, and the v1 pipeline implementation/tests/showcase were removed or internalized, with public export tests guarding the boundary.
- [15 — Write migration guide, changelog, and user documentation](issues/15-migration-user-documentation.md): v2 now has README quickstart/documentation links, terminal/machine/file/composition-custom use-case guides, compile-checked migration examples, a structured changelog, exhaustive removed-export migration coverage, API documentation, and documentation-contract tests.
