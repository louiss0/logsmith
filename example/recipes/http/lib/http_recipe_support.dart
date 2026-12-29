/// Example-private shared HTTP client-traffic schema and policy.
///
/// Copy this file alongside the copyable HTTP recipe packages
/// (`example/recipes/http` and `example/recipes/dio`). It is not public
/// logsmith core API and it does not import any HTTP client library. Each
/// recipe adapter supplies typed client facts; this file owns the stable
/// nested `http` attr schema, the fixed outcome and severity policy, sanitized
/// URL parts, filtering and failure containment, opaque operation IDs, and the
/// debug-preview encoding seam.
///
/// The shared event policy is deliberately metadata-only. Normal records omit
/// user-info, query values, raw headers, authorization/cookie material, raw
/// error messages, arbitrary extra fields, and bodies. Debug recipes may add
/// bounded previews through an injected conservative encoder.
library;

import 'dart:math';

import 'package:logsmith/logsmith_core.dart';

/// Fixed HTTP outcome vocabulary.
enum HttpOutcome {
  /// A completed status below 400.
  success('success'),

  /// A completed status from 400 through 499.
  clientStatus('client_status'),

  /// A completed status from 500 through 599.
  serverStatus('server_status'),

  /// A transport failure without a completed status.
  transportError('transport_error'),

  /// A timeout evidenced by typed client evidence or explicit metadata.
  timeout('timeout'),

  /// A cancellation evidenced by typed client evidence or explicit metadata.
  cancelled('cancelled'),

  /// A failure that cannot be classified more precisely.
  unknown('unknown');

  const HttpOutcome(this.value);

  /// Stable snake_case attr value.
  final String value;
}

/// Broad error categories for `http.error.category`.
enum HttpErrorCategory {
  /// An HTTP status error surfaced as an exception or error object.
  status('status'),

  /// Typed timeout evidence or explicit timeout metadata.
  timeout('timeout'),

  /// Typed cancellation evidence or explicit cancellation metadata.
  cancelled('cancelled'),

  /// A transport failure such as a client exception.
  transport('transport'),

  /// A failure that cannot be classified more precisely.
  unknown('unknown');

  const HttpErrorCategory(this.value);

  /// Stable snake_case attr value.
  final String value;
}

/// Timeout type recorded for a typed Dart `TimeoutException`.
const String httpTimeoutExceptionType = 'timeout_exception';

/// Cancellation type recorded for typed abort-trigger evidence.
const String httpAbortTriggerCancellationType = 'abort_trigger';

/// Synchronous caller-supplied filtering predicate.
///
/// The predicate runs after cheap outcome/status extraction and before
/// serialization, body preview encoding, or error-message sanitization. A
/// `null` filter defaults to allow-all. Returning `false` suppresses the
/// record. Throwing suppresses the record, is contained, and is reported
/// through the optional error reporter.
typedef HttpLogFilter = bool Function(HttpLogFacts facts);

/// Optional error reporter for contained logging, filtering, serialization,
/// redaction, ID generation, and destination failures.
typedef HttpErrorReporter = void Function(Object error, StackTrace stackTrace);

/// Generates opaque operation IDs.
typedef HttpOperationIdGenerator = String Function();

/// Encodes one already materialized simple value for a debug preview.
///
/// The function should throw on encoding failure. The shared schema contains
/// that failure and drops only the optional preview detail.
typedef HttpPreviewEncoder = Object? Function(Object? value);

int _httpOperationIdCounter = 0;
final Random _httpOperationIdRandom = Random();

/// Generates an opaque best-effort-unique process-local operation ID.
///
/// IDs are not parsed by the recipes and make no global or cross-process
/// uniqueness claim. Inject a deterministic generator for tests or to align
/// with an application trace convention.
String defaultHttpOperationIdGenerator() {
  final time = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final counter = (_httpOperationIdCounter++).toRadixString(36);
  final random = _httpOperationIdRandom.nextInt(1 << 32).toRadixString(36);
  return 'op-$time-$counter-$random';
}

/// Classifies a completed HTTP status by status class.
///
/// Below 400 is [HttpOutcome.success], 400–499 is
/// [HttpOutcome.clientStatus], and 500–599 is [HttpOutcome.serverStatus].
/// Other completed codes are [HttpOutcome.unknown].
HttpOutcome httpOutcomeForStatus(int statusCode) {
  if (statusCode < 400) return HttpOutcome.success;
  if (statusCode < 500) return HttpOutcome.clientStatus;
  if (statusCode < 600) return HttpOutcome.serverStatus;
  return HttpOutcome.unknown;
}

/// Maps an HTTP outcome to the shared default record severity.
Level httpSeverityForOutcome(HttpOutcome outcome) => switch (outcome) {
  HttpOutcome.success => Level.info,
  HttpOutcome.clientStatus || HttpOutcome.cancelled => Level.warning,
  HttpOutcome.serverStatus ||
  HttpOutcome.transportError ||
  HttpOutcome.timeout ||
  HttpOutcome.unknown => Level.error,
};

/// Converts a duration to the shared `_ms` numeric form.
///
/// Whole milliseconds are emitted as integers; sub-millisecond precision is
/// preserved as a fractional millisecond number instead of being truncated to
/// a misleading zero.
num httpDurationMilliseconds(Duration duration) {
  final microseconds = duration.inMicroseconds;
  if (microseconds % 1000 == 0) return microseconds ~/ 1000;
  return microseconds / 1000;
}

/// Extracts query parameter keys only, deduplicated in first-seen order.
///
/// Query values are never returned. Malformed percent escapes fall back to the
/// raw key instead of throwing.
List<String> httpQueryKeys(Uri uri) {
  final query = uri.query;
  if (query.isEmpty) return const [];
  final keys = <String>[];
  final seen = <String>{};
  for (final part in query.split('&')) {
    if (part.isEmpty) continue;
    final separator = part.indexOf('=');
    final rawKey = separator < 0 ? part : part.substring(0, separator);
    final key = _decodeQueryKey(rawKey);
    if (seen.add(key)) keys.add(key);
  }
  return keys;
}

String _decodeQueryKey(String rawKey) {
  try {
    return Uri.decodeQueryComponent(rawKey);
  } on ArgumentError {
    return rawKey;
  } on FormatException {
    return rawKey;
  }
}

/// Extracts only the allowlisted sanitized URL parts.
///
/// Returns `scheme`, `host`, `port`, `path`, and `query_keys` when present.
/// User-info, query values, fragments, and raw URL text are never included.
Map<String, Object?> httpUrlParts(Uri uri) {
  final parts = <String, Object?>{};
  if (uri.scheme.isNotEmpty) parts['scheme'] = uri.scheme;
  if (uri.host.isNotEmpty) parts['host'] = uri.host;
  if (uri.port > 0) parts['port'] = uri.port;
  if (uri.path.isNotEmpty) parts['path'] = uri.path;
  final queryKeys = httpQueryKeys(uri);
  if (queryKeys.isNotEmpty) parts['query_keys'] = queryKeys;
  return parts;
}

/// Extracts redirect final URL parts with `final_` prefixes.
Map<String, Object?> httpFinalUrlParts(Uri uri) => {
  for (final entry in httpUrlParts(uri).entries)
    'final_${entry.key}': entry.value,
};

/// Reports a contained failure through an optional error reporter.
///
/// Reporter failures are themselves contained so reporting never escapes into
/// application or network code.
void httpReportError(
  HttpErrorReporter? onError,
  Object error,
  StackTrace stackTrace,
) {
  final reporter = onError;
  if (reporter == null) return;
  try {
    reporter(error, stackTrace);
  } catch (_) {
    // Reporting failures are contained.
  }
}

/// Explicit caller-supplied operation metadata.
///
/// Operation IDs are opaque values generated by the recipe by default. Callers
/// may override them for existing trace/request IDs. Attempt identity is
/// emitted only when a caller explicitly supplies it from a composition that
/// genuinely exposes attempts; recipes never fabricate attempt numbers.
final class HttpOperationMetadata {
  /// Creates explicit operation metadata.
  const HttpOperationMetadata({
    this.operationId,
    this.attemptId,
    this.attempt,
    this.retryDelay,
    this.timeoutType,
    this.cancellationType,
  });

  /// Caller-supplied operation ID; overrides generated IDs.
  final String? operationId;

  /// Caller-supplied opaque attempt ID when the composition exposes it.
  final String? attemptId;

  /// One-based physical attempt number when the composition exposes it.
  final int? attempt;

  /// Delay before this attempt when retry metadata is explicitly visible.
  final Duration? retryDelay;

  /// Explicit timeout evidence such as `'request'` or `'connect'`.
  final String? timeoutType;

  /// Explicit cancellation evidence such as `'user'` or `'shutdown'`.
  final String? cancellationType;

  /// Returns metadata where this object's non-null fields win over [fallback].
  HttpOperationMetadata merge(HttpOperationMetadata fallback) =>
      HttpOperationMetadata(
        operationId: operationId ?? fallback.operationId,
        attemptId: attemptId ?? fallback.attemptId,
        attempt: attempt ?? fallback.attempt,
        retryDelay: retryDelay ?? fallback.retryDelay,
        timeoutType: timeoutType ?? fallback.timeoutType,
        cancellationType: cancellationType ?? fallback.cancellationType,
      );
}

/// Cheap facts available to a synchronous filtering predicate.
///
/// The raw [uri] is available only to caller-supplied filtering code; records
/// still emit only sanitized URL parts.
final class HttpLogFacts {
  /// Creates filtering facts.
  const HttpLogFacts({
    required this.client,
    required this.method,
    required this.uri,
    required this.outcome,
    this.operationId,
    this.attemptId,
    this.attempt,
    this.status,
    this.duration,
    this.headersDuration,
    this.bodyDuration,
    this.errorType,
    this.errorCategory,
    this.timeoutType,
    this.cancellationType,
  });

  /// Stable client label.
  final String client;

  /// HTTP method.
  final String method;

  /// Request URL.
  final Uri uri;

  /// Fixed outcome vocabulary value.
  final HttpOutcome outcome;

  /// Opaque operation ID when available.
  final String? operationId;

  /// Opaque attempt ID when explicitly exposed.
  final String? attemptId;

  /// One-based attempt number when explicitly exposed.
  final int? attempt;

  /// Completed status code when available.
  final int? status;

  /// Total observed duration when timing was available.
  final Duration? duration;

  /// Time to headers or failure when observable.
  final Duration? headersDuration;

  /// Time to terminal body completion, error, or cancellation when observable.
  final Duration? bodyDuration;

  /// Runtime error type name when an error was observed.
  final String? errorType;

  /// Broad error category when an error was observed.
  final HttpErrorCategory? errorCategory;

  /// Timeout evidence when present.
  final String? timeoutType;

  /// Cancellation evidence when present.
  final String? cancellationType;
}

/// Already materialized body metadata for `http.request` or `http.response`.
///
/// Normal records serialize only presence, type, content type, and declared
/// content length. [debugPreviewValue] is called only by debug recipes after
/// filtering passes and only when a preview encoder is configured.
final class HttpBodyMetadata {
  /// Creates body metadata.
  const HttpBodyMetadata({
    this.present,
    this.type,
    this.contentType,
    this.contentLength,
    this.debugPreviewValue,
  });

  /// Whether a body is present when known; omitted when unknown.
  final bool? present;

  /// Stable body representation such as `'bytes'`, `'stream'`, or `'multipart'`.
  final String? type;

  /// Allowlisted declared content type when available.
  final String? contentType;

  /// Declared or calculated content length when available.
  final int? contentLength;

  /// Lazy already materialized simple value for debug previews.
  final Object? Function()? debugPreviewValue;

  /// Serializes this body metadata for the shared schema.
  Map<String, Object?> toAttrs({
    required bool includeDebugDetail,
    HttpPreviewEncoder? previewEncoder,
    HttpErrorReporter? onError,
  }) {
    final attrs = <String, Object?>{};
    if (present != null) attrs['body_present'] = present;
    if (type != null) attrs['body_type'] = type;
    if (contentType != null) attrs['content_type'] = contentType;
    if (contentLength != null) attrs['content_length'] = contentLength;
    if (includeDebugDetail &&
        previewEncoder != null &&
        debugPreviewValue != null) {
      try {
        final value = debugPreviewValue!();
        if (value != null) {
          final encoded = previewEncoder(value);
          if (encoded != null) attrs['body_preview'] = encoded;
        }
      } catch (error, stackTrace) {
        httpReportError(onError, error, stackTrace);
      }
    }
    return attrs;
  }
}

/// Typed error facts for `http.error`.
///
/// Normal records serialize only stable type/category/timeout/cancellation
/// facts. [debugMessagePreviewValue] must already be caller-sanitized; the
/// recipe bounds it with the shared encoder and never blindly copies raw
/// exception messages.
final class HttpErrorFacts {
  /// Creates error facts.
  const HttpErrorFacts({
    this.type,
    this.category,
    this.timeoutType,
    this.cancellationType,
    this.debugMessagePreviewValue,
  });

  /// Runtime error type name.
  final String? type;

  /// Broad error category.
  final HttpErrorCategory? category;

  /// Timeout evidence when present.
  final String? timeoutType;

  /// Cancellation evidence when present.
  final String? cancellationType;

  /// Lazy caller-sanitized error message preview for debug recipes.
  final Object? Function()? debugMessagePreviewValue;

  /// Serializes these error facts for the shared schema.
  Map<String, Object?> toAttrs({
    required bool includeDebugDetail,
    HttpPreviewEncoder? previewEncoder,
    HttpErrorReporter? onError,
  }) {
    final attrs = <String, Object?>{};
    if (type != null) attrs['type'] = type;
    if (category != null) attrs['category'] = category!.value;
    if (timeoutType != null) attrs['timeout_type'] = timeoutType;
    if (cancellationType != null) {
      attrs['cancellation_type'] = cancellationType;
    }
    if (includeDebugDetail &&
        previewEncoder != null &&
        debugMessagePreviewValue != null) {
      try {
        final value = debugMessagePreviewValue!();
        if (value != null) {
          final encoded = previewEncoder(value);
          if (encoded != null) attrs['message_preview'] = encoded;
        }
      } catch (error, stackTrace) {
        httpReportError(onError, error, stackTrace);
      }
    }
    return attrs;
  }
}

/// Shared, client-agnostic facts for one terminal HTTP operation summary.
final class HttpOperationSummary {
  /// Creates a terminal operation summary.
  const HttpOperationSummary({
    required this.client,
    required this.method,
    required this.uri,
    required this.outcome,
    this.operationId,
    this.attemptId,
    this.attempt,
    this.status,
    this.duration,
    this.headersDuration,
    this.bodyDuration,
    this.request,
    this.response,
    this.retryDelay,
    this.redirectCount,
    this.finalUri,
    this.error,
  });

  /// Stable client label such as `'http'` or `'dio'`.
  final String client;

  /// Opaque operation ID when available.
  final String? operationId;

  /// Opaque attempt ID when the composition exposes it.
  final String? attemptId;

  /// One-based physical attempt number when the composition exposes it.
  final int? attempt;

  /// HTTP method.
  final String method;

  /// Request URL; only sanitized parts are serialized.
  final Uri uri;

  /// Fixed outcome vocabulary value.
  final HttpOutcome outcome;

  /// Completed status code when available.
  final int? status;

  /// Total observed duration when timing was available.
  final Duration? duration;

  /// Time to response headers or failure when observable.
  final Duration? headersDuration;

  /// Time to terminal body completion, error, or cancellation when observable.
  final Duration? bodyDuration;

  /// Request body metadata when available.
  final HttpBodyMetadata? request;

  /// Response body metadata when available.
  final HttpBodyMetadata? response;

  /// Delay before a retried attempt when explicitly visible.
  final Duration? retryDelay;

  /// Redirect hop count when the client exposes it.
  final int? redirectCount;

  /// Final URL after redirects when the client exposes it.
  final Uri? finalUri;

  /// Typed error facts when an error was observed.
  final HttpErrorFacts? error;

  /// Creates the cheap filtering facts for this summary.
  HttpLogFacts toFacts() => HttpLogFacts(
    client: client,
    method: method,
    uri: uri,
    outcome: outcome,
    operationId: operationId,
    attemptId: attemptId,
    attempt: attempt,
    status: status,
    duration: duration,
    headersDuration: headersDuration,
    bodyDuration: bodyDuration,
    errorType: error?.type,
    errorCategory: error?.category,
    timeoutType: error?.timeoutType,
    cancellationType: error?.cancellationType,
  );

  /// Builds the shared nested `http` attr object.
  Map<String, Object?> toAttrs({
    required bool includeDebugDetail,
    HttpPreviewEncoder? previewEncoder,
    HttpErrorReporter? onError,
  }) {
    final http = <String, Object?>{
      'client': client,
      if (operationId != null) 'operation_id': operationId,
      if (attemptId != null) 'attempt_id': attemptId,
      if (attempt != null) 'attempt': attempt,
      'method': method,
      ...httpUrlParts(uri),
      if (status != null) 'status': status,
      'outcome': outcome.value,
      if (duration != null) 'duration_ms': httpDurationMilliseconds(duration!),
      if (headersDuration != null)
        'headers_ms': httpDurationMilliseconds(headersDuration!),
      if (bodyDuration != null)
        'body_ms': httpDurationMilliseconds(bodyDuration!),
    };

    final requestMetadata = request;
    if (requestMetadata != null) {
      final attrs = requestMetadata.toAttrs(
        includeDebugDetail: includeDebugDetail,
        previewEncoder: previewEncoder,
        onError: onError,
      );
      if (attrs.isNotEmpty) http['request'] = attrs;
    }

    final responseMetadata = response;
    if (responseMetadata != null) {
      final attrs = responseMetadata.toAttrs(
        includeDebugDetail: includeDebugDetail,
        previewEncoder: previewEncoder,
        onError: onError,
      );
      if (attrs.isNotEmpty) http['response'] = attrs;
    }

    final retry = <String, Object?>{};
    if (attempt != null && attempt! > 1) retry['attempt'] = attempt;
    if (retryDelay != null) {
      retry['delay_ms'] = httpDurationMilliseconds(retryDelay!);
    }
    if (retry.isNotEmpty) http['retry'] = retry;

    final redirect = <String, Object?>{};
    final hasRedirect =
        (redirectCount != null && redirectCount! > 0) ||
        (finalUri != null && finalUri != uri);
    if (hasRedirect) {
      if (redirectCount != null) redirect['count'] = redirectCount;
      if (finalUri != null) redirect.addAll(httpFinalUrlParts(finalUri!));
      http['redirect'] = redirect;
    }

    final errorFacts = error;
    if (errorFacts != null) {
      final attrs = errorFacts.toAttrs(
        includeDebugDetail: includeDebugDetail,
        previewEncoder: previewEncoder,
        onError: onError,
      );
      if (attrs.isNotEmpty) http['error'] = attrs;
    }

    return <String, Object?>{'http': http};
  }
}

/// Emits compact terminal HTTP summaries with shared filtering and containment.
final class HttpRecordEmitter {
  /// Creates an emitter over [logger].
  const HttpRecordEmitter({
    required this.logger,
    this.filter,
    this.onError,
    this.debug = false,
    this.previewEncoder,
    this.message = defaultMessage,
  });

  /// Default fixed low-cardinality record message.
  static const String defaultMessage = 'http request';

  /// Destination logger.
  final Logger logger;

  /// Optional synchronous filtering predicate; `null` means allow-all.
  final HttpLogFilter? filter;

  /// Optional contained error reporter.
  final HttpErrorReporter? onError;

  /// Whether debug preview detail is enabled.
  final bool debug;

  /// Encoder for already materialized debug preview values.
  final HttpPreviewEncoder? previewEncoder;

  /// Fixed record message.
  final String message;

  /// Emits one terminal summary, containing every failure.
  void emit(HttpOperationSummary summary) {
    try {
      final predicate = filter;
      if (predicate != null) {
        final allowed = predicate(summary.toFacts());
        if (!allowed) return;
      }
      final attrs = summary.toAttrs(
        includeDebugDetail: debug,
        previewEncoder: previewEncoder,
        onError: onError,
      );
      logger.log(
        httpSeverityForOutcome(summary.outcome),
        message,
        attrs: attrs,
      );
    } catch (error, stackTrace) {
      httpReportError(onError, error, stackTrace);
    }
  }
}
