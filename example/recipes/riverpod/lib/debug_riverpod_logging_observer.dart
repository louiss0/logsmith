import 'package:logsmith/logsmith_core.dart';
import 'package:riverpod/riverpod.dart';

import 'debug_payload_encoder.dart';
import 'riverpod_recipe_support.dart';
import 'src/riverpod_observer_core.dart';

/// Application-owned debug Riverpod lifecycle logging observer.
///
/// This is the separate debug variant of `RiverpodLoggingObserver`. It uses
/// the same stable categories, schema, severity mapping, category mask, and
/// synchronous predicate, and additionally:
///
/// - encodes callback-carried values with the shared conservative
///   [DebugPayloadEncoder]: provider add values (`value_preview`), update
///   previous/new values (`previous_preview`/`new_preview`), and mutation
///   results (`result_preview`) where applicable;
/// - handles `AsyncValue` phase-aware: loading carries no payload, data
///   recursively encodes the inner value, and error carries typed facts plus
///   an optional caller-sanitized bounded `*_async_message_preview`;
/// - passes original framework-supplied stack traces only through
///   `Logger.log(stackTrace:)` for `providerDidFail` (and mutation error in
///   the experimental variant), leaving `Logger.log(error:)` empty;
/// - includes `riverpod.error.message_preview` only when the caller supplies
///   an explicit [RiverpodErrorMessageSanitizer]. Without a sanitizer, no
///   error message preview is emitted.
///
/// Install it explicitly in the root container or root scope, exactly like
/// `RiverpodLoggingObserver`. Child scopes inherit observers; do not install
/// the same observer instance again in a descendant scope.
///
/// Applications remain responsible for deciding whether debug output is
/// appropriate for their threat model. Tested dependency: exact
/// `riverpod: 3.5.0`.
final class DebugRiverpodLoggingObserver extends ProviderObserver {
  /// Creates a debug lifecycle observer.
  ///
  /// [encoder] bounds and redacts callback-carried values and defaults to the
  /// shared conservative encoder. [errorMessageSanitizer] is strictly opt-in;
  /// when omitted, error message previews are absent. All other parameters
  /// match `RiverpodLoggingObserver`.
  DebugRiverpodLoggingObserver({
    required Logger logger,
    RiverpodCategoryMask categories = const RiverpodCategoryMask.all(),
    RiverpodLogFilter? filter,
    RiverpodIdGenerator? containerIdGenerator,
    RiverpodIdGenerator? providerIdGenerator,
    RiverpodErrorReporter? onError,
    DebugPayloadEncoder encoder = const DebugPayloadEncoder(),
    RiverpodErrorMessageSanitizer? errorMessageSanitizer,
  }) : _core = RiverpodObserverCore(
         logger: logger,
         categories: categories,
         filter: filter,
         containerIdGenerator: containerIdGenerator,
         providerIdGenerator: providerIdGenerator,
         onError: onError,
         debug: true,
         encoder: encoder,
         errorMessageSanitizer: errorMessageSanitizer,
       );

  final RiverpodObserverCore _core;

  @override
  void didCreateProviderContainer(ProviderContainer container) =>
      _core.containerCreated(container);

  @override
  void didDisposeProviderContainer(ProviderContainer container) =>
      _core.containerDisposed(container);

  @override
  void didAddProvider(ProviderObserverContext context, Object? value) =>
      _core.providerAdded(context, value);

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) => _core.providerUpdated(context, previousValue, newValue);

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) => _core.providerFailed(context, error, stackTrace);

  @override
  void didDisposeProvider(ProviderObserverContext context) =>
      _core.providerDisposed(context);

  @override
  void didUnmountProvider(ProviderObserverContext context) =>
      _core.providerUnmounted(context);
}
