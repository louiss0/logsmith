import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:logsmith/logsmith_core.dart';

typedef FakeFetch = Future<ResponseBody> Function(
  RequestOptions options,
  Stream<Uint8List>? requestStream,
  Future<void>? cancelFuture,
);

/// Controlled in-process Dio adapter fake. No network access is possible.
final class FakeHttpClientAdapter implements HttpClientAdapter {
  FakeHttpClientAdapter(this.onFetch);

  final FakeFetch onFetch;
  final List<RequestOptions> requests = <RequestOptions>[];
  final List<Stream<Uint8List>?> requestStreams = <Stream<Uint8List>?>[];
  int fetchCalls = 0;
  int closeCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    fetchCalls++;
    requests.add(options);
    requestStreams.add(requestStream);
    return onFetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {
    closeCalls++;
  }
}

Dio fakeDio(FakeHttpClientAdapter adapter, {BaseOptions? options}) {
  final dio = Dio(options ?? BaseOptions(baseUrl: 'https://api.example.com'));
  dio.httpClientAdapter = adapter;
  return dio;
}

ResponseBody textResponseBody(
  String body, {
  int statusCode = 200,
  Map<String, List<String>> headers = const {},
  bool isRedirect = false,
  List<RedirectRecord>? redirects,
  String? statusMessage,
}) => ResponseBody(
  Stream<Uint8List>.value(Uint8List.fromList(utf8.encode(body))),
  statusCode,
  headers: {
    'content-type': ['text/plain'],
    ...headers,
  },
  isRedirect: isRedirect,
  redirects: redirects,
  statusMessage: statusMessage,
);

ResponseBody jsonResponseBody(
  Object? value, {
  int statusCode = 200,
  Map<String, List<String>> headers = const {},
  bool isRedirect = false,
  List<RedirectRecord>? redirects,
}) {
  final text = jsonEncode(value);
  return ResponseBody(
    Stream<Uint8List>.value(Uint8List.fromList(utf8.encode(text))),
    statusCode,
    headers: {
      'content-type': ['application/json'],
      'content-length': [utf8.encode(text).length.toString()],
      ...headers,
    },
    isRedirect: isRedirect,
    redirects: redirects,
  );
}

ResponseBody bytesResponseBody(
  List<int> bytes, {
  int statusCode = 200,
  Map<String, List<String>> headers = const {},
}) => ResponseBody(
  Stream<Uint8List>.value(Uint8List.fromList(bytes)),
  statusCode,
  headers: {
    'content-type': ['application/octet-stream'],
    'content-length': [bytes.length.toString()],
    ...headers,
  },
);

ResponseBody emptyResponseBody({
  int statusCode = 204,
  Map<String, List<String>> headers = const {},
}) =>
    ResponseBody(const Stream<Uint8List>.empty(), statusCode, headers: headers);

/// Stream wrapper that counts listeners without changing stream behavior.
final class TrackingStream<T> extends Stream<T> {
  TrackingStream(this._source);

  final Stream<T> _source;
  int listenCalls = 0;

  @override
  StreamSubscription<T> listen(
    void Function(T event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    listenCalls++;
    return _source.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}

Map<String, Object?> httpAttrs(Record record) {
  final value = record.attrs['http'];
  if (value is! Map<String, Object?>) {
    throw StateError('record has no nested http attr map');
  }
  return value;
}

Map<String, Object?> nestedAttrs(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is! Map<String, Object?>) {
    throw StateError('missing nested $key attr map');
  }
  return value;
}

/// Interceptor that records each hook call and can mutate or copy options.
final class RecordingInterceptor extends Interceptor {
  RecordingInterceptor({
    this.onRequestAction,
    this.onResponseAction,
    this.onErrorAction,
  });

  void Function(RequestOptions options, RequestInterceptorHandler handler)?
  onRequestAction;
  void Function(Response response, ResponseInterceptorHandler handler)?
  onResponseAction;
  void Function(DioException err, ErrorInterceptorHandler handler)?
  onErrorAction;

  final List<String> events = <String>[];

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    events.add('request');
    final action = onRequestAction;
    if (action != null) {
      action(options, handler);
      return;
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    events.add('response');
    final action = onResponseAction;
    if (action != null) {
      action(response, handler);
      return;
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    events.add('error');
    final action = onErrorAction;
    if (action != null) {
      action(err, handler);
      return;
    }
    handler.next(err);
  }
}
