# Golden test suite + example + API polish

Type: task
Status: resolved
Blocked by: 05, 06, 08, 09, 10

Spec §7 (`docs/spec-v1.md`):

- Golden-file tests per format per kind (six formats × three kinds where honored — text/logfmt get boxed; structured formats treat boxed as multiline).
- Parse-back conformance: YAML/TOML re-parse with real parsers; Mace via golden + fixtures (mace_dart oracle blocked upstream — note gap); theme output via ANSI-stripped goldens + style-position assertions.
- Rewrite `example/logsmith_example.dart` into a real tour of the API (all three kinds, themes, emitters, file sink); remove scaffold `Awesome` class and placeholder test.
- Ensure public exports in `lib/logsmith.dart` are clean and complete; `dart analyze` clean, `dart test` green.
- Update `GLOSSARY.md` only if new settled terms emerged during implementation (see `.devin/agents/domain.md`).

## Answer

Implemented on `impl/11-golden-tests-example`; commit pointer: `git log --grep='test: add format goldens and runnable API tour'`.

- Added 18 format/kind golden files plus a Mace hazardous-values fixture in `test/goldens/`, driven by `test/golden_test.dart` (29 tests). ANSI is stripped under forced color; token-local styling is asserted for all three kinds. Structured boxed output must equal multiline output.
- YAML and TOML parse back through their real parsers and compare complete normalized records; JSON also parses back. Existing focused encoder fixtures remain intact.
- Replaced the minimal example with a runnable tour of all three logger kinds, persistent attrs, dark/light themes, all six emitters, handler fan-out, and awaited FileSink close/read/cleanup.
- Audited `lib/logsmith.dart`: all public model, encoder, theme, handler, policy, and sink APIs are exported; internal value-tree/frame helpers stay hidden. No Awesome/placeholder code remains.
- Reconciled established glossary terms with implemented APIs: three logger kinds, function formatter seam, Emitter, MaceRecordEncoder, BorderTheme, RecordAwareSink, AsyncHandler.
- Verification: `dart pub get`; `dart format test/golden_test.dart example/logsmith_example.dart`; `dart analyze` (no issues); `dart test` (164 passed); `dart run example/logsmith_example.dart` (exit 0, file records printed and temporary directory cleaned).
- Deviation: Mace conformance is golden/fixture-based, not independent parse-back: `mace_dart.transform` remains blocked upstream. No native/runtime dependency added. Golden updates are explicit via `UPDATE_GOLDENS=1`.

## Comments

Golden inspection exposes an existing boxed-frame width discrepancy with this richer fixture (e.g. `test/goldens/text_boxed.golden` top rule versus body width). This ticket records current emitter behavior rather than modifying the text renderer; follow-up renderer work should assert rectangularity for richer records.
