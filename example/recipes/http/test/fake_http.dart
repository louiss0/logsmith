import 'package:http/http.dart' as http;
import 'package:logsmith/logsmith_core.dart';

typedef FakeSend = Future<http.StreamedResponse> Function(
  http.BaseRequest request,
);

/// Controlled in-process `http.Client` fake. No network access is possible.
final class FakeHttpClient extends http.BaseClient {
  FakeHttpClient(this.onSend);

  final FakeSend onSend;
  final List<http.BaseRequest> requests = <http.BaseRequest>[];
  int closeCalls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requests.add(request);
    return onSend(request);
  }

  @override
  void close() {
    closeCalls++;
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

http.StreamedResponse streamedResponse({
  int statusCode = 200,
  Stream<List<int>>? body,
  int? contentLength,
  Map<String, String> headers = const {},
  http.BaseRequest? request,
  bool isRedirect = false,
  String? reasonPhrase,
}) => http.StreamedResponse(
  body ?? const Stream<List<int>>.empty(),
  statusCode,
  contentLength: contentLength,
  request: request,
  headers: headers,
  isRedirect: isRedirect,
  reasonPhrase: reasonPhrase,
);
