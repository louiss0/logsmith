import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:logsmith/logsmith_core.dart';

import '../http_recipe_support.dart';

/// Reserved namespaced key for the Dio recipe's operation control object.
///
/// The recipe stores a [DioHttpOperationControl] under this key in
/// `RequestOptions.extra`. It is the only deliberate metadata mutation the
/// recipe performs. `RequestOptions.copyWith` copies `extra` into a new map,
/// so the control normally propagates to response and error hooks. Reusing or
/// copying options shares this control state. Applications should not use this
/// reserved key for other purposes and should treat it as user-visible
/// metadata; arbitrary `extra` values are never logged.
const String dioHttpExtraKey = 'logsmith.dio.http';

/// Operation control state carried in `RequestOptions.extra`.
///
/// Callers may pre-populate `options.extra[dioHttpExtraKey]` with a control
/// object to supply an operation ID or explicit attempt, retry, timeout, or
/// cancellation metadata. Caller-supplied operation IDs win over generated
/// IDs. The recipe adds the opaque monotonic [startedAt] observation state and
/// writes the resolved control back into the reserved key.
///
/// Attempt metadata is never inferred. `attempt`, `attemptId`, and
/// `retryDelay` appear in records only when a caller deliberately supplies
/// them from a composition that genuinely exposes attempts.
final class DioHttpOperationControl {
  /// Creates caller-supplied operation control metadata.
  const DioHttpOperationControl({
    this.operationId,
    this.attemptId,
    this.attempt,
    this.retryDelay,
    this.timeoutType,
    this.cancellationType,
    this.startedAt,
  }) : _snapshot = null;

  /// Creates a control object from shared [HttpOperationMetadata].
  DioHttpOperationControl.fromMetadata(
    HttpOperationMetadata metadata, {
    Duration? startedAt,
  }) : this(
         operationId: metadata.operationId,
         attemptId: metadata.attemptId,
         attempt: metadata.attempt,
         retryDelay: metadata.retryDelay,
         timeoutType: metadata.timeoutType,
         cancellationType: metadata.cancellationType,
         startedAt: startedAt,
       );

  const DioHttpOperationControl._({
    required this.operationId,
    required this.attemptId,
    required this.attempt,
    required this.retryDelay,
    required this.timeoutType,
    required this.cancellationType,
    required this.startedAt,
    required _DioRequestSnapshot? snapshot,
  }) : _snapshot = snapshot;

  /// Opaque operation ID. Caller-supplied IDs win over generated IDs.
  final String? operationId;

  /// Opaque attempt ID when a caller explicitly supplies it.
  final String? attemptId;

  /// One-based physical attempt number when a caller explicitly supplies it.
  final int? attempt;

  /// Delay before this attempt when retry metadata is explicitly visible.
  final Duration? retryDelay;

  /// Explicit timeout evidence such as `'connect'` or `'request'`.
  final String? timeoutType;

  /// Explicit cancellation evidence such as `'user'` or `'shutdown'`.
  final String? cancellationType;

  /// Opaque monotonic start state captured at passive `onRequest` observation.
  ///
  /// The value comes from the configured logsmith `TimeSource`. It is opaque
  /// state used only to compute `duration_ms`; callers should not interpret it
  /// as wall-clock time.
  final Duration? startedAt;

  final _DioRequestSnapshot? _snapshot;

  /// Returns the shared caller-facing metadata carried by this control.
  HttpOperationMetadata get metadata => HttpOperationMetadata(
    operationId: operationId,
    attemptId: attemptId,
    attempt: attempt,
    retryDelay: retryDelay,
    timeoutType: timeoutType,
    cancellationType: cancellationType,
  );

  DioHttpOperationControl _withSnapshot(_DioRequestSnapshot snapshot) =>
      DioHttpOperationControl._(
        operationId: operationId,
        attemptId: attemptId,
        attempt: attempt,
        retryDelay: retryDelay,
        timeoutType: timeoutType,
        cancellationType: cancellationType,
        startedAt: startedAt,
        snapshot: snapshot,
      );
}

/// Builds an already materialized simple value for a debug body preview.
///
/// Called only after synchronous filtering passes and only by the debug
/// variant. Implementations must never read request or response streams,
/// `FormData`, multipart data, or a live `ResponseBody`.
typedef DioBodyPreviewBuilder = Object? Function(
  Object? data,
  String? contentType,
);

/// Produces a caller-sanitized error message preview for the debug variant.
///
/// The recipe never copies raw `DioException.message`, raw cancellation
/// reasons, or raw exception objects automatically. When supplied, the
/// returned value is bounded by the shared debug encoder.
typedef DioErrorMessageSanitizer = String? Function(
  DioException error,
  StackTrace stackTrace,
);

/// Internal configuration shared by the normal and debug Dio recipes.
final class DioLoggingInterceptorConfig {
  /// Creates interceptor configuration.
  const DioLoggingInterceptorConfig({
    required this.logger,
    this.clientName = 'dio',
    this.operationIdGenerator,
    this.filter,
    this.onError,
    this.timeSource,
    this.message = HttpRecordEmitter.defaultMessage,
    this.debug = false,
    this.previewEncoder,
    this.requestPreviewBuilder,
    this.responsePreviewBuilder,
    this.errorMessageSanitizer,
  });

  final Logger logger;
  final String clientName;
  final HttpOperationIdGenerator? operationIdGenerator;
  final HttpLogFilter? filter;
  final HttpErrorReporter? onError;
  final TimeSource? timeSource;
  final String message;
  final bool debug;
  final HttpPreviewEncoder? previewEncoder;
  final DioBodyPreviewBuilder? requestPreviewBuilder;
  final DioBodyPreviewBuilder? responsePreviewBuilder;
  final DioErrorMessageSanitizer? errorMessageSanitizer;
}

/// Shared passive ordinary `Interceptor` mechanics for the Dio recipes.
///
/// This base is not exported from the recipe barrel. It is an ordinary
/// concurrent Dio interceptor: it snapshots mutable data synchronously at the
/// hook, performs filtering, redaction, and logging synchronously, never
/// alters traffic besides the reserved `extra` control object, and calls
/// `handler.next(originalObject)` exactly once for every hook.
abstract class DioLoggingInterceptorBase extends Interceptor {
  /// Creates a passive logging interceptor over [config].
  DioLoggingInterceptorBase(DioLoggingInterceptorConfig config)
    : _config = config,
      _timeSource = config.timeSource ?? SystemTimeSource(),
      _emitter = HttpRecordEmitter(
        logger: config.logger,
        filter: config.filter,
        onError: config.onError,
        debug: config.debug,
        previewEncoder: config.previewEncoder,
        message: config.message,
      );

  final DioLoggingInterceptorConfig _config;
  final TimeSource _timeSource;
  final HttpRecordEmitter _emitter;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    try {
      _captureRequest(options);
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    try {
      _emitResponse(response);
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    try {
      _emitError(err);
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    handler.next(err);
  }

  void _captureRequest(RequestOptions options) {
    final existing = _readControl(options);
    final snapshot = _snapshotRequest(options);
    if (existing != null && existing.startedAt != null) {
      // Copying or reusing options shares the control state, including the
      // operation ID and monotonic start state. Refresh only the passive
      // request snapshot for this pass.
      _writeControl(options, existing._withSnapshot(snapshot));
      return;
    }
    final operationId = _resolveOperationId(existing);
    final startedAt = _readNow();
    final resolved = DioHttpOperationControl._(
      operationId: operationId,
      attemptId: existing?.attemptId,
      attempt: existing?.attempt,
      retryDelay: existing?.retryDelay,
      timeoutType: existing?.timeoutType,
      cancellationType: existing?.cancellationType,
      startedAt: startedAt,
      snapshot: snapshot,
    );
    _writeControl(options, resolved);
  }

  DioHttpOperationControl? _readControl(RequestOptions options) {
    try {
      final value = options.extra[dioHttpExtraKey];
      if (value is DioHttpOperationControl) return value;
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    return null;
  }

  void _writeControl(RequestOptions options, DioHttpOperationControl control) {
    try {
      options.extra[dioHttpExtraKey] = control;
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
  }

  String? _resolveOperationId(DioHttpOperationControl? existing) {
    final supplied = existing?.operationId;
    if (supplied != null && supplied.isNotEmpty) return supplied;
    final generator =
        _config.operationIdGenerator ?? defaultHttpOperationIdGenerator;
    try {
      return generator();
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
      return null;
    }
  }

  _DioRequestSnapshot _snapshotRequest(RequestOptions options) {
    var method = '';
    var uri = Uri();
    String? contentType;
    int? contentLength;
    bool? bodyPresent;
    String? bodyType;
    Object? previewData;

    try {
      method = options.method;
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    try {
      uri = options.uri;
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }

    Object? data;
    try {
      data = options.data;
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }

    try {
      contentType = _requestContentType(options);
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    try {
      contentLength = _requestContentLength(options, data);
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    try {
      bodyPresent = _bodyPresent(data);
      bodyType = bodyPresent ? _bodyType(data) : null;
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    try {
      if (_isPreviewable(data)) previewData = data;
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }

    return _DioRequestSnapshot(
      method: method,
      uri: uri,
      contentType: contentType,
      contentLength: contentLength,
      bodyPresent: bodyPresent,
      bodyType: bodyType,
      previewData: previewData,
    );
  }

  void _emitResponse(Response response) {
    final options = response.requestOptions;
    final control = _readControl(options);
    final snapshot = control?._snapshot ?? _snapshotRequest(options);
    final int? status;
    try {
      status = response.statusCode;
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
      return;
    }
    final outcome = status == null
        ? HttpOutcome.unknown
        : httpOutcomeForStatus(status);
    final summary = HttpOperationSummary(
      client: _config.clientName,
      operationId: control?.operationId,
      attemptId: control?.attemptId,
      attempt: control?.attempt,
      method: snapshot.method,
      uri: snapshot.uri,
      outcome: outcome,
      status: status,
      duration: _elapsed(control?.startedAt),
      request: _requestBodyMetadata(snapshot),
      response: _responseBodyMetadata(response),
      retryDelay: control?.retryDelay,
      redirectCount: _redirectCount(response),
      finalUri: _finalUri(response),
    );
    _emit(summary);
  }

  void _emitError(DioException err) {
    final options = err.requestOptions;
    DioHttpOperationControl? control = _readControl(options);
    final response = err.response;
    if (control == null && response != null) {
      control = _readControl(response.requestOptions);
    }
    final snapshot = control?._snapshot ?? _snapshotRequest(options);
    final metadata = control?.metadata ?? const HttpOperationMetadata();
    final int? status;
    try {
      status = response?.statusCode;
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
      return;
    }
    final evidence = _classifyError(err, status, metadata);
    final sanitizer = _config.errorMessageSanitizer;
    final errorFacts = HttpErrorFacts(
      type: err.type.name,
      category: evidence.category,
      timeoutType: evidence.timeoutType,
      cancellationType: evidence.cancellationType,
      debugMessagePreviewValue: _config.debug && sanitizer != null
          ? () => sanitizer(err, err.stackTrace)
          : null,
    );
    final summary = HttpOperationSummary(
      client: _config.clientName,
      operationId: control?.operationId,
      attemptId: control?.attemptId,
      attempt: control?.attempt,
      method: snapshot.method,
      uri: snapshot.uri,
      outcome: evidence.outcome,
      status: status,
      duration: _elapsed(control?.startedAt),
      request: _requestBodyMetadata(snapshot),
      response: response == null ? null : _responseBodyMetadata(response),
      retryDelay: control?.retryDelay,
      redirectCount: response == null ? null : _redirectCount(response),
      finalUri: response == null ? null : _finalUri(response),
      error: errorFacts,
    );
    _emit(summary);
  }

  void _emit(HttpOperationSummary summary) {
    try {
      _emitter.emit(summary);
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
  }

  HttpBodyMetadata _requestBodyMetadata(_DioRequestSnapshot snapshot) {
    final builder = _config.requestPreviewBuilder;
    final data = snapshot.previewData;
    return HttpBodyMetadata(
      present: snapshot.bodyPresent,
      type: snapshot.bodyType,
      contentType: snapshot.contentType,
      contentLength: snapshot.contentLength,
      debugPreviewValue: _config.debug && builder != null && data != null
          ? () => builder(data, snapshot.contentType)
          : null,
    );
  }

  HttpBodyMetadata _responseBodyMetadata(Response response) {
    Object? data;
    try {
      data = response.data;
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    String? contentType;
    try {
      contentType = _headerFirst(response.headers, 'content-type');
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    int? contentLength;
    try {
      contentLength = _parseLength(
        _headerFirst(response.headers, 'content-length'),
      );
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    contentLength ??= _knownLength(data);
    final builder = _config.responsePreviewBuilder;
    final present = _bodyPresent(data);
    return HttpBodyMetadata(
      present: present,
      type: present ? _bodyType(data) : null,
      contentType: contentType,
      contentLength: contentLength,
      debugPreviewValue:
          _config.debug && builder != null && _isPreviewable(data)
          ? () => builder(data, contentType)
          : null,
    );
  }

  _OutcomeEvidence _classifyError(
    DioException err,
    int? status,
    HttpOperationMetadata metadata,
  ) {
    final HttpOutcome outcome;
    if (status != null) {
      outcome = httpOutcomeForStatus(status);
    } else if (metadata.timeoutType != null) {
      outcome = HttpOutcome.timeout;
    } else if (metadata.cancellationType != null) {
      outcome = HttpOutcome.cancelled;
    } else {
      outcome = switch (err.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.transformTimeout => HttpOutcome.timeout,
        DioExceptionType.cancel => HttpOutcome.cancelled,
        DioExceptionType.connectionError ||
        DioExceptionType.badCertificate => HttpOutcome.transportError,
        DioExceptionType.badResponse ||
        DioExceptionType.unknown => HttpOutcome.unknown,
      };
    }

    final HttpErrorCategory category;
    if (status != null && status >= 400) {
      category = HttpErrorCategory.status;
    } else {
      category = switch (outcome) {
        HttpOutcome.timeout => HttpErrorCategory.timeout,
        HttpOutcome.cancelled => HttpErrorCategory.cancelled,
        HttpOutcome.transportError => HttpErrorCategory.transport,
        HttpOutcome.success ||
        HttpOutcome.clientStatus ||
        HttpOutcome.serverStatus ||
        HttpOutcome.unknown => HttpErrorCategory.unknown,
      };
    }

    final timeoutType = outcome == HttpOutcome.timeout
        ? metadata.timeoutType ?? _dioTimeoutType(err.type)
        : null;
    final cancellationType = outcome == HttpOutcome.cancelled
        ? metadata.cancellationType ?? _dioCancellationType(err)
        : null;

    return _OutcomeEvidence(
      outcome: outcome,
      category: category,
      timeoutType: timeoutType,
      cancellationType: cancellationType,
    );
  }

  String? _requestContentType(RequestOptions options) {
    final value = options.headers['content-type'];
    if (value is String) return value;
    if (value is Iterable) {
      for (final item in value) {
        if (item is String) return item;
      }
    }
    return null;
  }

  int? _requestContentLength(RequestOptions options, Object? data) {
    final declared = _parseLength(options.headers['content-length']);
    if (declared != null) return declared;
    if (data is FormData) return data.length;
    return _knownLength(data);
  }

  int? _knownLength(Object? data) {
    if (data is TypedData) return data.lengthInBytes;
    if (data is ByteBuffer) return data.lengthInBytes;
    if (data is List<int>) return data.length;
    return null;
  }

  String? _headerFirst(Headers headers, String name) {
    final values = headers[name];
    if (values == null || values.isEmpty) return null;
    return values.first;
  }

  int? _parseLength(Object? value) {
    if (value is int) return value >= 0 ? value : null;
    if (value is num) {
      if (!value.isFinite || value < 0) return null;
      return value.toInt();
    }
    if (value is String) {
      final parsed = int.tryParse(value.trim());
      if (parsed == null || parsed < 0) return null;
      return parsed;
    }
    if (value is Iterable) {
      for (final item in value) {
        final parsed = _parseLength(item);
        if (parsed != null) return parsed;
      }
    }
    return null;
  }

  int? _redirectCount(Response response) {
    try {
      final redirects = response.redirects;
      if (redirects.isNotEmpty) return redirects.length;
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    return null;
  }

  Uri? _finalUri(Response response) {
    try {
      final redirects = response.redirects;
      if (redirects.isNotEmpty) return redirects.last.location;
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    return null;
  }

  Duration? _readNow() {
    try {
      return _timeSource.monotonicNow();
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
      return null;
    }
  }

  Duration? _elapsed(Duration? startedAt) {
    if (startedAt == null) return null;
    final now = _readNow();
    if (now == null) return null;
    final elapsed = now - startedAt;
    return elapsed.isNegative ? Duration.zero : elapsed;
  }
}

final class _DioRequestSnapshot {
  const _DioRequestSnapshot({
    required this.method,
    required this.uri,
    required this.contentType,
    required this.contentLength,
    required this.bodyPresent,
    required this.bodyType,
    required this.previewData,
  });

  final String method;
  final Uri uri;
  final String? contentType;
  final int? contentLength;
  final bool? bodyPresent;
  final String? bodyType;
  final Object? previewData;
}

final class _OutcomeEvidence {
  const _OutcomeEvidence({
    required this.outcome,
    required this.category,
    required this.timeoutType,
    required this.cancellationType,
  });

  final HttpOutcome outcome;
  final HttpErrorCategory category;
  final String? timeoutType;
  final String? cancellationType;
}

bool _bodyPresent(Object? data) {
  if (data == null) return false;
  if (data is String) return data.isNotEmpty;
  if (data is TypedData) return data.lengthInBytes > 0;
  if (data is ByteBuffer) return data.lengthInBytes > 0;
  if (data is List<int>) return data.isNotEmpty;
  return true;
}

String? _bodyType(Object? data) {
  if (data == null) return null;
  if (data is FormData) return 'multipart';
  if (data is ResponseBody) return 'stream';
  if (data is Stream) return 'stream';
  if (data is TypedData || data is ByteBuffer || data is List<int>) {
    return 'bytes';
  }
  if (data is String) return 'string';
  if (data is Map) return 'map';
  if (data is Iterable) return 'list';
  if (data is bool ||
      data is num ||
      data is DateTime ||
      data is Duration ||
      data is Uri) {
    return 'scalar';
  }
  return 'object';
}

bool _isPreviewable(Object? data) {
  if (data == null) return false;
  if (data is FormData || data is ResponseBody || data is Stream) return false;
  return data is String ||
      data is num ||
      data is bool ||
      data is DateTime ||
      data is Duration ||
      data is Uri ||
      data is Map ||
      data is Iterable ||
      data is TypedData ||
      data is ByteBuffer;
}

String? _dioTimeoutType(DioExceptionType type) => switch (type) {
  DioExceptionType.connectionTimeout => 'connection_timeout',
  DioExceptionType.sendTimeout => 'send_timeout',
  DioExceptionType.receiveTimeout => 'receive_timeout',
  DioExceptionType.transformTimeout => 'transform_timeout',
  DioExceptionType.badCertificate ||
  DioExceptionType.badResponse ||
  DioExceptionType.cancel ||
  DioExceptionType.connectionError ||
  DioExceptionType.unknown => null,
};

String? _dioCancellationType(DioException err) {
  if (err.type != DioExceptionType.cancel) return null;
  final reason = err.error;
  if (reason == null) return 'cancel_token';
  return reason.runtimeType.toString();
}
