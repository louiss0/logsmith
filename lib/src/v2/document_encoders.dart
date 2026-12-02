import 'dart:convert';

import 'package:toml/toml.dart';

import 'machine_logger.dart' show machineRecordToValueTree;
import 'record.dart';

/// Encodes one event as a YAML document in a multi-document file stream.
String encodeYamlFileEvent(Record record) {
  final tree = machineRecordToValueTree(record);
  return '---\n${_yamlMapLines(tree).join('\n')}\n';
}

/// Encodes one event as a TOML array-of-tables entry.
///
/// Concatenating these frames keeps the artifact one valid TOML document:
/// each `[[event]]` header starts a new array element, and child tables bind
/// to that most recent element. TOML has no null literal, so nulls are
/// recursively omitted before encoding.
String encodeTomlFileEvent(Record record) {
  final tree = _omitNulls(machineRecordToValueTree(record));
  return TomlDocument.fromMap({
    'event': [tree],
  }).toString();
}

Object? _omitNulls(Object? value) => switch (value) {
  Map() => {
    for (final entry in value.entries)
      if (entry.value != null) entry.key: _omitNulls(entry.value),
  },
  List() => [
    for (final item in value)
      if (item != null) _omitNulls(item),
  ],
  _ => value,
};

final _yamlUnsafeInBlock = RegExp(r'[\x00-\x08\x0b-\x1f\x7f-\x9f\u2028\u2029]');
final _yamlSafeKey = RegExp(r'^[A-Za-z_][A-Za-z0-9_.-]*$');
const _yamlPlainWords = {
  'true',
  'false',
  'null',
  'yes',
  'no',
  'on',
  'off',
  '~',
};

/// Escapes a string as a YAML 1.2 double-quoted scalar. JSON escaping alone
/// is not sufficient here: YAML treats U+0085, U+2028 and U+2029 as line
/// breaks even inside quoted scalars, and C1/DEL controls must be escaped.
String _yamlDoubleQuoted(String text) {
  final out = StringBuffer('"');
  String hex(int rune) => '\\x${rune.toRadixString(16).padLeft(2, '0')}';
  for (final rune in text.runes) {
    switch (rune) {
      case 0x00:
        out.write('\\0');
      case 0x07:
        out.write('\\a');
      case 0x08:
        out.write('\\b');
      case 0x09:
        out.write('\\t');
      case 0x0A:
        out.write('\\n');
      case 0x0B:
        out.write('\\v');
      case 0x0C:
        out.write('\\f');
      case 0x0D:
        out.write('\\r');
      case 0x1B:
        out.write('\\e');
      case 0x22:
        out.write('\\"');
      case 0x5C:
        out.write('\\\\');
      case 0x85:
        out.write('\\N');
      case 0x2028:
        out.write('\\L');
      case 0x2029:
        out.write('\\P');
      case < 0x20 || >= 0x7F && <= 0x9F:
        out.write(hex(rune));
      default:
        out.writeCharCode(rune);
    }
  }
  out.write('"');
  return out.toString();
}

/// YAML map keys are strings in the record model, but YAML plain keys can
/// re-parse as booleans, nulls, numbers, or comments. Quote conservatively.
String _yamlKey(String key) {
  if (_yamlSafeKey.hasMatch(key) &&
      !_yamlPlainWords.contains(key.toLowerCase())) {
    return key;
  }
  return _yamlDoubleQuoted(key);
}

/// Returns a double-quoted scalar or a literal block scalar. Strings with
/// line-break-like or non-printable characters stay double-quoted so YAML
/// parsing does not normalize them away.
List<String> _yamlStringLines(String text) {
  if (!text.contains('\n') || _yamlUnsafeInBlock.hasMatch(text)) {
    return [_yamlDoubleQuoted(text)];
  }
  final split = text.split('\n');
  final trailingBreaks = split.reversed
      .takeWhile((line) => line.isEmpty)
      .length;
  final header = switch (trailingBreaks) {
    0 => '|-',
    1 => '|',
    _ => '|+',
  };
  final content = trailingBreaks == 0
      ? split
      : split.sublist(0, split.length - 1);
  return [header, ...content];
}

bool _yamlNeedsNestedLines(Object? value) =>
    (value is Map && value.isNotEmpty) || (value is List && value.isNotEmpty);

List<String> _yamlNodeLines(Object? value) {
  if (value is Map) return _yamlMapLines(value);
  if (value is List) return _yamlListLines(value);
  if (value is String) return _yamlStringLines(value);
  if (value == null) return const ['null'];
  if (value is num || value is bool) return [jsonEncode(value)];
  throw ArgumentError.value(value, 'value', 'not a YAML-encodable value');
}

void _appendYamlChild(
  List<String> lines,
  List<String> childLines,
  String indent,
) {
  lines.addAll(childLines.map((line) => line.isEmpty ? '' : '$indent$line'));
}

List<String> _yamlMapLines(Map<dynamic, dynamic> map) {
  if (map.isEmpty) return const ['{}'];
  final lines = <String>[];
  for (final entry in map.entries) {
    final key = _yamlKey('${entry.key}');
    final child = _yamlNodeLines(entry.value);
    if (_yamlNeedsNestedLines(entry.value)) {
      lines.add('$key:');
      _appendYamlChild(lines, child, '  ');
    } else {
      lines.add('$key: ${child.first}');
      _appendYamlChild(lines, child.skip(1).toList(growable: false), '  ');
    }
  }
  return lines;
}

List<String> _yamlListLines(List<dynamic> list) {
  if (list.isEmpty) return const ['[]'];
  final lines = <String>[];
  for (final item in list) {
    final child = _yamlNodeLines(item);
    lines.add('- ${child.first}');
    _appendYamlChild(lines, child.skip(1).toList(growable: false), '  ');
  }
  return lines;
}
