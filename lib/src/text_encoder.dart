import 'dart:convert';

import 'border_theme.dart';
import 'color.dart';
import 'duration_format.dart';
import 'logger_kind.dart';
import 'record.dart';
import 'style.dart';
import 'theme.dart';
import 'themes.dart';
import 'value_tree.dart';

final _combiningMark = RegExp(r'^\p{M}$', unicode: true);

// Wide/full-width ranges from Unicode EastAsianWidth, with the broad emoji
// blocks grouped together. Terminal Unicode rendering is ultimately target-
// dependent, but this is the standard wcwidth interpretation.
const _wideRanges = <(int, int)>[
  (0x1100, 0x115F),
  (0x231A, 0x231B),
  (0x2329, 0x232A),
  (0x23E9, 0x23EC),
  (0x23F0, 0x23F0),
  (0x23F3, 0x23F3),
  (0x25FD, 0x25FE),
  (0x2614, 0x2615),
  (0x2630, 0x2637),
  (0x2648, 0x2653),
  (0x267F, 0x267F),
  (0x268A, 0x268F),
  (0x2693, 0x2693),
  (0x26A1, 0x26A1),
  (0x26AA, 0x26AB),
  (0x26BD, 0x26BE),
  (0x26C4, 0x26C5),
  (0x26CE, 0x26CE),
  (0x26D4, 0x26D4),
  (0x26EA, 0x26EA),
  (0x26F2, 0x26F3),
  (0x26F5, 0x26F5),
  (0x26FA, 0x26FA),
  (0x26FD, 0x26FD),
  (0x2705, 0x2705),
  (0x270A, 0x270B),
  (0x2728, 0x2728),
  (0x274C, 0x274C),
  (0x274E, 0x274E),
  (0x2753, 0x2755),
  (0x2757, 0x2757),
  (0x2795, 0x2797),
  (0x27B0, 0x27B0),
  (0x27BF, 0x27BF),
  (0x2B1B, 0x2B1C),
  (0x2B50, 0x2B50),
  (0x2B55, 0x2B55),
  (0x2E80, 0x303E),
  (0x3041, 0x33FF),
  (0x3400, 0x4DBF),
  (0x4E00, 0x9FFF),
  (0xA000, 0xA4CF),
  (0xA960, 0xA97C),
  (0xAC00, 0xD7A3),
  (0xF900, 0xFAFF),
  (0xFE10, 0xFE19),
  (0xFE30, 0xFE6B),
  (0xFF01, 0xFF60),
  (0xFFE0, 0xFFE6),
  (0x16FE0, 0x16FF6),
  (0x17000, 0x18DFF),
  (0x18E00, 0x191FF),
  (0x1AFF0, 0x1AFFE),
  (0x1B000, 0x1B2FB),
  (0x1D300, 0x1D376),
  (0x1F000, 0x1FAFF),
  (0x20000, 0x3FFFD),
];

bool _inWideRange(int rune) {
  var low = 0;
  var high = _wideRanges.length;
  while (low < high) {
    final mid = (low + high) >> 1;
    final range = _wideRanges[mid];
    if (rune < range.$1) {
      high = mid;
    } else if (rune > range.$2) {
      low = mid + 1;
    } else {
      return true;
    }
  }
  return false;
}

/// Approximate terminal cell width for printable text after ANSI removal.
/// Combining marks, emoji modifiers and joiner continuations are zero-width;
/// paired regional indicators count as one wide flag glyph.
int _terminalWidth(String text) {
  var width = 0;
  var regionalHalfPending = false;
  var skipJoinedGlyph = false;
  for (final rune in stripAnsi(text).runes) {
    if (rune == 0x200D) {
      skipJoinedGlyph = true;
      continue;
    }
    if (rune < 0x20 ||
        (rune >= 0x7F && rune < 0xA0) ||
        rune == 0x200B ||
        rune == 0xFEFF ||
        (rune >= 0xE0020 && rune <= 0xE007F) ||
        (rune >= 0x1F3FB && rune <= 0x1F3FF)) {
      continue;
    }
    if (rune >= 0x0300 && _combiningMark.hasMatch(String.fromCharCode(rune))) {
      continue;
    }
    if (skipJoinedGlyph) {
      skipJoinedGlyph = false;
      continue;
    }
    if (rune >= 0x1F1E6 && rune <= 0x1F1FF) {
      if (regionalHalfPending) {
        regionalHalfPending = false;
        continue;
      }
      regionalHalfPending = true;
    } else {
      regionalHalfPending = false;
    }
    width += _inWideRange(rune) ? 2 : 1;
  }
  return width;
}

/// Truncates text to at most [maxWidth] terminal cells, reserving one cell
/// for the caller-rendered ellipsis marker. The returned text excludes the
/// marker so it can retain semantic value styling while the marker uses the
/// theme's ellipsis slot.
({String text, bool truncated}) _truncateTerminalWidth(
  String text,
  int maxWidth,
) {
  if (_terminalWidth(text) <= maxWidth) {
    return (text: text, truncated: false);
  }
  final budget = maxWidth - 1;
  final out = StringBuffer();
  var width = 0;
  var regionalHalfPending = false;
  var skipJoinedGlyph = false;
  for (final rune in stripAnsi(text).runes) {
    var cellWidth = 0;
    if (rune == 0x200D) {
      skipJoinedGlyph = true;
    } else if (rune < 0x20 ||
        (rune >= 0x7F && rune < 0xA0) ||
        rune == 0x200B ||
        rune == 0xFEFF ||
        (rune >= 0xE0020 && rune <= 0xE007F) ||
        (rune >= 0x1F3FB && rune <= 0x1F3FF) ||
        (rune >= 0x0300 &&
            _combiningMark.hasMatch(String.fromCharCode(rune)))) {
      cellWidth = 0;
    } else if (skipJoinedGlyph) {
      skipJoinedGlyph = false;
      cellWidth = 0;
    } else if (rune >= 0x1F1E6 && rune <= 0x1F1FF) {
      if (regionalHalfPending) {
        regionalHalfPending = false;
        cellWidth = 0;
      } else {
        regionalHalfPending = true;
        cellWidth = 2;
      }
    } else {
      regionalHalfPending = false;
      cellWidth = _inWideRange(rune) ? 2 : 1;
    }
    if (width + cellWidth > budget) break;
    width += cellWidth;
    out.writeCharCode(rune);
  }
  return (text: out.toString(), truncated: true);
}

final class _ScopeFacts {
  const _ScopeFacts({
    required this.path,
    required this.depth,
    this.phase,
    this.outcome,
    this.duration,
  });

  final List<String> path;
  final int depth;
  final String? phase;
  final String? outcome;
  final Duration? duration;
}

/// Extracts visual-scope membership from the reserved `logsmith.scope` object.
///
/// Returns null for records without well-formed scope membership so ordinary
/// records keep their exact existing terminal rendering.
_ScopeFacts? _scopeFactsOf(Map<String, Object?> attrs) {
  final logsmith = attrs['logsmith'];
  if (logsmith is! Map) return null;
  final scope = logsmith['scope'];
  if (scope is! Map) return null;
  final rawPath = scope['path'];
  if (rawPath is! Iterable) return null;
  final path = <String>[];
  for (final item in rawPath) {
    if (item is! String) return null;
    path.add(item);
  }
  if (path.isEmpty) return null;
  final rawDepth = scope['depth'];
  final depth = rawDepth is int && rawDepth >= 1 ? rawDepth : path.length;
  final rawPhase = scope['phase'];
  final phase = rawPhase == 'begin' || rawPhase == 'end'
      ? rawPhase as String
      : null;
  final rawOutcome = scope['outcome'];
  final outcome = rawOutcome is String ? rawOutcome : null;
  final rawDuration = scope['duration'];
  final duration = rawDuration is Duration ? rawDuration : null;
  return _ScopeFacts(
    path: path,
    depth: depth,
    phase: phase,
    outcome: outcome,
    duration: duration,
  );
}

/// Removes the reserved `logsmith.scope` payload from displayed attrs.
///
/// This omission is intentional: terminal scope presentation carries
/// membership in the breadcrumb, depth indentation, and lifecycle markers, so
/// repeating `logsmith.scope.*` as flattened attrs would duplicate the same
/// identity in the compact presentation required for append-only output.
/// Machine, logfmt, and file formats preserve structured `logsmith.scope`.
/// Other `logsmith.*` system payloads such as `logsmith.timer` keep their
/// existing rendering.
Map<String, Object?> _attrsWithoutScope(
  Map<String, Object?> attrs,
  bool hasScope,
) {
  if (!hasScope) return attrs;
  final logsmith = attrs['logsmith'];
  if (logsmith is! Map) return attrs;
  final remaining = <String, Object?>{
    for (final entry in logsmith.entries)
      if (entry.key != 'scope') '${entry.key}': entry.value,
  };
  final copy = <String, Object?>{
    for (final entry in attrs.entries)
      if (entry.key != 'logsmith') entry.key: entry.value,
  };
  if (remaining.isNotEmpty) copy['logsmith'] = remaining;
  return copy;
}

String _scopeBreadcrumb(Theme theme, List<String> path) {
  final separator = theme.connector.fallback(theme.muted).apply(' › ');
  return path
      .map(
        (label) => theme.loggerName.apply(
          label.replaceAll('\r', r'\r').replaceAll('\n', r'\n'),
        ),
      )
      .join(separator);
}

String _scopePrefix(Theme theme, _ScopeFacts facts) {
  final rule = theme.connector.fallback(theme.muted);
  final crumb = _scopeBreadcrumb(theme, facts.path);
  if (facts.phase == 'begin') {
    return '${rule.apply('──')} ${theme.emphasized.apply('begin')} '
        '$crumb ${rule.apply('──')}';
  }
  if (facts.phase == 'end') {
    final details = <String>[
      facts.outcome ?? 'unknown',
      if (facts.duration != null) formatCompactDuration(facts.duration!),
    ];
    return '${rule.apply('──')} ${theme.emphasized.apply('end')} $crumb '
        '${rule.apply('·')} ${theme.muted.apply(details.join(' · '))} '
        '${rule.apply('──')}';
  }
  final brackets = theme.brackets.fallback(theme.muted);
  return '${brackets.apply('[')}$crumb${brackets.apply(']')}';
}

/// The terminal renderer. Scalar conversion is shared with structured emitters.
class TextRecordEncoder {
  TextRecordEncoder({
    Theme? theme,
    this.maxValueLength,
    this.maxMessageLength,
    this.borderTheme,
  }) : theme = theme ?? Themes.catppuccinMocha {
    final valueLimit = maxValueLength;
    if (valueLimit != null && valueLimit < 1) {
      throw ArgumentError.value(
        valueLimit,
        'maxValueLength',
        'must be positive',
      );
    }
    final messageLimit = maxMessageLength;
    if (messageLimit != null && messageLimit < 1) {
      throw ArgumentError.value(
        messageLimit,
        'maxMessageLength',
        'must be positive',
      );
    }
  }

  final Theme theme;

  /// Maximum scalar attribute width in terminal cells, including the ellipsis
  /// marker. Null disables truncation. Machine-readable formats never
  /// truncate values.
  final int? maxValueLength;

  /// Maximum message width in terminal cells, including the ellipsis marker.
  /// Null disables message truncation.
  final int? maxMessageLength;

  /// Explicit frame glyph configuration overriding [Theme.borderTheme].
  final BorderTheme? borderTheme;
  static const supportedKinds = LoggerKinds.all;

  String encode(Record record) {
    final theme = this.theme.forVariant(this.theme.variant);
    final single = record.kind == LoggerKind.singleLine;
    String lines(String text, Style style) => text
        .replaceAll('\r', r'\r')
        .split('\n')
        .map(style.apply)
        .join(
          single
              ? r'\n'
              : '\n${theme.continuation.fallback(theme.muted).apply('  │ ')}',
        );
    final clippedMessage = maxMessageLength == null
        ? (text: record.message, truncated: false)
        : _truncateTerminalWidth(record.message, maxMessageLength!);
    var renderedMessage = lines(
      clippedMessage.text,
      theme.message.fallback(theme.emphasized),
    );
    if (clippedMessage.truncated) {
      renderedMessage += theme.ellipsis.fallback(theme.muted).apply('…');
    }
    final scopeFacts = _scopeFactsOf(record.attrs);
    if (scopeFacts != null) {
      renderedMessage = '${_scopePrefix(theme, scopeFacts)} $renderedMessage';
    }
    final displayAttrs = _attrsWithoutScope(record.attrs, scopeFacts != null);
    final parts = <String>[renderedMessage];
    final equals = theme.separator.fallback(theme.muted).apply('=');
    String value(Object? v, String key) {
      if (v is Map && v.isNotEmpty) {
        return theme.brackets.fallback(theme.muted).apply('{') +
            v.entries
                .map(
                  (e) =>
                      '${theme.attrKey.apply(e.key.toString())}$equals${value(e.value, key)}',
                )
                .join(theme.separator.fallback(theme.muted).apply(', ')) +
            theme.brackets.fallback(theme.muted).apply('}');
      }
      if (v is Iterable) {
        return theme.brackets.fallback(theme.muted).apply('[') +
            v
                .map((e) => value(e, key))
                .join(theme.separator.fallback(theme.muted).apply(', ')) +
            theme.brackets.fallback(theme.muted).apply(']');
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
      final rawText = v is Duration
          ? formatCompactDuration(v)
          : normalized is String
          ? normalized
          : jsonEncode(normalized);
      final limit = maxValueLength;
      final clipped = limit == null
          ? (text: rawText, truncated: false)
          : _truncateTerminalWidth(rawText, limit);
      final text = clipped.text;
      final override = theme.perKey[key];
      // Uri-valued attrs are hyperlinks: the hyperlink slot styles the
      // label and the URI is carried in an OSC-8 escape (stripped
      // cleanly on terminals without OSC-8 support).
      final uri = v is Uri ? v : null;
      String decorate(String styled) => uri == null
          ? styled
          : '\x1b]8;;$uri\x1b\\${theme.hyperlink.apply(styled)}'
                '\x1b]8;;\x1b\\';
      String finish(String styled) => clipped.truncated
          ? styled + theme.ellipsis.fallback(theme.muted).apply('…')
          : styled;
      return finish(
        override != null
            ? decorate(lines(text, override))
            : lines(text, const Style())
                  .split('\n')
                  .map(
                    (line) =>
                        decorate(theme.attrValue.apply(typed.apply(line))),
                  )
                  .join('\n'),
      );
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

    if (displayAttrs.isNotEmpty) {
      parts.add(theme.connector.fallback(theme.muted).apply('with'));
    }
    for (final e in displayAttrs.entries) {
      append(e.key, e.value);
    }
    if (record.isolate case final isolate?) {
      parts.add(
        '${theme.connector.fallback(theme.muted).apply('on')} '
        '${theme.isolate.fallback(theme.muted).apply(isolate.displayName)}',
      );
    }
    if (record.error case final error?) {
      parts.add(
        '${theme.error.type.fallback(theme.emphasized).apply(error.runtimeType.toString())}'
        '${theme.error.border.apply(': ')}${lines(error.toString(), theme.error.message)}',
      );
    }
    if (record.stackTrace case final stack?) {
      final frame = RegExp(r'^(#\d+)\s+(.+?)\s+\((.+)\)$');
      for (final line in stack.toString().trimRight().split('\n')) {
        final match = frame.firstMatch(line);
        if (match == null) {
          parts.add(lines(line, theme.error.note.fallback(theme.muted)));
        } else {
          parts.add(
            '${theme.error.gutter.fallback(theme.muted).apply(theme.lineGutter.fallback(theme.muted).apply(match[1]!))} '
            '${theme.error.frameFunction.apply(match[2]!)} '
            '${theme.connector.fallback(theme.muted).apply('at')} '
            '${theme.error.frameLocation.apply(match[3]!)}',
          );
        }
      }
    }
    if (record.caller case final caller?) {
      parts.add(
        '${theme.connector.fallback(theme.muted).apply('at')} ${lines(caller, theme.caller.fallback(theme.muted))}',
      );
    }
    final body = parts.join(
      single
          ? ' '
          : '\n${theme.continuation.fallback(theme.muted).apply('  │ ')}',
    );
    final encoded = record.kind == LoggerKind.boxed
        ? renderFrame(record, body, theme: theme, borderTheme: borderTheme)
        : '${textHeading(record, theme)} $body';
    final indent = scopeFacts == null || scopeFacts.depth <= 1
        ? ''
        : '  ' * (scopeFacts.depth - 1);
    if (indent.isEmpty) return encoded;
    return encoded.split('\n').map((line) => '$indent$line').join('\n');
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
      '${theme.connector.fallback(theme.muted).apply('in')} ${theme.loggerName.apply(safe(record.name!))}',
    theme.timestamp.fallback(theme.muted).apply(record.time.toIso8601String()),
  ].join(' ');
}

/// Full frame with an ANSI-aware width and the border theme's eight glyphs.
String renderFrame(
  Record record,
  String body, {
  Theme? theme,
  BorderTheme? borderTheme,
}) {
  final t = theme ?? Themes.catppuccinMocha;
  final border = borderTheme ?? t.borderTheme;
  final style = t.borderFor(record.level);
  final heading = ' ${textHeading(record, t)} ';
  int width(String s) => _terminalWidth(s);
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
