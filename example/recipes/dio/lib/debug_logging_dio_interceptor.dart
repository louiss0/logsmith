import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:logsmith/logsmith_core.dart';

import 'debug_payload_encoder.dart';
import 'http_recipe_support.dart';
import 'src/dio_interceptor_core.dart';

/// Maximum already materialized body size decoded for a debug preview.
///
/// Larger values are not decoded or parsed. Binary values are still bounded by
/// the shared debug encoder.
const int debugMaxBodyPreviewParseBytes = 64 * 1024;

/// Passive debug HTTP client-traffic logging interceptor for Dio.
///
/// This is the separate debug variant of `LoggingDioInterceptor`. It uses the
/// same passive interceptor mechanics and shared HTTP schema, and additionally:
///
/// - includes bounded, recursively redacted previews of already materialized
///   simple request and response data through the shared conservative
///   [DebugPayloadEncoder];
/// - includes a bounded `error.message_preview` only when the caller supplies
///   an explicit [errorMessageSanitizer].
///
/// It never consumes streams, `FormData`, multipart data, or live
/// `ResponseBody` objects. Those remain metadata-only (`body_present`,
/// `body_type`, declared content type/length), and a preview is never produced
/// by draining a stream. For `ResponseType.stream`, the response data is a
/// live `ResponseBody`; no preview is produced and duration ends when the
/// response reaches the interceptor, not when the application consumes the
/// body.
///
/// Normal records remain metadata-only; previews are optional detail that fail
/// closed without suppressing safe metadata. Raw `DioException` messages,
/// cancellation reasons, and exception objects are never copied
/// automatically; [errorMessageSanitizer] is caller-supplied code that must
/// remove URLs, headers, and credential material before returning a preview.
class DebugLoggingDioInterceptor extends DioLoggingInterceptorBase {
  /// Creates a passive debug logging interceptor.
  ///
  /// Parameters match `LoggingDioInterceptor`. [errorMessageSanitizer] is
  /// optional; when omitted, no `message_preview` is emitted. When supplied,
  /// its return value is bounded by the shared encoder and its failures are
  /// contained.
  DebugLoggingDioInterceptor({
    required Logger logger,
    String clientName = 'dio',
    HttpOperationIdGenerator? operationIdGenerator,
    HttpLogFilter? filter,
    HttpErrorReporter? onError,
    TimeSource? timeSource,
    String message = HttpRecordEmitter.defaultMessage,
    DioErrorMessageSanitizer? errorMessageSanitizer,
  }) : super(
         DioLoggingInterceptorConfig(
           logger: logger,
           clientName: clientName,
           operationIdGenerator: operationIdGenerator,
           filter: filter,
           onError: onError,
           timeSource: timeSource,
           message: message,
           debug: true,
           previewEncoder: const DebugPayloadEncoder().encode,
           requestPreviewBuilder: _previewValue,
           responsePreviewBuilder: _previewValue,
           errorMessageSanitizer: errorMessageSanitizer,
         ),
       );
}

Object? _previewValue(Object? data, String? contentType) {
  if (data == null) return null;
  if (data is FormData || data is ResponseBody || data is Stream) return null;
  final mediaType = _normalizedMediaType(contentType);

  if (data is String) {
    if (_isJsonMediaType(mediaType) &&
        data.length <= debugMaxBodyPreviewParseBytes) {
      try {
        return jsonDecode(data);
      } on FormatException {
        return data;
      }
    }
    return data;
  }

  if (data is TypedData || data is ByteBuffer) {
    return _previewBytes(data, mediaType);
  }

  if (data is List<int>) {
    if (data.length > debugMaxBodyPreviewParseBytes) return null;
    return _previewBytes(Uint8List.fromList(data), mediaType);
  }

  if (data is Map ||
      data is Iterable ||
      data is bool ||
      data is num ||
      data is DateTime ||
      data is Duration ||
      data is Uri) {
    return data;
  }

  // Custom objects are not already materialized simple values.
  return null;
}

Object? _previewBytes(Object bytesValue, String mediaType) {
  Uint8List? bytes;
  if (bytesValue is Uint8List) {
    bytes = bytesValue;
  } else if (bytesValue is TypedData) {
    bytes = bytesValue.buffer.asUint8List(
      bytesValue.offsetInBytes,
      bytesValue.lengthInBytes,
    );
  } else if (bytesValue is ByteBuffer) {
    bytes = bytesValue.asUint8List();
  }
  if (bytes != null && bytes.length <= debugMaxBodyPreviewParseBytes) {
    if (_isJsonMediaType(mediaType)) {
      final text = utf8.decode(bytes, allowMalformed: true);
      try {
        return jsonDecode(text);
      } on FormatException {
        return text;
      }
    }
    if (mediaType == 'application/x-www-form-urlencoded') {
      final text = utf8.decode(bytes, allowMalformed: true);
      try {
        return Uri.splitQueryString(text, encoding: utf8);
      } on ArgumentError {
        return text;
      } on FormatException {
        return text;
      }
    }
    if (_isTextualMediaType(mediaType)) {
      return utf8.decode(bytes, allowMalformed: true);
    }
  }
  return bytesValue;
}

String _normalizedMediaType(String? contentType) {
  if (contentType == null) return '';
  final separator = contentType.indexOf(';');
  final mediaType = separator < 0
      ? contentType
      : contentType.substring(0, separator);
  return mediaType.trim().toLowerCase();
}

bool _isJsonMediaType(String mediaType) {
  if (mediaType.isEmpty) return false;
  return mediaType == 'application/json' || mediaType.endsWith('+json');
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
