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
    http_recipe_support.dart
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

`shared/http_recipe_support.dart` is the example-private shared HTTP event
schema and policy used by the HTTP and Dio recipe families. Recipe packages
copy it alongside their source; it imports only `package:logsmith/logsmith_core`
and does not depend on `package:http` or Dio. The `package:http` recipe is
documented in [`http/README.md`](http/README.md) and the Dio recipe is
documented in [`dio/README.md`](dio/README.md).

Implemented recipe families:

- [`bloc/`](bloc/README.md) — application-owned pure-Dart `BlocObserver`
  recipe (normal and debug variants) verified against `bloc: 9.2.2`.
- [`dio/`](dio/README.md) — passive ordinary Dio `Interceptor` recipe (normal
  and debug variants) verified against `dio: 5.11.1`.
- [`http/`](http/README.md) — passive `package:http` client composition recipe
  (normal and debug variants) verified against `http: 1.7.0`.
- [`riverpod/`](riverpod/README.md) — application-owned pure-Dart
  `ProviderObserver` recipe (normal, debug, and experimental mutation variants)
  verified against `riverpod: 3.5.0`.
- [`sentry/`](sentry/README.md) — application-owned Sentry bridge recipe with
  segmented breadcrumbs/structured logs and hybrid issue events, verified in
  floating major lanes `sentry: ^9.30.2` (`lanes/v9/`) and `sentry: ^10.10.0`
  (`lanes/v10/`) with one shared source and controlled fake-sink tests. It uses
  the same conservative redaction key vocabulary as the shared debug payload
  encoder without copying the encoder itself.
