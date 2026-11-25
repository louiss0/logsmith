import 'dart:convert';

import 'border_theme.dart';
import 'color.dart';
import 'logger_kind.dart';
import 'record.dart';
import 'style.dart';
import 'theme.dart';
import 'themes.dart';
import 'value_tree.dart';

/// The terminal renderer. Scalar conversion is shared with structured emitters.
class TextRecordEncoder {
  TextRecordEncoder({Theme? theme}) : theme = theme ?? Themes.catppuccinMocha;
  final Theme theme;
  static const supportedKinds = LoggerKinds.all;

  String encode(Record record) {
    final theme = this.theme.forVariant(this.theme.variant);
    final single = record.kind == LoggerKind.singleLine;
    String lines(String text, Style style) => text
        .replaceAll('\r', r'\r')
        .split('\n')
        .map(style.apply)
        .join(single ? r'\n' : '\n${theme.continuation.apply('  │ ')}');
    final parts = <String>[lines(record.message, theme.message)];
    final equals = theme.separator.apply('=');
    String value(Object? v, String key) {
      if (v is Map && v.isNotEmpty) {
        return theme.brackets.apply('{') +
            v.entries
                .map(
                  (e) =>
                      '${theme.attrKey.apply(e.key.toString())}$equals${value(e.value, key)}',
                )
                .join(theme.separator.apply(', ')) +
            theme.brackets.apply('}');
      }
      if (v is Iterable) {
        return theme.brackets.apply('[') +
            v.map((e) => value(e, key)).join(theme.separator.apply(', ')) +
            theme.brackets.apply(']');
      }
      final typed = switch (v) {
        null => theme.value.nullValue,
        num() => theme.value.number,
        bool() => theme.value.boolean,
        Uri() => theme.value.url,
        Duration() => theme.value.duration,
        _ => theme.value.string,
      };
      final normalized = valueToTree(v);
      final text = normalized is String ? normalized : jsonEncode(normalized);
      final override = theme.perKey[key];
      // Uri-valued attrs are hyperlinks: the hyperlink slot styles the
      // label and the URI is carried in an OSC-8 escape (stripped
      // cleanly on terminals without OSC-8 support).
      final uri = v is Uri ? v : null;
      String decorate(String styled) => uri == null
          ? styled
          : '\x1b]8;;$uri\x1b\\${theme.hyperlink.apply(styled)}'
                '\x1b]8;;\x1b\\';
      return override != null
          ? decorate(lines(text, override))
          : lines(text, const Style())
                .split('\n')
                .map(
                  (line) => decorate(theme.attrValue.apply(typed.apply(line))),
                )
                .join('\n');
    }

    void append(String key, Object? v) {
      if (v is Map && v.isNotEmpty) {
        for (final e in v.entries) {
          append('$key.${e.key}', e.value);
        }
      } else {
        parts.add('${lines(key, theme.attrKey)}$equals${value(v, key)}');
      }
    }

    if (record.attrs.isNotEmpty) {
      parts.add(theme.connector.apply('with'));
    }
    for (final e in record.attrs.entries) {
      append(e.key, e.value);
    }
    if (record.error case final error?) {
      parts.add(
        '${theme.error.type.apply(error.runtimeType.toString())}'
        '${theme.error.border.apply(': ')}${lines(error.toString(), theme.error.message)}',
      );
    }
    if (record.stackTrace case final stack?) {
      final frame = RegExp(r'^(#\d+)\s+(.+?)\s+\((.+)\)$');
      for (final line in stack.toString().trimRight().split('\n')) {
        final match = frame.firstMatch(line);
        if (match == null) {
          parts.add(lines(line, theme.error.note));
        } else {
          parts.add(
            '${theme.error.gutter.apply(theme.lineGutter.apply(match[1]!))} '
            '${theme.error.frameFunction.apply(match[2]!)} '
            '${theme.connector.apply('at')} '
            '${theme.error.frameLocation.apply(match[3]!)}',
          );
        }
      }
    }
    if (record.caller case final caller?) {
      parts.add(
        '${theme.connector.apply('at')} ${lines(caller, theme.caller)}',
      );
    }
    final body = parts.join(
      single ? ' ' : '\n${theme.continuation.apply('  │ ')}',
    );
    if (record.kind == LoggerKind.boxed) {
      return renderFrame(record, body, theme: theme);
    }
    return '${textHeading(record, theme)} $body';
  }
}

/// Shared heading for text and framed logfmt output.
String textHeading(Record record, Theme theme) {
  String safe(String text) =>
      text.replaceAll('\r', r'\r').replaceAll('\n', r'\n');
  final badge = theme.badgeFor(record.level);
  final padding = ' ' * badge.padding;
  final glyph = badge.glyph.isEmpty
      ? ''
      : '${theme.levelGlyph.apply(badge.glyph)} ';
  return [
    badge.border.apply(
      badge.style.apply('$padding$glyph${safe(badge.label!)}$padding'),
    ),
    if (record.name != null)
      '${theme.connector.apply('in')} ${theme.loggerName.apply(safe(record.name!))}',
    theme.timestamp.apply(record.time.toIso8601String()),
  ].join(' ');
}

/// Full frame with an ANSI-aware width and the border theme's eight glyphs.
String renderFrame(
  Record record,
  String body, {
  Theme? theme,
}) {
  final t = theme ?? Themes.catppuccinMocha;
  final border = t.borderTheme;
  final style = t.borderFor(record.level);
  final heading = ' ${textHeading(record, t)} ';
  int width(String s) => stripAnsi(s).runes.length;
  final lines = body.split('\n');
  var inner = width(heading) + 2;
  for (final line in lines) {
    if (width(line) + 2 > inner) inner = width(line) + 2;
  }
  final remaining = inner - width(heading);
  final left = switch (border.headingPlacement) {
    HeadingPlacement.left => 1,
    HeadingPlacement.center => remaining ~/ 2,
    HeadingPlacement.right => remaining - 1,
  };
  return [
    '${style.apply(border.topLeft + border.horizontal * left)}$heading'
        '${style.apply(border.horizontal * (remaining - left) + border.topRight)}',
    for (final line in lines)
      '${style.apply(border.vertical)} $line${' ' * (inner - width(line) - 1)}${style.apply(border.rightVertical)}',
    style.apply(
      border.bottomLeft + border.bottomHorizontal * inner + border.bottomRight,
    ),
  ].join('\n');
}
