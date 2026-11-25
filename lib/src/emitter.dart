import 'dart:convert';

import 'package:toml/toml.dart';
import 'package:yaml_writer/yaml_writer.dart';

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
  String text(Record record, {Theme? theme}) =>
      TextRecordEncoder(theme: theme ?? Themes.catppuccinMocha).encode(record);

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

  /// YAML document; multiline/boxed strings use `|` block scalars.
  String yaml(Record record) => const YamlRecordEncoder().encode(record);

  /// TOML document; multiline/boxed strings use `"""` multiline strings.
  String toml(Record record) => const TomlRecordEncoder().encode(record);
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
/// records. Boxed records use the same themed frame as the text encoder.
class LogfmtRecordEncoder {
  const LogfmtRecordEncoder();

  static const supportedKinds = {
    LoggerKind.singleLine,
    LoggerKind.multiline,
    LoggerKind.boxed,
  };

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
    return record.kind == LoggerKind.boxed ? renderFrame(record, body, theme: Themes.catppuccinMocha) : body;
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
    Map() => {
      for (final entry in value.entries)
        entry.key: _escapeNewlinesForSingleLine(entry.value, kind),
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

/// YAML encoder over the shared structured record tree.
///
/// `package:yaml_writer` emits `|`/`-` block scalars automatically for
/// strings containing newlines, so multiline and boxed kinds pass the tree
/// through untouched; [LoggerKind.singleLine] escapes newlines first so
/// every string stays a quoted scalar on one line.
class YamlRecordEncoder {
  const YamlRecordEncoder();

  static const supportedKinds = {
    LoggerKind.singleLine,
    LoggerKind.multiline,
    LoggerKind.boxed,
  };

  String encode(Record record) {
    if (!supportedKinds.contains(record.kind)) {
      throw UnsupportedError('yaml does not support ${record.kind.name}');
    }
    return YamlWriter().write(
      _escapeNewlinesForSingleLine(
        recordToValueTree(record),
        record.kind,
      ),
    );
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

  static const supportedKinds = {
    LoggerKind.singleLine,
    LoggerKind.multiline,
    LoggerKind.boxed,
  };

  String encode(Record record) {
    if (!supportedKinds.contains(record.kind)) {
      throw UnsupportedError('toml does not support ${record.kind.name}');
    }
    final tree = _omitNulls(
      _escapeNewlinesForSingleLine(
        recordToValueTree(record),
        record.kind,
      ),
    );
    return TomlDocument.fromMap(tree! as Map).toString();
  }
}
