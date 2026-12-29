import 'package:logsmith/logsmith_core.dart';

import 'http_recipe_support.dart';
import 'src/dio_interceptor_core.dart';

/// Passive metadata-only HTTP client-traffic logging interceptor for Dio.
///
/// Add this ordinary concurrent interceptor to an application-owned `Dio`
/// instance after interceptors that shape the effective request (mutation,
/// authentication) and before retry or recovery interceptors:
///
/// ```dart
/// final dio = Dio();
/// dio.interceptors.addAll([
///   AuthInterceptor(),
///   LoggingDioInterceptor(logger: log, clientName: 'orders-api'),
///   RetryInterceptor(dio),
/// ]);
/// ```
///
/// The interceptor is passive: `onRequest` snapshots state but emits no start
/// record, and `onResponse` or `onError` emits one compact terminal summary.
/// It never mutates network behavior, headers, bodies, options, or progress
/// callbacks; the only deliberate metadata mutation is the reserved
/// [dioHttpExtraKey] control object in `RequestOptions.extra`. It never
/// consumes streams, `FormData`, multipart data, or live `ResponseBody`
/// objects, and it calls `handler.next(originalObject)` exactly once for every
/// hook.
///
/// Canonical placement observes effective pre-recovery traffic. A recovery
/// interceptor placed after this one can turn an error into an application
/// success; the recipe then records the pre-recovery error and cannot also
/// represent the post-recovery application result. No placement can represent
/// both meanings at once.
///
/// Normal records are metadata-only and use the shared nested `http` schema:
/// no user-info, query values, raw headers, authorization/cookie material,
/// arbitrary `extra` fields, raw error messages, cancellation reasons, or
/// bodies. Use [DebugLoggingDioInterceptor] when bounded previews of already
/// materialized simple bodies or caller-sanitized error message previews are
/// required.
class LoggingDioInterceptor extends DioLoggingInterceptorBase {
  /// Creates a passive metadata-only logging interceptor.
  ///
  /// [logger] receives compact terminal summaries. [clientName] is the stable
  /// `http.client` label (default `'dio'`). [operationIdGenerator] is
  /// injectable for deterministic tests; the default generates opaque
  /// best-effort-unique process-local values. Caller-supplied operation IDs in
  /// [DioHttpOperationControl] win over generated IDs. [filter] is a
  /// synchronous predicate evaluated before serialization or preview work and
  /// defaults to allow-all. [onError] observes contained recipe failures.
  /// [timeSource] measures monotonic duration and defaults to
  /// [SystemTimeSource]. [message] is the fixed record message.
  LoggingDioInterceptor({
    required Logger logger,
    String clientName = 'dio',
    HttpOperationIdGenerator? operationIdGenerator,
    HttpLogFilter? filter,
    HttpErrorReporter? onError,
    TimeSource? timeSource,
    String message = HttpRecordEmitter.defaultMessage,
  }) : super(
         DioLoggingInterceptorConfig(
           logger: logger,
           clientName: clientName,
           operationIdGenerator: operationIdGenerator,
           filter: filter,
           onError: onError,
           timeSource: timeSource,
           message: message,
         ),
       );
}
