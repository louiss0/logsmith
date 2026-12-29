import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:logsmith/logsmith_core.dart';

import 'debug_payload_encoder.dart';
import 'http_recipe_support.dart';
import 'src/http_client_core.dart';

/// Maximum materialized request body size decoded for a debug preview.
///
/// Larger bodies are represented as a bounded binary preview instead of being
/// decoded or parsed.
const int debugMaxBodyPreviewParseBytes = 64 * 1024;

/// Passive debug HTTP client-traffic logging wrapper for `package:http`.
///
/// This is the separate debug variant of `LoggingHttpClient`. It uses the same
/// passive wrapper mechanics and shared HTTP schema, and additionally:
///
/// - includes bounded, redacted previews of already materialized simple request
///   bodies (`String`, bytes, or parsed JSON/form maps/lists) through the
///   shared conservative [DebugPayloadEncoder];
/// - includes a bounded `error.message_preview` only when the caller supplies
///   an explicit sanitizer.
///
/// It never consumes request or response streams. `StreamedRequest`,
/// `MultipartRequest`, and every `StreamedResponse` body remain metadata-only
/// (`body_type`, declared content type/length), and the debug preview is never
/// produced by draining a stream. Response body previews are therefore absent
/// at the `BaseClient.send` seam.
///
/// Normal records remain metadata-only; previews are optional detail that fail
/// closed without suppressing safe metadata. Raw exception messages are never
/// copied automatically; [errorMessageSanitizer] is caller-supplied code that
/// must remove URLs, headers, and credential material before returning a
/// preview.
class DebugLoggingHttpClient extends HttpLoggingClientBase {
  /// Creates a passive debug logging wrapper around [inner].
  ///
  /// Parameters match `LoggingHttpClient`. [errorMessageSanitizer] is optional;
  /// when omitted, no `message_preview` is emitted. When supplied, its return
  /// value is bounded by the shared encoder and its failures are contained.
  DebugLoggingHttpClient(
    http.Client inner, {
    required Logger logger,
    String clientName = 'http',
    HttpOperationMetadata? Function(http.BaseRequest request)? metadataResolver,
    HttpOperationIdGenerator? operationIdGenerator,
    HttpLogFilter? filter,
    HttpErrorReporter? onError,
    TimeSource? timeSource,
    String? Function(Object error, StackTrace stackTrace)?
    errorMessageSanitizer,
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
           debug: true,
           previewEncoder: const DebugPayloadEncoder().encode,
           requestPreviewBuilder: _requestPreviewValue,
           errorMessageSanitizer: errorMessageSanitizer,
         ),
       );
}

Object? _requestPreviewValue(
  http.BaseRequest request,
  Uint8List? bodyBytes,
  String? contentType,
) {
  if (request is! http.Request) return null;
  if (bodyBytes == null || bodyBytes.isEmpty) return null;
  final mediaType = _normalizedMediaType(contentType);
  if (mediaType == 'application/json' || mediaType.endsWith('+json')) {
    if (bodyBytes.length <= debugMaxBodyPreviewParseBytes) {
      final text = utf8.decode(bodyBytes, allowMalformed: true);
      try {
        return jsonDecode(text);
      } on FormatException {
        return text;
      }
    }
    return bodyBytes;
  }
  if (mediaType == 'application/x-www-form-urlencoded') {
    if (bodyBytes.length <= debugMaxBodyPreviewParseBytes) {
      final text = utf8.decode(bodyBytes, allowMalformed: true);
      try {
        return Uri.splitQueryString(text, encoding: utf8);
      } on ArgumentError {
        return text;
      } on FormatException {
        return text;
      }
    }
    return bodyBytes;
  }
  if (_isTextualMediaType(mediaType)) {
    if (bodyBytes.length <= debugMaxBodyPreviewParseBytes) {
      return utf8.decode(bodyBytes, allowMalformed: true);
    }
    return bodyBytes;
  }
  return bodyBytes;
}

String _normalizedMediaType(String? contentType) {
  if (contentType == null) return '';
  final separator = contentType.indexOf(';');
  final mediaType = separator < 0
      ? contentType
      : contentType.substring(0, separator);
  return mediaType.trim().toLowerCase();
}

bool _isTextualMediaType(String mediaType) {
  if (mediaType.isEmpty) return false;
  if (mediaType.startsWith('text/')) return true;
  if (mediaType.endsWith('+json') || mediaType.endsWith('+xml')) return true;
  return mediaType == 'application/json' ||
      mediaType == 'application/xml' ||
      mediaType == 'application/javascript' ||
      mediaType == 'application/ecmascript';
}
