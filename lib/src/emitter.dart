import 'dart:convert';

import 'logger_kind.dart';
import 'mace_encoder.dart';
import 'record.dart';
import 'value_tree.dart';

/// Format facade. Each method can be passed directly to a handler.
///
/// Per-format encoders own rendering options and supported kinds; additional
/// formats can share the internal record-to-value-tree conversion.
class Emitter {
  const Emitter();

  /// JSON is frame-free for all kinds; null [indent] means compact output.
  String json(Record record, {int? indent}) =>
      JsonRecordEncoder(indent: indent).encode(record);

  /// One Mace-syntax output record per entry — a bare `{ key: value }`
  /// literal, which is a complete valid Mace document. A log stream is an
  /// application-level "Mace-lines" framing: one record per entry.
  ///
  /// Canonical print: sorted keys, 2-space indents, double-quoted strings,
  /// no trailing comma. `singleLine` records emit one compact line;
  /// `multiline`/`boxed` emit the multi-line print with `"""` block
  /// strings for values containing newlines. Absent/`null` attrs are
  /// omitted (Mace has no nested null); non-finite numbers emit as the
  /// documented `"NaN"`/`"Infinity"`/`"-Infinity"` string fallback.
  String mace(Record record) => const MaceRecordEncoder().encode(record);

  /// Dot-flattened key/value output, without a trailing record terminator.
  String logfmt(Record record) => const LogfmtRecordEncoder().encode(record);
}

/// JSON encoder over the shared structured record tree.
class JsonRecordEncoder {
  const JsonRecordEncoder({this.indent});

  static const supportedKinds = {
    LoggerKind.singleLine,
    LoggerKind.multiline,
    LoggerKind.boxed,
  };

  /// Number of spaces per indentation level; null emits compact JSON.
  final int? indent;

  String encode(Record record) {
    final width = indent;
    if (width != null && width < 0) {
      throw ArgumentError.value(width, 'indent', 'must be nonnegative');
    }
    return JsonEncoder.withIndent(width == null ? null : ' ' * width)
        .convert(recordToValueTree(record));
  }
}

/// Logfmt encoder. Maps use dotted keys; lists use compact JSON values.
///
/// Empty maps are retained as `{}` (except the empty attrs container).
/// Quoting uses JSON escapes, with literal newline continuations for multiline
/// records. Boxed rendering is not supported until border themes are available.
class LogfmtRecordEncoder {
  const LogfmtRecordEncoder();

  static const supportedKinds = {LoggerKind.singleLine, LoggerKind.multiline};

  String encode(Record record) {
    if (!supportedKinds.contains(record.kind)) {
      throw UnsupportedError('logfmt does not support ${record.kind.name}');
    }
    final parts = <String>[];
    void append(String key, Object? value) {
      if (value is Map<String, Object?> && value.isNotEmpty) {
        for (final entry in value.entries) {
          append('$key.${entry.key}', entry.value);
        }
        return;
      }
      final text = value is String ? value : jsonEncode(value);
      parts.add('${_quote(key, record.kind)}=${_quote(text, record.kind)}');
    }

    for (final entry in recordToValueTree(record).entries) {
      if (entry.key == 'attrs' && (entry.value as Map).isEmpty) continue;
      append(entry.key, entry.value);
    }
    return parts.join(' ');
  }

  static final _needsQuotes = RegExp(r'[\s="\\\x00-\x1f\x7f]');

  String _quote(String value, LoggerKind kind) {
    if (value.isNotEmpty && !_needsQuotes.hasMatch(value)) return value;
    if (kind == LoggerKind.multiline && value.contains('\n')) {
      final lines = value.split('\n').map((line) {
        final quoted = jsonEncode(line);
        return quoted.substring(1, quoted.length - 1);
      });
      return '"${lines.join('\n  │ ')}"';
    }
    return jsonEncode(value);
  }
}
