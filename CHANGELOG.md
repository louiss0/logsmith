## 3.0.0 — runtime control, portable core, and migration docs

This is a major release because nested attr collision semantics change universally. Most v2 code remains source-compatible, and the platform split and new features are additive. See `docs/migration-v2-to-v3.md` for task-oriented migration examples and the exact nested-map behavior change.

### Breaking behavior

- **Universal deep recursive merge for attrs.** Attr precedence remains later-over-earlier, but when both sides of a collision are maps they now merge recursively at every nesting level instead of replacing the whole map. This applies to zone, persistent, derived, grouped, and call-site attrs, and to system-owned scope and timer attr layers. Scalar values and explicit nulls still replace earlier values; a mixed map/non-map collision keeps the later value; explicit null remains distinct from absence. Code that relied on replacing a nested map wholesale must be updated.

### Added

- **Runtime control.** `RuntimeController` and `ControlledLogger` provide explicit numeric minimum-level filtering, a disabled state that suppresses every event including fatal, pause with a bounded replay buffer (default 1024, oldest-drop overflow, replay-time filtering and timestamps), immutable `RuntimeControlCounters` (`filtered`, `replayDropped`, `replayed`, `coalesced`), and contained per-record hooks (`onFiltered`, `onReplayDropped`, `onReplayed`, `onCoalesced`). There is no hidden global or zone control plane.
- **Repeat coalescing.** `RepeatCoalescingPolicy` (`window`, `passThrough`, optional `key`) is assigned to `controller.repeatPolicy` and is disabled by default. It suppresses consecutive repeats beyond the pass-through allowance inside a sliding inactivity window and emits one structured summary under `logsmith.repeat` (`suppressed`, `window`, `pass_through`) when a burst ends. Distinct events are never rate-limited.
- **Time sources.** `TimeSource`, `ScheduledCallback`, `SystemTimeSource`, and `ManualTimeSource` provide the shared monotonic clock and cancellable single-shot scheduling used by timers and repeat coalescing. `ManualTimeSource.advance` gives deterministic tests. Time sources do not own wall-clock `Record.time`.
- **Timers and scoped operations.** `TimerLogger` adds named timers (`startTimer`, `endTimer`, `cancelTimer`) and scoped operation timers (`startOperation`, `time`, `timeAsync`) through `TimerOperations`, `TimerHandle`, and `MeasurementContext`. Lifecycle facts live under `logsmith.timer` with deterministic IDs, semantic severity, typed durations, and nested `parent_id`/`path`/`depth`. Timer capability is not part of the base `Logger` interface.
- **Structural attr grouping.** `GroupedLogger`, `LoggerGrouping.withGroup`, and `groupAttrs` construct ordinary nested attr maps with no hidden group metadata. Nested grouping composes deeper paths, grouped attrs deep-merge, and the reserved `logsmith` namespace is rejected as a group label and kept top-level.
- **Visual scopes.** `ScopeLogger` and `VisualScopeOperations` add explicit manual and lexical operational lifetimes with membership under `logsmith.scope`, `parent_id`/`path`/`depth`, semantic outcomes, typed durations, first-terminal-wins behavior, and timer capability delegation. There is no hidden zone propagation, timeout, or garbage-collection finalization.
- **Portable sink output.** `SinkLogger` writes one complete serialized frame per accepted record to caller-supplied primary and error `StringSink`s with severity-aware routing, configurable `errorThreshold`, `RecordSerializer` injection, and contained failures. The default serializer is compact newline-terminated JSON equivalent to `JsonRecordSerializer()`.
- **Portable core entrypoint.** `package:logsmith/logsmith_core.dart` exports the portable event model and composition API: `Logger`, `Record`, `Level`, attrs, `IsolateIdentity` data, `CompositeLogger`, `AsyncLogger`, `CallbackLogger`, `SilentLogger`, runtime control, timers, time sources, scopes, structural grouping, `SinkLogger`, `PrintCapture`, and the abstract `RecordSerializer` seam. `package:logsmith/logsmith.dart` remains the native superset with terminal, machine, and file loggers, themes, and native capture. `package:logsmith/serialization.dart` remains the portable concrete serializer surface.
- **Environment capture.** `PrintCapture` (portable, Dart `print` only), `StdioCapture` (native `dart:io` `stdout`/`stderr`), and `EnvironmentCapture` (native combined print and stdio) convert foreign output inside explicitly scoped dynamic regions into ordinary records with source identity at `logsmith.capture.source` nested under the reserved `logsmith` map, redirect-by-default with explicit `tee`, incremental per-stream decoding, lexical innermost-wins nesting, per-isolate scope, and recursion protection. No browser console interception is claimed.
- **Integration recipes.** Compile-checked, copyable recipes under `example/recipes/` for `package:http` clients, Dio interceptors, Bloc observers, Riverpod observers, and Sentry bridges, with normal metadata-only and debug payload-preview variants where specified and one shared conservative debug payload encoder. Core logsmith has no integration-specific runtime dependencies.
- **Documentation and examples.** New v2-to-v3 migration guide and compile-checked migration examples, use-case guides for runtime control, grouping, scopes, timers, portable sink output, environment capture, platform support, and testing with record capture and deterministic time, plus compile-checked examples for custom levels, testing records, and each feature. The former minimum-level custom-logger example now teaches generic filtering through `RuntimeController` plus `ControlledLogger` and keeps controlled inheritance for a legitimate custom destination.

### Support claims

- Existing native VM platform support remains; the native VM test suite continues to pass.
- Browser behavior tests for `package:logsmith/logsmith_core.dart` and `package:logsmith/serialization.dart` exist under `browser_test/` and passed locally in Microsoft Edge (Chromium) on Windows under `dart2js` and `dart2wasm`. The required Chrome-on-Ubuntu matrix (Dart `3.13.2` and `stable` under both `dart2js` and `dart2wasm`) is configured in `.github/workflows/ci.yml` but has not been executed in this environment, so the narrow `web-compatible` support claim is pending that matrix and is not asserted as already established.
- This is not a Node support claim, not a full-package browser-support claim, and not a browser-console destination claim. Native destinations (`TerminalLogger`, `MachineLogger`, `FileLogger`, `StdioCapture`, `EnvironmentCapture`) remain native-only.
- Integration recipe version evidence is bound to exact tested versions for single-major recipes and floating major-lane tips for Sentry: `http` `1.7.0`, `dio` `5.11.1`, `bloc` `9.2.2`, `riverpod` `3.5.0`, and Sentry lanes resolved to `9.30.2` and `10.10.0`. Recipe tests use controlled in-process fakes with no network calls; no recipe makes an end-to-end browser, live-network, or live-service claim.

### Compatibility and migration

- Existing native imports of `package:logsmith/logsmith.dart` continue to compile, and existing use-case logger construction and lifecycle behavior remain source-compatible.
- The major version is required by the universal deep attr merge change, not by import or constructor breakage.
- Custom controlled-inheritance implementations remain responsible for validation, immutable derivation, snapshotting, containment, and lifecycle behavior.
- The v1 pipeline API is not restored as a compatibility surface.
- The v2 machine schema remains stable-additive; existing field meanings and types are unchanged and new optional fields may be added.

## 2.0.0 — v2 use-case logger API

This is a clean major-version break from the v1 pipeline API. See `docs/migration-v1-to-v2.md` for task-oriented migration examples and the exhaustive removed-export inventory.

### Removed

- Package-owned mutable `defaultLogger` and the top-level `trace`, `debug`, `info`, `success`, `warning`, `error`, and `fatal` functions.
- Public user-assembled pipeline machinery: `Handler`, `StreamPolicy`, `RecordAwareSink`, `FileSink`, `RotatingFileSink`, `AsyncHandler`, `closeSink`, `SinkErrorHandler`, and `reportSinkError`.
- The `Emitter` formatter facade and the v1 `JsonRecordEncoder`, `LogfmtRecordEncoder`, `YamlRecordEncoder`, `TomlRecordEncoder`, and `MaceRecordEncoder` pipeline formatter types.
- `LoggerKind` and `LoggerKinds` as public record/wiring concepts.
- Public terminal sink customization and stripping machinery: `TerminalCapabilities`, `ColorPolicy`, `AnsiSink`, `stripAnsi`, and `stripAnsiStyling`.
- Rendering kind and zone identity from the public `Record` data model.

### Replaced

- v1 concrete `Logger.singleLine`, `Logger.multiline`, and `Logger.boxed` pipeline construction with use-case loggers: `TerminalLogger`, `MachineLogger`, `FileLogger`, and `SilentLogger`.
- v1 multiple-handler fan-out with `CompositeLogger`.
- v1 `AsyncHandler` delivery with `AsyncLogger`, which wraps any v2 `Logger` directly.
- v1 custom sinks and record-aware sink behavior with `CallbackLogger` or controlled inheritance from the v2 `Logger` base type.
- v1 emitter/encoder formatting with advanced serializer types exposed only through `package:logsmith/serialization.dart`: `JsonRecordSerializer`, `LogfmtRecordSerializer`, `TextRecordSerializer`, `YamlRecordSerializer`, `TomlRecordSerializer`, and `MaceRecordSerializer`.
- v1 sink error hooks with destination-specific `FileErrorHandler`, `AsyncErrorHandler`, and `CallbackErrorHandler` typedefs.
- v1 soft rotating-file-sink behavior with frame-aware `FileRotation.size`, `.time`, and `.sizeAndTime` policies using strict whole-event UTF-8 byte caps.

### Added

- A method-first controlled-inheritance `Logger` interface with package-owned level extension methods and immutable `withAttrs` derivation.
- `TerminalLogger` rendering shapes, passive theme selection by default with opt-in adaptive/static modes, automatic/forced/disabled color modes, stderr thresholds, width controls, and opt-in caller/isolate metadata.
- `MachineLogger` JSON and logfmt output using the stable-additive structured schema with explicit `levelValue`.
- `FileLogger` JSON, text, logfmt, YAML, TOML, and Mace constructors with complete event framing, eager lifecycle, explicit flush/close operations, error reporting, and size/time rotation.
- `CompositeLogger`, `AsyncLogger`, `CallbackLogger`, and `SilentLogger` adapters.
- `FileRotation`, `FileTimeRotationMode`, `FileTextLayout`, and `LogfmtNewlineMode` configuration types.
- Independent basic and advanced imports: `package:logsmith/logsmith.dart` for logging and `package:logsmith/serialization.dart` for record-frame serialization utilities.
- User documentation for terminal, machine, file, composition, asynchronous, callback, silent, and custom logger behavior, plus compile-checked migration examples.

### Compatibility

- The v2 machine schema is stable-additive: consumers should tolerate newly added optional fields while existing field meanings remain stable.
- The primary v2 public API follows semantic versioning from its first stable v2 release.
- The v1 pipeline API is not retained as a parallel compatibility surface; migration is explicit and documented.

## 1.0.0

Initial stable release.

- Immutable structured records with nested attrs, persistent logger attrs, zone attrs, caller capture, and sentinel-based record copying.
- Single-line, multiline, and boxed loggers with level-based stdout/stderr routing.
- Six emitters: terminal text, JSON, YAML, TOML, Mace, and logfmt.
- Fifty bundled terminal themes with dark/light pairs, style inheritance, color-depth quantization, OSC-8 hyperlinks, and OSC-11 adaptive terminal-background selection.
- Terminal policy detection for `NO_COLOR`, force-color variables, terminal capabilities, pseudo-terminals, and machine consumers.
- File and rotating-file sinks, record-aware flushing, ANSI-stripping sinks, and bounded asynchronous delivery.
- Opt-in isolate identity and terminal-cell-aware scalar truncation for human-readable output.
