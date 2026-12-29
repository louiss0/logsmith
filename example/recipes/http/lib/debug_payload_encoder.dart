/// Example-private conservative encoder for already materialized debug payloads.
///
/// Copy this file alongside debug integration recipes. It is not public
/// logsmith core API, and it is not a general object serializer.
///
/// The encoder accepts only already materialized simple values:
///
/// - `null`, booleans, numbers, strings, `DateTime`, `Duration`, and `Uri`;
/// - binary `TypedData` and `ByteBuffer` values as bounded base64 previews;
/// - string-keyed maps and bounded iterables of those values.
///
/// It snapshots maps and iterables synchronously, bounds container depth,
/// entries, strings, and binary payloads, detects cycles, and recursively
/// redacts sensitive map keys. Custom objects are represented by runtime type
/// only; `toString()` is never called on them.
library;

import 'dart:convert';
import 'dart:typed_data';

/// Outcome of safely encoding one optional debug payload.
final class DebugEncodingResult {
  const DebugEncodingResult._({
    required this.succeeded,
    this.value,
    this.error,
    this.stackTrace,
  });

  /// Creates a successful result carrying the encoded [value].
  const DebugEncodingResult.success(Object? value)
    : this._(succeeded: true, value: value);

  /// Creates a failed result. Callers should drop the optional payload detail.
  const DebugEncodingResult.failure(Object error, StackTrace stackTrace)
    : this._(succeeded: false, error: error, stackTrace: stackTrace);

  /// Whether encoding completed without throwing.
  final bool succeeded;

  /// The encoded attr-safe value when [succeeded] is true.
  final Object? value;

  /// The caught failure when [succeeded] is false.
  final Object? error;

  /// The caught failure stack trace when [succeeded] is false.
  final StackTrace? stackTrace;
}

/// Conservative, synchronous, bounded debug payload encoder.
///
/// The encoder accepts only already materialized simple values. It snapshots
/// maps and iterables synchronously, bounds container depth, entries, strings,
/// and binary payloads, detects cycles, and recursively redacts sensitive map
/// keys. Custom objects are represented by runtime type only.
final class DebugPayloadEncoder {
  /// Creates an encoder with conservative defaults.
  const DebugPayloadEncoder({
    this.maxDepth = defaultMaxDepth,
    this.maxEntries = defaultMaxEntries,
    this.maxStringLength = defaultMaxStringLength,
    this.maxBinaryBytes = defaultMaxBinaryBytes,
  }) : assert(maxDepth >= 1),
       assert(maxEntries >= 1),
       assert(maxStringLength >= truncatedMarker.length),
       assert(maxBinaryBytes >= 0);

  /// Maximum nested container depth, counting the root container as depth 1.
  static const int defaultMaxDepth = 4;

  /// Maximum entries in one encoded map or iterable, including any marker.
  static const int defaultMaxEntries = 32;

  /// Maximum encoded string length in UTF-16 code units, including any marker.
  static const int defaultMaxStringLength = 1024;

  /// Maximum bytes included in one encoded binary payload preview.
  static const int defaultMaxBinaryBytes = 1024;

  /// Stable marker emitted when content is truncated.
  static const String truncatedMarker = '<truncated>';

  /// Stable marker emitted when a cycle is detected.
  static const String cycleMarker = '<cycle>';

  /// Stable replacement emitted for sensitive map values.
  static const String redactedMarker = '<redacted>';

  /// Maximum nested container depth, counting the root container as depth 1.
  final int maxDepth;

  /// Maximum entries in one encoded map or iterable, including any marker.
  final int maxEntries;

  /// Maximum encoded string length in UTF-16 code units, including any marker.
  final int maxStringLength;

  /// Maximum bytes included in one encoded binary payload preview.
  final int maxBinaryBytes;

  /// Returns whether [key] indicates sensitive material.
  ///
  /// Matching is case-insensitive and ignores separators such as `-`, `_`,
  /// and `.`. It covers authorization, cookie/set-cookie, token, secret,
  /// password, credential, and API-key vocabulary, including common compounded
  /// forms. This is conservative defense in depth, not a data-loss-prevention
  /// guarantee; copy and extend the recipe for application-specific keys.
  static bool isSensitiveKey(String key) {
    final normalized = key.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
    if (normalized.isEmpty) return false;

    const exactTerms = {
      'auth',
      'authentication',
      'authorisation',
      'authorization',
      'cookie',
      'cookies',
      'credential',
      'credentials',
      'passwd',
      'password',
      'passwords',
      'secret',
      'secrets',
      'setcookie',
      'token',
      'tokens',
    };
    if (exactTerms.contains(normalized)) return true;

    const containedTerms = [
      'authorisation',
      'authorization',
      'authentication',
      'cookie',
      'token',
      'secret',
      'password',
      'passwd',
      'credential',
      'apikey',
    ];
    for (final term in containedTerms) {
      if (normalized.contains(term)) return true;
    }

    // Catch auth compounds such as oauth/basicauth without treating "author"
    // or "authority" as credential material.
    if (normalized.endsWith('auth')) return true;
    if (normalized.startsWith('auth') && !normalized.startsWith('author')) {
      return true;
    }
    return false;
  }

  /// Encodes [value] into a bounded, redacted, attr-safe value.
  ///
  /// Throws only when encoding itself fails, such as an iterable throwing while
  /// being consumed. Recipes should prefer [tryEncode] when optional payload
  /// detail may be dropped.
  Object? encode(Object? value) => _encode(value, 1, Set<Object>.identity());

  /// Encodes [value], containing any failure in the returned result.
  ///
  /// When [DebugEncodingResult.succeeded] is false, callers should omit the
  /// optional payload detail while preserving safe metadata where possible.
  DebugEncodingResult tryEncode(Object? value) {
    try {
      return DebugEncodingResult.success(encode(value));
    } catch (error, stackTrace) {
      return DebugEncodingResult.failure(error, stackTrace);
    }
  }

  Object? _encode(Object? value, int depth, Set<Object> path) {
    if (value == null) return null;
    if (value is String) return _boundedString(value);
    if (value is bool || value is num) return value;
    if (value is DateTime || value is Duration || value is Uri) return value;
    if (value is TypedData) {
      final bytes = value.buffer.asUint8List(
        value.offsetInBytes,
        value.lengthInBytes,
      );
      return _encodeBinary(value.runtimeType.toString(), bytes);
    }
    if (value is ByteBuffer) {
      return _encodeBinary('ByteBuffer', value.asUint8List());
    }
    if (value is Map) return _encodeMap(value, depth, path);
    if (value is Iterable) return _encodeIterable(value, depth, path);
    return _boundedString('<${value.runtimeType}>');
  }

  Object? _encodeMap(Map<Object?, Object?> map, int depth, Set<Object> path) {
    if (depth > maxDepth) return truncatedMarker;
    if (!path.add(map)) return cycleMarker;
    try {
      final result = <String, Object?>{};
      var processed = 0;
      var truncated = false;
      for (final MapEntry(:key, :value) in map.entries) {
        if (processed >= maxEntries) {
          truncated = true;
          break;
        }
        processed++;
        final encodedKey = _encodeKey(key);
        result[encodedKey] = isSensitiveKey(encodedKey)
            ? redactedMarker
            : _encode(value, depth + 1, path);
      }
      if (truncated) {
        if (result.length >= maxEntries) result.remove(result.keys.last);
        result[truncatedMarker] = truncatedMarker;
      }
      return Map<String, Object?>.unmodifiable(result);
    } finally {
      path.remove(map);
    }
  }

  Object? _encodeIterable(
    Iterable<Object?> iterable,
    int depth,
    Set<Object> path,
  ) {
    if (depth > maxDepth) return truncatedMarker;
    if (!path.add(iterable)) return cycleMarker;
    try {
      final result = <Object?>[];
      var truncated = false;
      for (final item in iterable) {
        if (result.length >= maxEntries) {
          truncated = true;
          break;
        }
        result.add(_encode(item, depth + 1, path));
      }
      if (truncated) {
        if (result.length >= maxEntries) result.removeLast();
        result.add(truncatedMarker);
      }
      return List<Object?>.unmodifiable(result);
    } finally {
      path.remove(iterable);
    }
  }

  String _encodeKey(Object? key) {
    if (key is String) return key;
    if (key is num || key is bool) return '$key';
    if (key is DateTime || key is Duration || key is Uri) return '$key';
    return '<${key.runtimeType}>';
  }

  Map<String, Object?> _encodeBinary(String typeName, List<int> bytes) {
    final truncated = bytes.length > maxBinaryBytes;
    final prefix = truncated ? bytes.sublist(0, maxBinaryBytes) : bytes;
    return Map<String, Object?>.unmodifiable({
      'type': typeName,
      'length': bytes.length,
      'base64': base64Encode(prefix),
      if (truncated) 'truncated': truncatedMarker,
    });
  }

  String _boundedString(String value) {
    if (value.length <= maxStringLength) return value;
    final keep = maxStringLength - truncatedMarker.length;
    var end = keep;
    if (end > 0) {
      final codeUnit = value.codeUnitAt(end - 1);
      if (codeUnit >= 0xD800 && codeUnit <= 0xDBFF) {
        end -= 1;
      }
    }
    return '${value.substring(0, end)}$truncatedMarker';
  }
}
