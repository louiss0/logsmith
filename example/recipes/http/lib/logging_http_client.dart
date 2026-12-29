import 'package:http/http.dart' as http;
import 'package:logsmith/logsmith_core.dart';

import 'http_recipe_support.dart';
import 'src/http_client_core.dart';

/// Passive metadata-only HTTP client-traffic logging wrapper for `package:http`.
///
/// Compose this wrapper explicitly around an application-supplied [http.Client]
/// and use the wrapper as the application client:
///
/// ```dart
/// final client = LoggingHttpClient(
///   http.Client(),
///   logger: log,
///   clientName: 'orders-api',
/// );
/// final response = await client.get(Uri.parse('https://api.example.com/items'));
/// client.close();
/// ```
///
/// The wrapper observes one compact terminal summary per logical operation. It
/// emits no start/headers/body/finished lifecycle records, never mutates the
/// request or response, never reads request or response body streams, and
/// delegates [close] to the application-supplied client.
///
/// Normal records are metadata-only: they omit user-info, query values, raw
/// headers, authorization/cookie material, raw error messages, and bodies.
/// Use `DebugLoggingHttpClient` when bounded previews of already materialized
/// simple bodies are required.
///
/// A terminal summary is emitted when the response body stream completes,
/// errors, or is cancelled, or immediately when `send` fails before headers.
/// An unconsumed response body produces no terminal record because the recipe
/// has no hidden finalization or in-flight warning machinery.
class LoggingHttpClient extends HttpLoggingClientBase {
  /// Creates a passive metadata-only logging wrapper around [inner].
  ///
  /// [logger] receives compact terminal summaries. [clientName] is the stable
  /// `http.client` label (default `'http'`). [metadataResolver] supplies
  /// explicit caller metadata such as an existing trace/request ID for
  /// inherited convenience methods; `sendWithMetadata` supplies it per call
  /// and wins over the resolver. [operationIdGenerator] is injectable for
  /// deterministic tests; the default generates opaque process-local values.
  /// [filter] is a synchronous predicate evaluated before serialization and
  /// defaults to allow-all. [onError] observes contained recipe failures.
  /// [timeSource] measures monotonic phases and defaults to
  /// [SystemTimeSource].
  LoggingHttpClient(
    http.Client inner, {
    required Logger logger,
    String clientName = 'http',
    HttpOperationMetadata? Function(http.BaseRequest request)? metadataResolver,
    HttpOperationIdGenerator? operationIdGenerator,
    HttpLogFilter? filter,
    HttpErrorReporter? onError,
    TimeSource? timeSource,
  }) : super(
         inner,
         HttpLoggingClientConfig(
           logger: logger,
           clientName: clientName,
           metadataResolver: metadataResolver,
           operationIdGenerator: operationIdGenerator,
           filter: filter,
           onError: onError,
           timeSource: timeSource,
         ),
       );
}
