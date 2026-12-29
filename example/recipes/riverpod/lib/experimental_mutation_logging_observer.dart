import 'package:logsmith/logsmith_core.dart';
import 'package:riverpod/experimental/mutation.dart';
import 'package:riverpod/riverpod.dart';

import 'riverpod_recipe_support.dart';
import 'src/riverpod_observer_core.dart';

/// EXPERIMENTAL: Riverpod mutation lifecycle logging observer.
///
/// **Risk warning:** Riverpod documents mutations as experimental and warns
/// that the mutation API may change in a breaking way without a major version
/// bump. This variant imports `package:riverpod/experimental/mutation.dart`
/// and is intentionally not exported from the main recipe barrel. Pin
/// `riverpod: 3.5.0` (the tested version) and expect to copy/edit this file
/// when Riverpod changes the experimental surface.
///
/// This is a separate typed-normal variant. It emits typed metadata-only
/// mutation lifecycle records for start, success, error, and reset:
///
/// - mutation start/success/reset use `debug`; mutation error uses `error`;
/// - `riverpod.mutation` carries a string `label` when present (non-string
///   labels are `label_type` only) and `key_type` only, never raw key data;
/// - mutation success carries typed `result_type` (and phase metadata when
///   the result is an `AsyncValue`);
/// - mutation error carries typed `riverpod.error` facts only;
/// - `container_id` and `provider_id` identify the container and Riverpod's
///   synthetic mutation provider for correlation. Provider type/name/family
///   metadata are omitted because mutations run through an internal synthetic
///   provider, not an application provider.
///
/// Normal records expose no raw values, raw mutation keys, raw error objects,
/// raw messages, `toString()` output, or stack traces. There is no separate
/// compile-checked mutation-debug variant; copy the shared conservative
/// encoder into this file if debug previews are required.
///
/// Install explicitly in the root container or root scope. Child scopes
/// inherit observers; do not install the same observer instance again in a
/// descendant scope. To also log provider/container lifecycle events, install
/// `RiverpodLoggingObserver` (or `DebugRiverpodLoggingObserver`) alongside
/// this observer; it ignores mutation-only categories and records mutation
/// metadata on provider events caused by a mutation.
final class ExperimentalMutationLoggingObserver extends ProviderObserver {
  /// Creates an experimental typed-normal mutation lifecycle observer.
  ///
  /// [logger] receives the records. [categories] selects categories and
  /// defaults to all categories; stable-only masks simply emit no mutation
  /// records. [filter] is a synchronous pre-encoding predicate; `null`
  /// defaults to allow-all. [containerIdGenerator] and [providerIdGenerator]
  /// are injectable for deterministic tests or application correlation.
  /// [onError] observes contained filtering, ID, and logging failures.
  ExperimentalMutationLoggingObserver({
    required Logger logger,
    RiverpodCategoryMask categories = const RiverpodCategoryMask.all(),
    RiverpodLogFilter? filter,
    RiverpodIdGenerator? containerIdGenerator,
    RiverpodIdGenerator? providerIdGenerator,
    RiverpodErrorReporter? onError,
  }) : _core = RiverpodObserverCore(
         logger: logger,
         categories: categories,
         filter: filter,
         containerIdGenerator: containerIdGenerator,
         providerIdGenerator: providerIdGenerator,
         onError: onError,
       );

  final RiverpodObserverCore _core;

  @override
  void mutationStart(
    ProviderObserverContext context,
    Mutation<Object?> mutation,
  ) {
    try {
      _core.mutationEvent(
        category: RiverpodLogCategory.mutationStart,
        context: context,
        label: mutation.label,
        key: mutation.key,
      );
    } catch (error, stackTrace) {
      _core.reportError(error, stackTrace);
    }
  }

  @override
  void mutationSuccess(
    ProviderObserverContext context,
    Mutation<Object?> mutation,
    Object? result,
  ) {
    try {
      _core.mutationEvent(
        category: RiverpodLogCategory.mutationSuccess,
        context: context,
        label: mutation.label,
        key: mutation.key,
        result: result,
      );
    } catch (error, stackTrace) {
      _core.reportError(error, stackTrace);
    }
  }

  @override
  void mutationError(
    ProviderObserverContext context,
    Mutation<Object?> mutation,
    Object error,
    StackTrace stackTrace,
  ) {
    try {
      _core.mutationEvent(
        category: RiverpodLogCategory.mutationError,
        context: context,
        label: mutation.label,
        key: mutation.key,
        error: error,
        stackTrace: stackTrace,
      );
    } catch (failure, failureStack) {
      _core.reportError(failure, failureStack);
    }
  }

  @override
  void mutationReset(
    ProviderObserverContext context,
    Mutation<Object?> mutation,
  ) {
    try {
      _core.mutationEvent(
        category: RiverpodLogCategory.mutationReset,
        context: context,
        label: mutation.label,
        key: mutation.key,
      );
    } catch (error, stackTrace) {
      _core.reportError(error, stackTrace);
    }
  }
}
