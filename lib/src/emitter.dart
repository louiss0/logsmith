import 'dart:convert';

import 'package:toml/toml.dart';

import 'logger_kind.dart';
import 'mace_encoder.dart';
import 'record.dart';
import 'value_tree.dart';
import 'text_encoder.dart';
import 'theme.dart';
import 'themes.dart';

export 'text_encoder.dart' show TextRecordEncoder;

/// Format facade. Each method can be passed directly to a handler.
///
/// Per-format encoders own rendering options and supported kinds; additional
/// formats can share the internal record-to-value-tree conversion.
class Emitter {
  const Emitter();

  /// Themed terminal output for every logger kind.
  ///
  /// When [maxValueLength] is set, scalar attribute values are truncated to
  /// that many terminal cells, including the ellipsis marker. The limit is
  /// terminal-only; structured formats always retain complete values.
  String text(Record record, {Theme? theme, int? maxValueLength}) =>
      TextRecordEncoder(
        theme: theme ?? Themes.catppuccinMocha,
        maxValueLength: maxValueLength,
      ).encode(record);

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
  /// Boxed records use the border frame, themed like [text] via [theme].
  String logfmt(Record record, {Theme? theme}) =>
      LogfmtRecordEncoder(theme: theme).encode(record);

  /// YAML document; multiline/boxed strings use `|` block scalars.
  String yaml(Record record) => const YamlRecordEncoder().encode(record);

  /// TOML document; multiline/boxed strings use `"""` multiline strings.
  String toml(Record record) => const TomlRecordEncoder().encode(record);
}

/// JSON encoder over the shared structured record tree.
class JsonRecordEncoder {
  const JsonRecordEncoder({this.indent});

  static const supportedKinds = LoggerKinds.all;

  /// Number of spaces per indentation level; null emits compact JSON.
  final int? indent;

  String encode(Record record) {
    final width = indent;
    if (width != null && width < 0) {
      throw ArgumentError.value(width, 'indent', 'must be nonnegative');
    }
    return JsonEncoder.withIndent(
      width == null ? null : ' ' * width,
    ).convert(recordToValueTree(record));
  }
}

/// Logfmt encoder. Maps use dotted keys; lists use compact JSON values.
///
/// Empty maps are retained as `{}` (except the empty attrs container).
/// Quoting uses JSON escapes, with literal newline continuations for multiline
/// records. Boxed records use the same themed frame as the text encoder.
class LogfmtRecordEncoder {
  const LogfmtRecordEncoder({this.theme});

  static const supportedKinds = LoggerKinds.all;

  /// Theme for the boxed border frame (defaults to catppuccin mocha,
  /// like [TextRecordEncoder]); irrelevant for other kinds.
  final Theme? theme;

  String encode(Record record) {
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
    final body = parts.join(' ');
    return record.kind == LoggerKind.boxed
        ? renderFrame(record, body, theme: theme ?? Themes.catppuccinMocha)
        : body;
  }

  static final _needsQuotes = RegExp(r'[\s="\\\x00-\x1f\x7f]');

  String _quote(String value, LoggerKind kind) {
    if (value.isNotEmpty && !_needsQuotes.hasMatch(value)) return value;
    if (kind != LoggerKind.singleLine && value.contains('\n')) {
      final lines = value.split('\n').map((line) {
        final quoted = jsonEncode(line);
        return quoted.substring(1, quoted.length - 1);
      });
      return '"${lines.join('\n  │ ')}"';
    }
    return jsonEncode(value);
  }
}

/// Escapes real newlines as literal `\n` sequences so single-line records
/// produce quoted single-line scalars instead of block/multiline forms.
Object? _escapeNewlinesForSingleLine(Object? value, LoggerKind kind) {
  if (kind != LoggerKind.singleLine) return value;
  return switch (value) {
    String() => value.replaceAll('\n', r'\n'),
    Map() => <String, Object?>{
      for (final entry in value.entries)
        '${entry.key}': _escapeNewlinesForSingleLine(entry.value, kind),
    },
    List() => [
      for (final item in value) _escapeNewlinesForSingleLine(item, kind),
    ],
    _ => value,
  };
}

/// Drops null values recursively; TOML has no null literal, so absent
/// attributes are omitted rather than encoded.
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

/// YAML encoder over the shared structured record tree.
///
/// Multiline and boxed kinds pass newlines through so strings render as `|`
/// block scalars; [LoggerKind.singleLine] escapes newlines first so every
/// string stays a quoted scalar on one line. The emitter is local because
/// attribute keys are arbitrary strings and must be quoted faithfully —
/// plain YAML keys such as `true`, `123`, `#hash`, or the empty string
/// otherwise re-parse as non-string keys or comments.
class YamlRecordEncoder {
  const YamlRecordEncoder();

  static const supportedKinds = LoggerKinds.all;

  String encode(Record record) {
    final tree =
        _escapeNewlinesForSingleLine(recordToValueTree(record), record.kind)!
            as Map<String, Object?>;
    return '${_yamlMapLines(tree).join('\n')}\n';
  }
}

/// TOML encoder over the shared structured record tree.
///
/// `package:toml`'s `TomlDocument.fromMap` emits `"""` multiline basic (or
/// `'''` literal) strings automatically for strings containing newlines, so
/// multiline and boxed kinds pass the tree through untouched;
/// [LoggerKind.singleLine] escapes newlines first. TOML has no null literal,
/// so null attributes are omitted.
class TomlRecordEncoder {
  const TomlRecordEncoder();

  static const supportedKinds = LoggerKinds.all;

  String encode(Record record) {
    final tree = _omitNulls(
      _escapeNewlinesForSingleLine(recordToValueTree(record), record.kind),
    );
    return TomlDocument.fromMap(tree! as Map).toString();
  }
}
