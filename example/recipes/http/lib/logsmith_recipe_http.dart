/// Compile-checked `package:http` integration recipes for logsmith.
///
/// This is an example-private copyable recipe package, not a published
/// integration package or core logsmith API. The normal [LoggingHttpClient] is
/// metadata-only; [DebugLoggingHttpClient] adds bounded previews for already
/// materialized simple request bodies and caller-sanitized error messages.
library;

export 'debug_logging_http_client.dart';
export 'http_recipe_support.dart';
export 'logging_http_client.dart';
