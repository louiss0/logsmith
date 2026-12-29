/// Compile-checked Riverpod integration recipes for logsmith.
///
/// This is an example-private copyable recipe package, not a published
/// integration package or core logsmith API. [RiverpodLoggingObserver] is the
/// normal metadata-only observer; [DebugRiverpodLoggingObserver] adds bounded
/// previews for callback-carried values and caller-sanitized error messages.
///
/// The experimental mutation variant is intentionally not exported here. It
/// lives in `experimental_mutation_logging_observer.dart` and requires the
/// explicit `package:riverpod/experimental/mutation.dart` import because
/// Riverpod mutation APIs may break without a major version bump.
///
/// Tested dependency: exact `riverpod: 3.5.0`. Riverpod 2.x is unsupported
/// because observer signatures are source-incompatible.
library;

export 'debug_payload_encoder.dart';
export 'debug_riverpod_logging_observer.dart';
export 'riverpod_logging_observer.dart';
export 'riverpod_recipe_support.dart';
