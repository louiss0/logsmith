import 'package:logsmith/logsmith_core.dart';
import 'package:riverpod/riverpod.dart';

import 'riverpod_recipe_support.dart';
import 'src/riverpod_observer_core.dart';

/// Application-owned metadata-only Riverpod lifecycle logging observer.
///
/// Install this observer explicitly in the root container or root scope:
///
/// ```dart
/// final log = TerminalLogger.singleLine(name: 'riverpod');
/// final observer = RiverpodLoggingObserver(logger: log);
/// final container = ProviderContainer(observers: [observer]);
/// // Flutter: ProviderScope(observers: [observer], child: app)
/// ```
///
/// Root-only installation is canonical because child containers and scopes
/// inherit parent observers. Do not install the same observer instance again
/// in a descendant scope; Riverpod concatenates observer lists without
/// deduplication, so a deliberate duplicate registration produces duplicate
/// callbacks for child-owned providers.
///
/// Stable categories emit by default: container create/dispose and provider
/// add/update/fail/dispose/unmount. Dispose and unmount remain distinct
/// truthful events. Normal records expose typed and phase metadata only:
///
/// - nested `riverpod` attrs with `kind`, generated `container_id` and
///   `provider_id`, provider runtime type/name when available, family presence
///   and argument runtime type, previous/new runtime types, `AsyncValue`
///   phase, mutation metadata when a mutation caused the event, and typed
///   error facts;
/// - no raw values, family arguments, mutation keys, object graphs, automatic
///   `toString()`, raw error objects/messages, or stack traces.
///
/// Tested dependency: exact `riverpod: 3.5.0`. Riverpod 2.x is unsupported
/// because observer signatures are source-incompatible.
final class RiverpodLoggingObserver extends ProviderObserver {
  /// Creates a metadata-only lifecycle observer.
  ///
  /// [logger] receives the records. [categories] selects event categories and
  /// defaults to all categories. [filter] is a synchronous pre-encoding
  /// predicate; `null` defaults to allow-all. [containerIdGenerator] and
  /// [providerIdGenerator] are injectable for deterministic tests or
  /// application correlation; defaults generate opaque best-effort-unique
  /// process-local IDs. [onError] observes contained filtering, ID,
  /// encoding, and logging failures.
  RiverpodLoggingObserver({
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
