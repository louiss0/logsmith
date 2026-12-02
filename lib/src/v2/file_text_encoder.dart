import 'dart:convert';

import '../value_tree.dart';
import 'record.dart';

/// Physical layout used by file text output.
enum FileTextLayout {
  /// Escape embedded newlines so every event occupies one physical line.
  singleLine,

  /// Preserve embedded newlines with `  │ ` visual continuations.
  multiline,
}

/// Encodes a v2 [Record] as plain human-oriented file text.
///
/// This intentionally mirrors the v1 text format's layout semantics without
/// invoking its terminal theme machinery, so no ANSI or OSC sequences are
/// generated for badges, values, or hyperlinks.
String encodeFileTextRecord(Record record, FileTextLayout layout) {
  final single = layout == FileTextLayout.singleLine;
  final continuation = single ? r'\n' : '\n  │ ';

  String lines(String text) =>
      text.replaceAll('\r', r'\r').split('\n').join(continuation);

  final parts = <String>[lines(record.message)];

  String value(Object? item) {
    if (item is Map && item.isNotEmpty) {
      return '{${item.entries.map((entry) {
        return '${lines('${entry.key}')}=${value(entry.value)}';
      }).join(', ')}}';
    }
    if (item is Iterable) {
      return '[${item.map(value).join(', ')}]';
    }
    final normalized = valueToTree(item);
    final rawText = normalized is String ? normalized : jsonEncode(normalized);
    return lines(rawText);
  }

  void append(String key, Object? item) {
    if (item is Map && item.isNotEmpty) {
      for (final entry in item.entries) {
        append('$key.${entry.key}', entry.value);
      }
      return;
    }
    parts.add('${lines(key)}=${value(item)}');
  }

  if (record.attrs.isNotEmpty) {
    parts.add('with');
  }
  for (final entry in record.attrs.entries) {
    append(entry.key, entry.value);
  }
  if (record.isolate case final isolate?) {
    parts.add('on ${isolate.displayName}');
  }
  if (record.error case final error?) {
    parts.add('${error.runtimeType}: ${lines(error.toString())}');
  }
  if (record.stackTrace case final stackTrace?) {
    for (final line in stackTrace.toString().trimRight().split('\n')) {
      parts.add(lines(line));
    }
  }
  if (record.caller case final caller?) {
    parts.add('at ${lines(caller)}');
  }

  return '${_fileTextHeading(record)} ${parts.join(single ? ' ' : '\n  │ ')}';
}

String _fileTextHeading(Record record) {
  String safe(String text) =>
      text.replaceAll('\r', r'\r').replaceAll('\n', r'\n');
  return [
    ' ${safe(record.level.name)} ',
    if (record.name != null) 'in ${safe(record.name!)}',
    record.time.toIso8601String(),
  ].join(' ');
}
