import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:logsmith/logsmith_core.dart';

import '../http_recipe_support.dart';

/// Builds an already materialized simple value for a debug request preview.
///
/// Called only after filtering passes and only by debug recipes. Implementations
/// must never read streamed request bodies.
typedef HttpRequestPreviewBuilder = Object? Function(
  http.BaseRequest request,
  Uint8List? bodyBytes,
  String? contentType,
);

/// Produces a caller-sanitized error message preview for debug recipes.
typedef HttpErrorMessageSanitizer = String? Function(
  Object error,
  StackTrace stackTrace,
);

/// Internal configuration shared by the normal and debug `package:http`
/// recipes. It is not exported from the recipe barrel.
final class HttpLoggingClientConfig {
  /// Creates client configuration.
  const HttpLoggingClientConfig({
    required this.logger,
    this.clientName = 'http',
    this.metadataResolver,
    this.operationIdGenerator,
    this.filter,
    this.onError,
    this.timeSource,
    this.debug = false,
    this.previewEncoder,
    this.requestPreviewBuilder,
    this.errorMessageSanitizer,
  });

  final Logger logger;
  final String clientName;
  final HttpOperationMetadata? Function(http.BaseRequest request)?
  metadataResolver;
  final HttpOperationIdGenerator? operationIdGenerator;
  final HttpLogFilter? filter;
  final HttpErrorReporter? onError;
  final TimeSource? timeSource;
  final bool debug;
  final HttpPreviewEncoder? previewEncoder;
  final HttpRequestPreviewBuilder? requestPreviewBuilder;
  final HttpErrorMessageSanitizer? errorMessageSanitizer;
}

/// Shared passive `BaseClient` wrapper mechanics for the HTTP recipes.
abstract class HttpLoggingClientBase extends http.BaseClient {
  /// Creates a passive logging wrapper around [inner].
  HttpLoggingClientBase(http.Client inner, HttpLoggingClientConfig config)
    : _inner = inner,
      _config = config,
      _timeSource = config.timeSource ?? SystemTimeSource(),
      _emitter = HttpRecordEmitter(
        logger: config.logger,
        filter: config.filter,
        onError: config.onError,
        debug: config.debug,
        previewEncoder: config.previewEncoder,
      );

  final http.Client _inner;
  final HttpLoggingClientConfig _config;
  final TimeSource _timeSource;
  final HttpRecordEmitter _emitter;

  /// Passively observes [request] and delegates to the application-supplied
  /// client exactly once.
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _send(request, null);

  /// Sends [request] with explicit caller-supplied operation metadata.
  ///
  /// This is the explicit composition seam for operation ID overrides, timeout
  /// or cancellation evidence, and attempt/retry facts that only the caller's
  /// composition can expose. Inherited convenience methods such as `get` call
  /// [send] without per-call metadata; use the configured resolver for those.
  Future<http.StreamedResponse> sendWithMetadata(
    http.BaseRequest request, {
    HttpOperationMetadata? metadata,
  }) => _send(request, metadata);

  /// Delegates close to the application-supplied client.
  @override
  void close() => _inner.close();

  Future<http.StreamedResponse> _send(
    http.BaseRequest request,
    HttpOperationMetadata? callMetadata,
  ) async {
    final uri = request.url;
    final method = request.method;
    final metadata = _resolveMetadata(request, callMetadata);
    final operationId = _resolveOperationId(metadata);
    final requestSnapshot = _snapshotRequest(request);
    final abortObservation = _AbortObservation.attach(request, _config.onError);
    final start = _readNow();

    try {
      final response = await _inner.send(request);
      final headersAt = _readNow();
      return _observeResponse(
        response,
        request: request,
        requestSnapshot: requestSnapshot,
        metadata: metadata,
        operationId: operationId,
        abortObservation: abortObservation,
        start: start,
        headersAt: headersAt,
        headersDuration: _elapsed(start, headersAt),
      );
    } catch (error, stackTrace) {
      final failureAt = _readNow();
      final elapsed = _elapsed(start, failureAt);
      try {
        final evidence = _failureEvidence(
          error,
          metadata,
          abortObservation.triggered,
        );
        _emitSummary(
          uri: uri,
          method: method,
          request: request,
          requestSnapshot: requestSnapshot,
          metadata: metadata,
          operationId: operationId,
          outcome: evidence.outcome,
          status: null,
          duration: elapsed,
          headersDuration: elapsed,
          bodyDuration: null,
          error: _failureFacts(
            error: error,
            stackTrace: stackTrace,
            evidence: evidence,
          ),
        );
      } catch (emissionError, emissionStack) {
        // Emission is already contained; never mask the HTTP failure.
        httpReportError(_config.onError, emissionError, emissionStack);
      }
      rethrow;
    }
  }

  http.StreamedResponse _observeResponse(
    http.StreamedResponse response, {
    required http.BaseRequest request,
    required _RequestSnapshot requestSnapshot,
    required HttpOperationMetadata metadata,
    required String? operationId,
    required _AbortObservation abortObservation,
    required Duration? start,
    required Duration? headersAt,
    required Duration? headersDuration,
  }) {
    final status = response.statusCode;
    final statusOutcome = httpOutcomeForStatus(status);
    final responseBody = _responseBodyMetadata(response);
    final finalUri = _finalUriOf(response);
    var emitted = false;

    void emitTerminal(Object? error, StackTrace? stackTrace) {
      if (emitted) return;
      emitted = true;
      try {
        final terminalAt = _readNow();
        HttpErrorFacts? errorFacts;
        if (error != null) {
          final evidence = _failureEvidence(
            error,
            metadata,
            abortObservation.triggered,
          );
          errorFacts = _failureFacts(
            error: error,
            stackTrace: stackTrace ?? StackTrace.empty,
            evidence: evidence,
          );
        }
        _emitSummary(
          uri: request.url,
          method: request.method,
          request: request,
          requestSnapshot: requestSnapshot,
          metadata: metadata,
          operationId: operationId,
          outcome: statusOutcome,
          status: status,
          duration: _elapsed(start, terminalAt),
          headersDuration: headersDuration,
          bodyDuration: _elapsed(headersAt, terminalAt),
          responseBody: responseBody,
          finalUri: finalUri,
          error: errorFacts,
        );
      } catch (emissionError, emissionStack) {
        httpReportError(_config.onError, emissionError, emissionStack);
      }
    }

    final tapped = _ObservedByteStream(
      response.stream,
      onDone: () => emitTerminal(null, null),
      onError: (error, stackTrace) => emitTerminal(error, stackTrace),
      onCancel: () => emitTerminal(null, null),
    );
    final headers = response.headers;
    if (response is http.BaseResponseWithUrl && finalUri != null) {
      return _ObservedUrlStreamedResponse(
        tapped,
        response.statusCode,
        url: finalUri,
        contentLength: response.contentLength,
        request: response.request,
        headers: headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase,
      );
    }
    return http.StreamedResponse(
      tapped,
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request,
      headers: headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  void _emitSummary({
    required Uri uri,
    required String method,
    required http.BaseRequest request,
    required _RequestSnapshot requestSnapshot,
    required HttpOperationMetadata metadata,
    required String? operationId,
    required HttpOutcome outcome,
    required int? status,
    required Duration? duration,
    required Duration? headersDuration,
    required Duration? bodyDuration,
    HttpBodyMetadata? responseBody,
    Uri? finalUri,
    HttpErrorFacts? error,
  }) {
    try {
      final summary = HttpOperationSummary(
        client: _config.clientName,
        operationId: operationId,
        attemptId: metadata.attemptId,
        attempt: metadata.attempt,
        method: method,
        uri: uri,
        outcome: outcome,
        status: status,
        duration: duration,
        headersDuration: headersDuration,
        bodyDuration: bodyDuration,
        request: _requestBodyMetadata(request, requestSnapshot),
        response: responseBody,
        retryDelay: metadata.retryDelay,
        finalUri: finalUri,
        error: error,
      );
      _emitter.emit(summary);
    } catch (emissionError, emissionStack) {
      httpReportError(_config.onError, emissionError, emissionStack);
    }
  }

  HttpOperationMetadata _resolveMetadata(
    http.BaseRequest request,
    HttpOperationMetadata? callMetadata,
  ) {
    HttpOperationMetadata? resolved;
    final resolver = _config.metadataResolver;
    if (resolver != null) {
      try {
        resolved = resolver(request);
      } catch (error, stackTrace) {
        httpReportError(_config.onError, error, stackTrace);
      }
    }
    if (callMetadata != null) {
      return resolved == null ? callMetadata : callMetadata.merge(resolved);
    }
    return resolved ?? const HttpOperationMetadata();
  }

  String? _resolveOperationId(HttpOperationMetadata metadata) {
    final supplied = metadata.operationId;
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

  _RequestSnapshot _snapshotRequest(http.BaseRequest request) {
    try {
      final contentType = request.headers['content-type'];
      int? contentLength;
      try {
        contentLength = request.contentLength;
      } catch (error, stackTrace) {
        httpReportError(_config.onError, error, stackTrace);
      }
      String? bodyType;
      bool? bodyPresent;
      Uint8List? bodyBytes;
      if (request is http.MultipartRequest) {
        bodyType = 'multipart';
        bodyPresent = true;
      } else if (request is http.StreamedRequest) {
        bodyType = 'stream';
        bodyPresent = true;
      } else if (request is http.Request) {
        bodyType = 'bytes';
        bodyBytes = request.bodyBytes;
        bodyPresent = bodyBytes.isNotEmpty;
      }
      return _RequestSnapshot(
        contentType: contentType,
        contentLength: contentLength,
        bodyType: bodyType,
        bodyPresent: bodyPresent,
        bodyBytes: _config.requestPreviewBuilder == null ? null : bodyBytes,
      );
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
      return const _RequestSnapshot();
    }
  }

  HttpBodyMetadata _requestBodyMetadata(
    http.BaseRequest request,
    _RequestSnapshot snapshot,
  ) {
    final previewBuilder = _config.requestPreviewBuilder;
    return HttpBodyMetadata(
      present: snapshot.bodyPresent,
      type: snapshot.bodyType,
      contentType: snapshot.contentType,
      contentLength: snapshot.contentLength,
      debugPreviewValue: _config.debug && previewBuilder != null
          ? () => previewBuilder(
              request,
              snapshot.bodyBytes,
              snapshot.contentType,
            )
          : null,
    );
  }

  HttpBodyMetadata _responseBodyMetadata(http.StreamedResponse response) {
    String? contentType;
    try {
      contentType = response.headers['content-type'];
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    final contentLength = response.contentLength;
    return HttpBodyMetadata(
      present: contentLength == null ? null : contentLength > 0,
      type: 'stream',
      contentType: contentType,
      contentLength: contentLength,
    );
  }

  Uri? _finalUriOf(http.StreamedResponse response) {
    try {
      if (response case http.BaseResponseWithUrl(:final url)) {
        return url;
      }
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
    }
    return null;
  }

  _FailureEvidence _failureEvidence(
    Object error,
    HttpOperationMetadata metadata,
    bool abortTriggered,
  ) {
    if (metadata.timeoutType != null) {
      return _FailureEvidence(
        outcome: HttpOutcome.timeout,
        category: HttpErrorCategory.timeout,
        timeoutType: metadata.timeoutType,
      );
    }
    if (metadata.cancellationType != null) {
      return _FailureEvidence(
        outcome: HttpOutcome.cancelled,
        category: HttpErrorCategory.cancelled,
        cancellationType: metadata.cancellationType,
      );
    }
    if (error is TimeoutException) {
      return const _FailureEvidence(
        outcome: HttpOutcome.timeout,
        category: HttpErrorCategory.timeout,
        timeoutType: httpTimeoutExceptionType,
      );
    }
    if (error is http.RequestAbortedException || abortTriggered) {
      return const _FailureEvidence(
        outcome: HttpOutcome.cancelled,
        category: HttpErrorCategory.cancelled,
        cancellationType: httpAbortTriggerCancellationType,
      );
    }
    if (error is http.ClientException) {
      return const _FailureEvidence(
        outcome: HttpOutcome.transportError,
        category: HttpErrorCategory.transport,
      );
    }
    return const _FailureEvidence(
      outcome: HttpOutcome.unknown,
      category: HttpErrorCategory.unknown,
    );
  }

  HttpErrorFacts _failureFacts({
    required Object error,
    required StackTrace stackTrace,
    required _FailureEvidence evidence,
  }) {
    final sanitizer = _config.errorMessageSanitizer;
    return HttpErrorFacts(
      type: error.runtimeType.toString(),
      category: evidence.category,
      timeoutType: evidence.timeoutType,
      cancellationType: evidence.cancellationType,
      debugMessagePreviewValue: _config.debug && sanitizer != null
          ? () => sanitizer(error, stackTrace)
          : null,
    );
  }

  Duration? _readNow() {
    try {
      return _timeSource.monotonicNow();
    } catch (error, stackTrace) {
      httpReportError(_config.onError, error, stackTrace);
      return null;
    }
  }

  Duration? _elapsed(Duration? start, Duration? end) {
    if (start == null || end == null) return null;
    final elapsed = end - start;
    return elapsed.isNegative ? Duration.zero : elapsed;
  }
}

final class _RequestSnapshot {
  const _RequestSnapshot({
    this.contentType,
    this.contentLength,
    this.bodyType,
    this.bodyPresent,
    this.bodyBytes,
  });

  final String? contentType;
  final int? contentLength;
  final String? bodyType;
  final bool? bodyPresent;
  final Uint8List? bodyBytes;
}

final class _FailureEvidence {
  const _FailureEvidence({
    required this.outcome,
    required this.category,
    this.timeoutType,
    this.cancellationType,
  });

  final HttpOutcome outcome;
  final HttpErrorCategory category;
  final String? timeoutType;
  final String? cancellationType;
}

final class _AbortObservation {
  _AbortObservation();

  bool triggered = false;

  static _AbortObservation attach(
    http.BaseRequest request,
    HttpErrorReporter? onError,
  ) {
    final observation = _AbortObservation();
    try {
      if (request is http.Abortable) {
        final trigger = request.abortTrigger;
        if (trigger != null) {
          trigger.then<void>(
            (_) => observation.triggered = true,
            onError: (Object _, StackTrace _) => observation.triggered = true,
          );
        }
      }
    } catch (error, stackTrace) {
      httpReportError(onError, error, stackTrace);
    }
    return observation;
  }
}

final class _ObservedUrlStreamedResponse extends http.StreamedResponse
    implements http.BaseResponseWithUrl {
  _ObservedUrlStreamedResponse(
    super.stream,
    super.statusCode, {
    required this.url,
    super.contentLength,
    super.request,
    super.headers,
    super.isRedirect,
    super.persistentConnection,
    super.reasonPhrase,
  });

  @override
  final Uri url;
}

final class _ObservedByteStream extends Stream<List<int>> {
  _ObservedByteStream(
    this._source, {
    required void Function() onDone,
    required void Function(Object error, StackTrace stackTrace) onError,
    required void Function() onCancel,
  }) : _onDone = onDone,
       _onError = onError,
       _onCancel = onCancel;

  final Stream<List<int>> _source;
  final void Function() _onDone;
  final void Function(Object error, StackTrace stackTrace) _onError;
  final void Function() _onCancel;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _ObservedSubscription<List<int>>(
    _source,
    onData: onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
    onTerminalDone: _onDone,
    onTerminalError: _onError,
    onTerminalCancel: _onCancel,
  );
}

final class _ObservedSubscription<T> implements StreamSubscription<T> {
  _ObservedSubscription(
    Stream<T> source, {
    void Function(T event)? onData,
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
    required void Function() onTerminalDone,
    required void Function(Object error, StackTrace stackTrace) onTerminalError,
    required void Function() onTerminalCancel,
  }) : _onData = onData,
       _onError = onError,
       _onDone = onDone,
       _onTerminalDone = onTerminalDone,
       _onTerminalError = onTerminalError,
       _onTerminalCancel = onTerminalCancel,
       _zone = Zone.current {
    _subscription = source.listen(
      _handleData,
      onError: _handleError,
      onDone: _handleDone,
      cancelOnError: cancelOnError,
    );
  }

  late final StreamSubscription<T> _subscription;
  final Zone _zone;
  void Function(T event)? _onData;
  Function? _onError;
  void Function()? _onDone;
  final void Function() _onTerminalDone;
  final void Function(Object error, StackTrace stackTrace) _onTerminalError;
  final void Function() _onTerminalCancel;
  bool _terminated = false;

  void _handleData(T event) {
    final handler = _onData;
    if (handler != null) handler(event);
  }

  void _handleError(Object error, StackTrace stackTrace) {
    _finishError(error, stackTrace);
    final handler = _onError;
    if (handler == null) {
      _zone.handleUncaughtError(error, stackTrace);
      return;
    }
    if (handler is void Function(Object, StackTrace)) {
      handler(error, stackTrace);
    } else if (handler is void Function(Object)) {
      handler(error);
    } else {
      Function.apply(handler, <Object?>[error, stackTrace]);
    }
  }

  void _handleDone() {
    _finishDone();
    final handler = _onDone;
    if (handler != null) handler();
  }

  void _finishDone() {
    if (_terminated) return;
    _terminated = true;
    _onTerminalDone();
  }

  void _finishError(Object error, StackTrace stackTrace) {
    if (_terminated) return;
    _terminated = true;
    _onTerminalError(error, stackTrace);
  }

  void _finishCancel() {
    if (_terminated) return;
    _terminated = true;
    _onTerminalCancel();
  }

  @override
  void onData(void Function(T data)? handleData) => _onData = handleData;

  @override
  void onError(Function? handleError) => _onError = handleError;

  @override
  void onDone(void Function()? handleDone) => _onDone = handleDone;

  @override
  void pause([Future<void>? resumeSignal]) => _subscription.pause(resumeSignal);

  @override
  void resume() => _subscription.resume();

  @override
  bool get isPaused => _subscription.isPaused;

  @override
  Future<void> cancel() {
    _finishCancel();
    return _subscription.cancel();
  }

  @override
  Future<E> asFuture<E>([E? futureValue]) {
    final completer = Completer<E>();
    _onDone = () {
      if (!completer.isCompleted) completer.complete(futureValue as E);
    };
    _onError = (Object error, StackTrace stackTrace) {
      if (!completer.isCompleted) {
        completer.completeError(error, stackTrace);
      }
    };
    return completer.future;
  }
}
