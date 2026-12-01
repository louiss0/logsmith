# Prototype zero-config constructor shapes

Type: prototype
Status: resolved
Blocked by: none

## Question

Prototype the smallest Dart constructor surface that makes `Logger.singleLine()` emit static themed terminal output while preserving explicit handler injection and a self-documenting `Logger.silent` escape. Compare concrete approaches for representing omitted handlers versus deliberate silence — nullable handler lists, constructor separation, sentinel-like techniques available in Dart, or explicit opt-out parameters — with compile-time and call-site consequences shown as small code excerpts.

## Comments

- 2026-11-30 prototype reaction: constructor separation is the preferred ideal end-state, but the nullable handler list is an acceptable fallback when v1.1 compatibility is weighed. `handlers: null` meaning omission/default is acceptable if documented. `handlers: const []` may remain silent, but it is the non-obvious spelling; `Logger.silent()` should be the readable no-output spelling.

## Answer

Resolved 2026-11-30. Prototype asset: [constructor shape comparison](../prototype/constructor_shapes/README.md), runnable evidence in [constructor_shapes.dart](../prototype/constructor_shapes/constructor_shapes.dart). Prototype commit: `983cedc`.

The prototype compared four shapes:

- **Nullable handler list** — compatibility-preserving and idiomatic enough; omission/null means default terminal output, explicit empty means silence, and `Logger.silent()` is the readable silence spelling.
- **Constructor separation** — cleanest ideal end-state, but separating explicit wiring into another constructor breaks or migrates existing `Logger.singleLine(handlers: ...)` call sites.
- **Sentinel list** — technically possible in Dart through a `noSuchMethod` fake `List`, but too tricky and hostile for a public library.
- **Opt-out boolean** — noisy public surface with interacting parameters; Dart also rejects private named non-field parameters, so the switch cannot be hidden in the public constructor signature.

Human verdict: carry forward **constructor separation as the ideal**, with **nullable handlers as the acceptable v1.1 compatibility fallback**. The exact migration/compatibility semantics remain for [Decide zero-config constructor semantics](02-decide-zero-config-constructor-semantics.md).

Verification evidence:

- `dart analyze .scratch/zero-config-logging/prototype/constructor_shapes/constructor_shapes.dart` — no issues.
- `dart analyze .scratch/zero-config-logging/prototype/constructor_shapes/evidence/sentinel_experiment.dart` — no issues.
- `dart analyze .scratch/zero-config-logging/prototype/constructor_shapes/evidence/private_param_experiment.dart` — reproduces the expected `private_named_non_field_parameter` error.
- `dart run .scratch/zero-config-logging/prototype/constructor_shapes/evidence/const_identity_experiment.dart` — prints `true`, confirming const empty-list canonicalization.
- `dart run .scratch/zero-config-logging/prototype/constructor_shapes/constructor_shapes.dart` — all four candidates print the expected default/explicit/silent states.
