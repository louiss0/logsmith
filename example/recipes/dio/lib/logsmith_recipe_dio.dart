/// Compile-checked Dio integration recipes for logsmith.
///
/// This is an example-private copyable recipe package, not a published
/// integration package or core logsmith API. The normal
/// [LoggingDioInterceptor] is metadata-only; [DebugLoggingDioInterceptor] adds
/// bounded previews for already materialized simple request and response data
/// and caller-sanitized error messages.
library;

export 'debug_logging_dio_interceptor.dart';
export 'http_recipe_support.dart';
export 'logging_dio_interceptor.dart';
export 'src/dio_interceptor_core.dart'
    show DioErrorMessageSanitizer, DioHttpOperationControl, dioHttpExtraKey;
