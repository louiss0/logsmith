# logsmith-v1 — Implementation Map

Label: wayfinder:map

## Destination

The `logsmith` v1 Dart package implemented per `docs/spec-v1.md` (compiled from `.scratch/logsmith/`): core model, three logger kinds, Handler/StreamPolicy pipeline, six emitters via `Emitter` facade, theme system with ~50 bundled themes and 25 border themes, file sinks + AsyncHandler, golden + parse-back tests.

## Notes

- Spec: `docs/spec-v1.md`. Research notes: `.scratch/logsmith/research/` (esp. `mace-emitter-syntax.md`).
- Border-theme prototype to port: `example/prototype_border_themes.dart`.
- `mace_dart` conformance oracle is dev-dep only and currently blocked upstream — use string/golden conformance instead; note in tickets.
- Pure Dart / `dart:io`; deps already in pubspec: `yaml_writer`, `toml`.
- Integration branch: `integration/logsmith-v1`. Local status updates close work; no PR required.

## Decisions so far

<!-- one line per closed ticket: gist + link -->

- [Implement the core model](issues/01-core-model.md): `Level` int wrapper (success distinct identity), `Attr<T>` closed set + `Attr.any`, immutable `Record`, `LoggerKind`; spec deviation: `final class Level`.
- [Implement Logger + call-site API](issues/02-logger.md): one `Logger`, three kind ctors, `withAttrs`, caller capture + zoneAttrs opt-ins, swappable `defaultLogger`.
- [Implement Handler + StreamPolicy](issues/03-handler-streampolicy.md): `format` tear-off seam, kinds fail-fast, `.level/.always/.byLevel/.custom` policies with threshold fallback, `onSinkError` never throws.
- [Implement Emitter walk + json/logfmt](issues/04-emitter-walk-json-logfmt.md): `Emitter` facade, shared `recordToValueTree`, `json(indent:)` + charm-quoting `logfmt`; boxed seam left for 08.
- [Implement yaml/toml emitters](issues/05-yaml-toml-emitters.md): kind-aware via tree transform; TOML nulls omitted; parse-back tested.
- [Implement mace emitter](issues/06-mace-emitter.md): canonical Mace print + Mace-lines framing, key sanitization, `$(` escape; oracle gap noted.
- [Implement theme system](issues/07-theme-system.md): `Style`/`Theme`/`BorderTheme` x25, variants+pairing, color policy (NO_COLOR, Zone override, quantization); OSC-11 probe deferred.
- [Implement text formatter](issues/08-text-formatter.md): `Emitter.text` + `TextRecordEncoder`, boxed frame + heading, boxed logfmt, default logger themed.
- [Implement sinks](issues/09-sinks.md): `FileSink`/`RotatingFileSink`/`AsyncHandler`; `RecordAwareSink` seam added for level-aware flush; drop-oldest + fatal drain.
- [Implement default themes](issues/10-default-themes.md): 50 `Themes.*` (base16/catppuccin/Gogh), name-string `pair`, derivation table, mocha-latte default.

- [Golden tests, example, and API polish](issues/11-golden-tests-example.md): 18 format/kind file goldens + Mace hazard fixture, parser conformance and ANSI slot checks, runnable API/FileSink tour; Mace native oracle remains unavailable.

## Out of scope

- Flutter, network sinks, time-based rotation, isolate formatting (spec §8).
