import 'dart:convert';

import 'machine_schema.dart';
import 'record.dart';

/// How logfmt serialization represents embedded newline characters.
enum LogfmtNewlineMode {
  /// Join lines with literal newlines and `  │ ` visual continuation markers.
  visual,

  /// Escape newlines as literal `\n` sequences so events stay on one line.
  escaped,

  /// Emit literal newlines without adding visual continuation markers.
  raw,
}

/// Encodes a v2 [Record] in the machine logfmt representation.
///
/// Maps flatten with dotted keys, lists use compact JSON values, explicit nulls
/// are retained, and newline-containing strings use [newlineMode].
String encodeLogfmtRecord(
  Record record, {
  LogfmtNewlineMode newlineMode = LogfmtNewlineMode.visual,
}) {
  final parts = <String>[];

  void append(String key, Object? value) {
    if (value is Map && value.isNotEmpty) {
      for (final entry in value.entries) {
        append('$key.${entry.key}', entry.value);
      }
      return;
    }
    final text = value is String ? value : jsonEncode(value);
    parts.add(
      '${_quoteLogfmt(key, newlineMode)}=${_quoteLogfmt(text, newlineMode)}',
    );
  }

  for (final entry in machineRecordToValueTree(record).entries) {
    if (entry.key == 'attrs' && (entry.value as Map).isEmpty) continue;
    append(entry.key, entry.value);
  }
  return parts.join(' ');
}

final _logfmtNeedsQuotes = RegExp(r'[\s="\\\x00-\x1f\x7f]');

String _quoteLogfmt(String value, LogfmtNewlineMode newlineMode) {
  if (value.isNotEmpty && !_logfmtNeedsQuotes.hasMatch(value)) return value;
  if (value.contains('\n') && newlineMode != LogfmtNewlineMode.escaped) {
    final lines = value.split('\n').map((line) {
      final quoted = jsonEncode(line);
      return quoted.substring(1, quoted.length - 1);
    });
    final separator = newlineMode == LogfmtNewlineMode.visual ? '\n  │ ' : '\n';
    return '"${lines.join(separator)}"';
  }
  return jsonEncode(value);
}
