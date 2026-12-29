# Integration recipes

Canonical integration-recipe documentation lives in
[`../README.md#integration-recipes`](../README.md#integration-recipes).

This directory holds copyable, compile-checked recipe code and the shared
example-private utilities that debug recipes copy alongside their source.

```text
example/recipes/
  shared/
    debug_payload_encoder.dart
    debug_payload_encoder_example.dart
  <family>/
    pubspec.yaml                 # exact-version recipe package
    lib/                         # copyable recipe source
    test/                        # controlled in-process tests, no network
    lanes/<lane>/pubspec.yaml    # optional floating dependency lanes
```

Recipe packages are separate pub packages with their own dependency lanes, so
integration dependencies never enter the root `logsmith` package. Run all
discovered recipe packages and lanes from the repository root with:

```sh
dart run tool/run_recipe_lanes.dart
```

The shared debug payload encoder is documented in
[`../README.md#shared-debug-payload-encoder`](../README.md#shared-debug-payload-encoder)
and tested from the root test suite at
`test/recipes/debug_payload_encoder_test.dart`.

Implemented recipe families:

- [`bloc/`](bloc/README.md) — application-owned pure-Dart `BlocObserver`
  recipe (normal and debug variants) verified against `bloc: 9.2.2`.
