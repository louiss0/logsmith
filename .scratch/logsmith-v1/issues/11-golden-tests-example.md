# Golden test suite + example + API polish

Type: task
Status: claimed
Blocked by: 05, 06, 08, 09, 10

Spec §7 (`docs/spec-v1.md`):

- Golden-file tests per format per kind (six formats × three kinds where honored — text/logfmt get boxed; structured formats treat boxed as multiline).
- Parse-back conformance: YAML/TOML re-parse with real parsers; Mace via golden + fixtures (mace_dart oracle blocked upstream — note gap); theme output via ANSI-stripped goldens + style-position assertions.
- Rewrite `example/logsmith_example.dart` into a real tour of the API (all three kinds, themes, emitters, file sink); remove scaffold `Awesome` class and placeholder test.
- Ensure public exports in `lib/logsmith.dart` are clean and complete; `dart analyze` clean, `dart test` green.
- Update `GLOSSARY.md` only if new settled terms emerged during implementation (see `.devin/agents/domain.md`).
