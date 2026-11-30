import 'package:logsmith/logsmith.dart';

/// Applies theme-aware terminal colors to the generated structured-data
/// examples. This is deliberately display-only: [stripAnsi] of the result is
/// exactly the emitter's original output.
String highlightConfig(String source, String format, Theme theme) {
  return switch (format) {
    'json' => _highlightJsonLike(source, theme, mace: false),
    'mace' => _highlightJsonLike(source, theme, mace: true),
    'toml' => _highlightToml(source, theme),
    'yaml' => _highlightYaml(source, theme),
    _ => source,
  };
}

bool _isWhitespace(String char) =>
    char == ' ' || char == '\t' || char == '\n' || char == '\r';

bool _isIdentifierStart(String char) =>
    RegExp(r'[\p{L}_]', unicode: true).hasMatch(char);

bool _isIdentifierPart(String char) =>
    RegExp(r'[\p{L}\p{N}_-]', unicode: true).hasMatch(char);

bool _isDigit(String char) =>
    char.codeUnitAt(0) >= 48 && char.codeUnitAt(0) <= 57;

int _scanQuoted(String source, int start, String quote) {
  var index = start + 1;
  var escaped = false;
  while (index < source.length) {
    final char = source[index];
    if (!escaped && char == quote) return index;
    if (quote == "'") {
      index++;
      continue;
    }
    if (!escaped && char == r'\') {
      escaped = true;
    } else {
      escaped = false;
    }
    index++;
  }
  return source.length - 1;
}

int _scanNumber(String source, int start) {
  var index = start;
  if (source[index] == '-') index++;
  while (index < source.length &&
      (_isDigit(source[index]) || source[index] == '_')) {
    index++;
  }
  if (index + 1 < source.length &&
      source[index] == '.' &&
      _isDigit(source[index + 1])) {
    index++;
    while (index < source.length &&
        (_isDigit(source[index]) || source[index] == '_')) {
      index++;
    }
  }
  if (index < source.length && (source[index] == 'e' || source[index] == 'E')) {
    var end = index + 1;
    if (end < source.length && (source[end] == '+' || source[end] == '-')) {
      end++;
    }
    if (end < source.length && _isDigit(source[end])) {
      index = end;
      while (index < source.length && _isDigit(source[index])) {
        index++;
      }
    }
  }
  return index - 1;
}

String _highlightJsonLike(String source, Theme theme, {required bool mace}) {
  final out = StringBuffer();
  var index = 0;
  while (index < source.length) {
    final char = source[index];
    if (_isWhitespace(char)) {
      out.write(char);
      index++;
      continue;
    }
    if (mace && source.startsWith('"""', index)) {
      final close = source.indexOf('"""', index + 3);
      final end = close == -1 ? source.length : close + 3;
      out.write(theme.value.string.apply(source.substring(index, end)));
      index = end;
      continue;
    }
    if (char == '"') {
      final end = _scanQuoted(source, index, '"');
      final token = source.substring(index, end + 1);
      var after = end + 1;
      while (after < source.length && _isWhitespace(source[after])) {
        after++;
      }
      final isJsonKey = !mace && after < source.length && source[after] == ':';
      out.write((isJsonKey ? theme.attrKey : theme.value.string).apply(token));
      index = end + 1;
      continue;
    }
    if (_isIdentifierStart(char)) {
      var end = index + 1;
      while (end < source.length && _isIdentifierPart(source[end])) {
        end++;
      }
      final token = source.substring(index, end);
      var after = end;
      while (after < source.length && _isWhitespace(source[after])) {
        after++;
      }
      final style = switch (token) {
        'true' || 'false' => theme.value.boolean,
        'null' => theme.value.nullValue,
        _ when after < source.length && source[after] == ':' => theme.attrKey,
        _ => theme.attrValue,
      };
      out.write(style.apply(token));
      index = end;
      continue;
    }
    if (_isDigit(char) ||
        (char == '-' &&
            index + 1 < source.length &&
            _isDigit(source[index + 1]))) {
      final end = _scanNumber(source, index);
      out.write(theme.value.number.apply(source.substring(index, end + 1)));
      index = end + 1;
      continue;
    }
    if ('{}[]'.contains(char)) {
      out.write(theme.brackets.apply(char));
    } else if (':,'.contains(char)) {
      out.write(theme.separator.apply(char));
    } else {
      out.write(char);
    }
    index++;
  }
  return out.toString();
}

String _highlightToml(String source, Theme theme) {
  final lines = source.split('\n');
  final out = StringBuffer();
  var inTripleString = false;

  for (var lineIndex = 0; lineIndex < lines.length; lineIndex++) {
    final line = lines[lineIndex];
    if (lineIndex > 0) out.write('\n');

    if (inTripleString) {
      final close = line.indexOf("'''");
      if (close == -1) {
        out.write(theme.value.string.apply(line));
        continue;
      }
      out.write(theme.value.string.apply(line.substring(0, close + 3)));
      out.write(_highlightTomlLine(line.substring(close + 3), theme));
      inTripleString = false;
      continue;
    }

    final section = RegExp(r'^(\s*)\[(.+?)\](\s*)$').firstMatch(line);
    if (section != null) {
      out
        ..write(section.group(1))
        ..write(theme.brackets.apply('['))
        ..write(theme.attrKey.apply(section.group(2)!))
        ..write(theme.brackets.apply(']'))
        ..write(section.group(3));
      continue;
    }

    final tripleStart = line.indexOf("'''");
    if (tripleStart != -1) {
      final afterStart = tripleStart + 3;
      final close = line.indexOf("'''", afterStart);
      out.write(_highlightTomlLine(line.substring(0, tripleStart), theme));
      if (close == -1) {
        out.write(theme.value.string.apply(line.substring(tripleStart)));
        inTripleString = true;
      } else {
        out.write(
          theme.value.string.apply(line.substring(tripleStart, close + 3)),
        );
        out.write(_highlightTomlLine(line.substring(close + 3), theme));
      }
      continue;
    }

    out.write(_highlightTomlLine(line, theme));
  }
  return out.toString();
}

String _highlightTomlLine(String line, Theme theme) {
  final out = StringBuffer();
  var index = 0;
  while (index < line.length) {
    final char = line[index];
    if (char == ' ' || char == '\t') {
      out.write(char);
      index++;
      continue;
    }
    if (char == "'" || char == '"') {
      final end = _scanQuoted(line, index, char);
      out.write(theme.value.string.apply(line.substring(index, end + 1)));
      index = end + 1;
      continue;
    }
    if (_isDigit(char) ||
        (char == '-' && index + 1 < line.length && _isDigit(line[index + 1]))) {
      final end = _scanNumber(line, index);
      out.write(theme.value.number.apply(line.substring(index, end + 1)));
      index = end + 1;
      continue;
    }
    if (_isIdentifierStart(char)) {
      var end = index + 1;
      while (end < line.length && _isIdentifierPart(line[end])) {
        end++;
      }
      final token = line.substring(index, end);
      var after = end;
      while (after < line.length &&
          (line[after] == ' ' || line[after] == '\t')) {
        after++;
      }
      final style = switch (token) {
        'true' || 'false' => theme.value.boolean,
        _ when after < line.length && line[after] == '=' => theme.attrKey,
        _ => theme.attrValue,
      };
      out.write(style.apply(token));
      index = end;
      continue;
    }
    if ('{}[]'.contains(char)) {
      out.write(theme.brackets.apply(char));
    } else if ('=.,'.contains(char)) {
      out.write(theme.separator.apply(char));
    } else {
      out.write(char);
    }
    index++;
  }
  return out.toString();
}

String _highlightYaml(String source, Theme theme) {
  final lines = source.split('\n');
  var blockParentIndent = -1;
  final highlighted = <String>[];

  for (final line in lines) {
    final indent = line.length - line.trimLeft().length;
    final trimmed = line.trimLeft();
    if (blockParentIndent >= 0) {
      if (trimmed.isNotEmpty && indent <= blockParentIndent) {
        blockParentIndent = -1;
      } else {
        highlighted.add(theme.value.string.apply(line));
        continue;
      }
    }

    if (trimmed.isEmpty) {
      highlighted.add(line);
      continue;
    }

    final listItem = RegExp(r'^(\s*-\s+)(.*)$').firstMatch(line);
    if (listItem != null) {
      final marker = listItem.group(1)!;
      final rest = listItem.group(2)!;
      highlighted.add(
        '${marker.replaceFirst('-', theme.separator.apply('-'))}'
        '${_highlightYamlScalar(rest, theme)}',
      );
      continue;
    }

    final key = RegExp(r'^(\s*)([A-Za-z0-9_-]+):(.*)$').firstMatch(line);
    if (key != null) {
      final rest = key.group(3)!;
      final scalar = rest.trim();
      final buffer = StringBuffer()
        ..write(key.group(1))
        ..write(theme.attrKey.apply(key.group(2)!))
        ..write(theme.separator.apply(':'))
        ..write(_highlightYamlScalar(rest, theme));
      if (scalar.startsWith('|') || scalar.startsWith('>')) {
        blockParentIndent = indent;
      }
      highlighted.add(buffer.toString());
      continue;
    }

    highlighted.add(_highlightYamlScalar(line, theme));
  }
  return highlighted.join('\n');
}

String _highlightYamlScalar(String text, Theme theme) {
  final out = StringBuffer();
  var index = 0;
  while (index < text.length) {
    final char = text[index];
    if (char == ' ' || char == '\t') {
      out.write(char);
      index++;
      continue;
    }
    if (char == "'" || char == '"') {
      final end = _scanQuoted(text, index, char);
      out.write(theme.value.string.apply(text.substring(index, end + 1)));
      index = end + 1;
      continue;
    }
    final rest = text.substring(index);
    if (rest == 'true' || rest == 'false') {
      out.write(theme.value.boolean.apply(rest));
      break;
    }
    if (rest == 'null' || rest == '~') {
      out.write(theme.value.nullValue.apply(rest));
      break;
    }
    if (RegExp(r'^-?[0-9][0-9_]*(?:\.[0-9_]+)?$').hasMatch(rest)) {
      out.write(theme.value.number.apply(rest));
      break;
    }
    if (rest == '|-' || rest == '|' || rest == '>-' || rest == '>') {
      out.write(theme.muted.apply(rest));
      break;
    }
    out.write(char);
    index++;
  }
  return out.toString();
}
