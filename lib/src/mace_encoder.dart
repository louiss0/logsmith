import 'logger_kind.dart';
import 'record.dart';
import 'value_tree.dart';

/// Mace encoder over the shared structured record tree.
///
/// Each emitted record is one complete Mace document — a bare
/// `{ key: value }` output record, valid without directives (output mode
/// defaults to `data`). Mace is one-record-per-file with no stream syntax,
/// so a log stream is an application-level **"Mace-lines"** framing: one
/// record per entry, emitted by the [Emitter] facade. `singleLine` records
/// emit compact one-line documents (each line stays a valid Mace file);
/// `multiline` and `boxed` emit the canonical print — sorted keys, 2-space
/// indents, double-quoted strings, no trailing comma — with `"""block"""`
/// strings for values containing newlines.
///
/// Mace has no `null` value (only a top-level omission marker), so absent
/// keys are omitted and nested `null`s are dropped. Empty nested records
/// are invalid in data mode without a schema, so they are omitted too.
/// Keys are sanitized to letter-led identifiers (see [sanitizeKey]);
/// `$(` inside double-quoted strings is escaped as `$(` because it
/// would otherwise open an interpolation. Non-finite numbers have no Mace
/// literal — the value tree already degrades them to the strings `"NaN"`,
/// `"Infinity"` and `"-Infinity"` (the YAML-importer precedent), which
/// this encoder emits as strings.
class MaceRecordEncoder {
  const MaceRecordEncoder();

  static const supportedKinds = {
    LoggerKind.singleLine,
    LoggerKind.multiline,
    LoggerKind.boxed,
  };

  /// Globally reserved words that can never be field names (Mace spec §3.1).
  static const _reserved = {
    'from', 'import', 'bind', 'alias', 'schema', 'gen_doc', 'schema_doc',
    'array', 'record', 'fusion', 'variant', 'choice', 'match', 'string',
    'int', 'float', 'hex_int', 'hex_float', 'boolean', 'true', 'false',
    'null',
  };

  static final _validIdentifier = RegExp(
    r'^\p{L}[\p{L}\p{N}\p{M}_]*(-[\p{L}\p{N}\p{M}_]+)*$',
    unicode: true,
  );
  static final _identifierPart = RegExp(
    r'[\p{L}\p{N}\p{M}_]',
    unicode: true,
  );

  String encode(Record record) {
    if (!supportedKinds.contains(record.kind)) {
      throw UnsupportedError('mace does not support ${record.kind.name}');
    }
    final pretty = record.kind != LoggerKind.singleLine;
    return _record(recordToValueTree(record), 0, pretty, isRoot: true);
  }

  /// Sanitizes [key] into a letter-led Mace identifier.
  ///
  /// Valid letter-led identifiers (letters, digits, marks, `_`, with
  /// `-`-joined segments) that are not reserved words pass through
  /// unchanged. Otherwise each run of invalid characters collapses to a
  /// single `_`, leading non-letters are stripped (falling back to a `k_`
  /// prefix when no letter survives), and reserved words gain a `_`
  /// suffix. Sanitization does not normalize unicode — logsmith assumes
  /// NFC input, which Mace identifier equality also assumes.
  static String sanitizeKey(String key) {
    if (_validIdentifier.hasMatch(key) && !_reserved.contains(key)) {
      return key;
    }
    var out = StringBuffer();
    var pendingUnderscore = false;
    for (final rune in key.runes) {
      final char = String.fromCharCode(rune);
      if (_identifierPart.hasMatch(char)) {
        if (pendingUnderscore && out.isNotEmpty) out.write('_');
        pendingUnderscore = false;
        out.write(char);
      } else if (char == '-') {
        // Hyphens are only legal between segments; collapse to `_` runs
        // with other separators.
        pendingUnderscore = true;
      } else {
        pendingUnderscore = true;
      }
    }
    var name = out.toString();
    // Must start with a Unicode letter: drop leading `_`/`-`, and if a
    // digit still leads, keep the name behind a `k_` prefix.
    name = name.replaceFirst(RegExp('^[-_]+'), '');
    if (name.isEmpty) return 'k';
    if (!RegExp('^\\p{L}', unicode: true).hasMatch(name)) name = 'k_$name';
    if (_reserved.contains(name)) name = '${name}_';
    return name;
  }

  /// Builds a record's fields: sorted, sanitized, nulls/empty-maps dropped,
  /// and collisions after sanitization resolved with `_2`, `_3`, …
  List<MapEntry<String, Object?>> _fields(Map<String, Object?> map) {
    final sanitized = <String, String>{};
    final fields = <MapEntry<String, Object?>>[];
    for (final entry in map.entries) {
      final value = entry.value;
      if (value == null) continue;
      // An empty (or recursively all-empty) nested record is invalid Mace
      // in data mode without an output schema — omit it.
      if (value is Map<String, Object?> && _isEmptyRecord(value)) {
        continue;
      }
      var name = sanitizeKey(entry.key);
      var candidate = name;
      var i = 2;
      while (sanitized.containsKey(candidate)) {
        candidate = '${name}_${i++}';
      }
      sanitized[candidate] = entry.key;
      fields.add(MapEntry(candidate, value));
    }
    fields.sort((a, b) => a.key.compareTo(b.key));
    return fields;
  }

  static bool _isEmptyRecord(Map<String, Object?> map) => map.values.every(
    (v) => v == null || (v is Map<String, Object?> && _isEmptyRecord(v)),
  );

  String _record(
    Map<String, Object?> map,
    int depth,
    bool pretty, {
    bool isRoot = false,
  }) {
    final fields = _fields(map);
    if (fields.isEmpty) return '{}';
    if (!pretty) {
      return '{ ${fields.map((e) => '${e.key}: ${_value(e.value, depth, pretty)}').join(', ')} }';
    }
    final indent = '  ' * (depth + 1);
    final closing = '  ' * depth;
    final lines = [
      for (final e in fields)
        '$indent${e.key}: ${_value(e.value, depth + 1, pretty)}',
    ];
    return '{\n${lines.join(',\n')}\n$closing}';
  }

  String _value(Object? value, int depth, bool pretty) => switch (value) {
    String() => _quote(value, pretty),
    bool() || int() => '$value',
    double() => _float(value),
    List() => _list(value, depth, pretty),
    Map<String, Object?>() => _record(value, depth, pretty),
    _ => _quote('$value', pretty),
  };

  String _list(List<Object?> list, int depth, bool pretty) {
    final items = [
      for (final item in list)
        if (item != null) _value(item, depth, pretty),
    ];
    if (items.isEmpty) return '[]';
    final inline = '[${items.join(', ')}]';
    // Keep arrays inline unless a nested element is itself multi-line.
    if (!pretty || !inline.contains('\n')) return inline;
    final indent = '  ' * (depth + 1);
    final closing = '  ' * depth;
    return '[\n${items.map((i) => '$indent$i').join(',\n')}\n$closing]';
  }

  /// Double-quoted string with the Mace escape set (`\\`, `\"`, `\n`, `\r`,
  /// `\t`, `\uXXXX`); a literal `$(` is escaped as `$(` to block
  /// interpolation. In pretty mode strings containing newlines emit as
  /// `"""block"""` literals instead.
  String _quote(String value, bool pretty) {
    if (pretty && value.contains('\n')) {
      return '"""${_escape(value, block: true)}"""';
    }
    return '"${_escape(value)}"';
  }

  String _escape(String value, {bool block = false}) {
    final out = StringBuffer();
    for (var i = 0; i < value.length; i++) {
      final code = value.codeUnitAt(i);
      final char = value[i];
      if (char == r'$' && i + 1 < value.length && value[i + 1] == '(') {
        // `$(` opens interpolation and there is no `$` escape — emit the
        // dollar as $( per the canonical hazard mitigation.
        out.write('\\u0024');
        continue;
      }
      if (block && char == '\n') {
        out.write('\n');
        continue;
      }
      switch (char) {
        case '\\':
          out.write('\\\\');
        case '"':
          out.write('\\"');
        case '\n':
          out.write('\\n');
        case '\r':
          out.write('\\r');
        case '\t':
          out.write('\\t');
        default:
          if (code < 0x20 || code == 0x7f) {
            out.write('\\u${code.toRadixString(16).padLeft(4, '0')}');
          } else {
            out.write(char);
          }
      }
    }
    return out.toString();
  }

  /// Shortest fixed-point decimal that round-trips, always with a
  /// fractional part (Mace has no exponent notation and `250` re-parses
  /// as int). Non-finite values can't occur post value-tree, but degrade
  /// to their documented string fallback defensively.
  String _float(double value) {
    if (!value.isFinite) return '"$value"';
    var text = value.toString();
    if (text.contains('e') || text.contains('E')) {
      text = _expandExponent(text);
    }
    return text.contains('.') ? text : '$text.0';
  }

  static final _exponential = RegExp(r'^(-?)(\d+)(?:\.(\d+))?[eE]\+?(-?\d+)$');

  String _expandExponent(String text) {
    final m = _exponential.firstMatch(text)!;
    final sign = m[1]!;
    final digits = m[2]! + (m[3] ?? '');
    final point = m[2]!.length + int.parse(m[4]!);
    if (point <= 0) {
      return '${sign}0.${'0' * -point}$digits';
    }
    if (point >= digits.length) {
      return '$sign$digits${'0' * (point - digits.length)}.0';
    }
    return '$sign${digits.substring(0, point)}.${digits.substring(point)}';
  }
}
