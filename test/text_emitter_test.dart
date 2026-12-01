import 'package:logsmith/logsmith.dart';
import 'package:test/test.dart';

Record sample(LoggerKind kind, {String message = 'hello\nworld'}) => Record(
  time: DateTime.utc(2026),
  level: Level.info,
  message: message,
  name: 'svc',
  attrs: {
    'nested': {'value': 'a\nb'},
  },
  kind: kind,
);

void main() {
  const emitter = Emitter();
  for (final kind in LoggerKind.values) {
    test('text stripped golden $kind', () {
      final result = stripAnsi(emitter.text(sample(kind)));
      const heading = ' INFO  in svc 2026-01-01T00:00:00.000Z';
      if (kind == LoggerKind.singleLine) {
        expect(result, '$heading hello\\nworld with nested.value=a\\nb');
      } else if (kind == LoggerKind.multiline) {
        expect(
          result,
          '$heading hello\n  │ world\n  │ with\n  │ nested.value=a\n  │ b',
        );
      } else {
        expect(
          result,
          '╭─ $heading ─╮\n'
          '│ hello${' ' * 36}│\n'
          '│   │ world${' ' * 32}│\n'
          '│   │ with${' ' * 33}│\n'
          '│   │ nested.value=a${' ' * 23}│\n'
          '│   │ b${' ' * 36}│\n'
          '╰${'─' * 42}╯',
        );
      }
    });
  }

  test('slot positions and per-key overrides', () {
    const theme = Theme(
      timestamp: Style(italic: true, dim: false),
      message: Style(underline: true, bold: false),
      attrKey: Style(bold: true),
      separator: Style(dim: true),
      perKey: {'nested.value': Style(inverse: true)},
    );
    ColorPolicy.run(const ColorPolicy(forceColor: true), () {
      final text = emitter.text(sample(LoggerKind.multiline), theme: theme);
      expect(text, contains('\x1b[3m2026-01-01T00:00:00.000Z\x1b[0m'));
      expect(text, contains('\x1b[4mhello\x1b[0m'));
      expect(text, contains('\x1b[1mnested.value\x1b[0m'));
      expect(text, contains('\x1b[7ma\x1b[0m'));
    });
  });

  test('typed values, errors, frames and caller use dedicated slots', () {
    const theme = Theme(
      value: ValueStyles(
        number: Style(fg: Color.ansi(1)),
        boolean: Style(fg: Color.ansi(2)),
        nullValue: Style(fg: Color.ansi(3)),
        url: Style(fg: Color.ansi(4)),
        duration: Style(fg: Color.ansi(5)),
      ),
      caller: Style(inverse: true, dim: false),
      error: ErrorStyles(
        type: Style(bold: true),
        message: Style(italic: true),
        frameFunction: Style(underline: true),
        frameLocation: Style(dim: true),
        note: Style(strikethrough: true, dim: false),
      ),
    );
    final record = Record(
      time: DateTime.utc(2026),
      level: Level.error,
      message: 'failed',
      kind: LoggerKind.multiline,
      caller: 'main:9',
      attrs: {
        'n': 42,
        'b': true,
        'nil': null,
        'url': Uri.parse('https://a'),
        'd': const Duration(microseconds: 5),
      },
      error: 'oops',
      stackTrace: StackTrace.fromString(
        '#0      run (main.dart:1:2)\nasync gap',
      ),
    );
    ColorPolicy.run(const ColorPolicy(forceColor: true), () {
      final text = emitter.text(record, theme: theme);
      for (final token in [
        '\x1b[31m42',
        '\x1b[32mtrue',
        '\x1b[33mnull',
        '\x1b[34mhttps://a',
        '\x1b[35m5',
        '\x1b[7mmain:9',
        '\x1b[1mString',
        '\x1b[3moops',
        '\x1b[4mrun',
        '\x1b[2mmain.dart:1:2',
        '\x1b[9masync gap',
      ]) {
        expect(text, contains(token));
      }
    });
  });

  test('muted and emphasized slots act as fallbacks in rendered output', () {
    const theme = Theme(
      muted: Style(fg: Color.ansi(1)),
      emphasized: Style(bold: true),
      connector: Style(),
      message: Style(),
    );
    ColorPolicy.run(const ColorPolicy(forceColor: true), () {
      final text = emitter.text(sample(LoggerKind.multiline), theme: theme);
      expect(text, contains('[31mwith'));
      expect(text, contains('[1mhello'));
    });
  });

  test('isolate identity uses the isolate theme slot', () {
    const theme = Theme(
      muted: Style(),
      isolate: Style(fg: Color.ansi(2)),
    );
    final record = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: 'hello',
      isolate: const IsolateIdentity(id: 7, vmId: 'isolates/7', name: 'worker'),
      kind: LoggerKind.singleLine,
    );
    ColorPolicy.run(const ColorPolicy(forceColor: true), () {
      final text = emitter.text(record, theme: theme);
      expect(text, contains('[32mworker#7[0m'));
    });
  });

  test('scalar attrs truncate by terminal cells with a styled ellipsis', () {
    final record = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: 'hello',
      attrs: {'long': 'abcdefghi', 'wide': '日本語abc'},
      kind: LoggerKind.singleLine,
    );
    final text = emitter.text(record, maxValueLength: 5);
    final plain = stripAnsi(text);
    expect(plain, contains('long=abcd…'));
    expect(plain, contains('wide=日本…'));
    expect(plain, isNot(contains('abcdefghi')));
    expect(plain, isNot(contains('wide=日本語abc')));
  });

  test('ellipsis marker uses the ellipsis theme slot', () {
    const theme = Theme(
      muted: Style(),
      ellipsis: Style(fg: Color.ansi(1)),
    );
    final record = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: 'hello',
      attrs: {'long': 'abcdefghi'},
      kind: LoggerKind.singleLine,
    );
    ColorPolicy.run(const ColorPolicy(forceColor: true), () {
      final text = emitter.text(record, theme: theme, maxValueLength: 5);
      expect(text, contains('[31m…[0m'));
    });
  });

  test('terminal truncation rejects nonpositive widths', () {
    final record = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: 'hello',
      kind: LoggerKind.singleLine,
    );
    expect(() => emitter.text(record, maxValueLength: 0), throwsArgumentError);
  });

  test(
    'heading placements and all border glyph sets keep rectangular frames',
    () {
      for (final placement in HeadingPlacement.values) {
        final theme = Theme(
          borderTheme: BorderTheme(
            'test',
            '+',
            '+',
            '+',
            '+',
            '-',
            '|',
            headingPlacement: placement,
          ),
        );
        final text = stripAnsi(
          emitter.text(
            sample(LoggerKind.boxed, message: 'x' * 60),
            theme: theme,
          ),
        );
        final top = text.split('\n').first;
        final start = top.indexOf(' INFO');
        expect(
          start,
          placement == HeadingPlacement.left
              ? 3
              : placement == HeadingPlacement.center
              ? 13
              : 23,
        );
        expect(text.split('\n').map((s) => s.length).toSet(), hasLength(1));
      }
      for (final border in BorderTheme.values) {
        final text = stripAnsi(
          emitter.text(
            sample(LoggerKind.boxed),
            theme: Theme(borderTheme: border),
          ),
        );
        expect(text, startsWith(border.topLeft));
        expect(text, endsWith(border.bottomRight));
        expect(text.split('\n').map((s) => s.length).toSet(), hasLength(1));
      }
    },
  );

  test('boxed frames pad wide East Asian text by terminal display width', () {
    int paddingAfter(String message) {
      final text = stripAnsi(
        emitter.text(
          sample(LoggerKind.boxed, message: message),
          theme: const Theme(borderTheme: BorderTheme.ascii),
        ),
      );
      final body = text.split('\n')[1];
      return RegExp('${RegExp.escape(message)}( +)\\|')
          .firstMatch(body)!
          .group(1)!
          .length;
    }

    // Both strings occupy four terminal cells: `\u4f60\u597d` is two
    // wide runes, `abcd` is four narrow runes. Correct frames need
    // identical padding.
    expect(paddingAfter('\u4f60\u597d'), paddingAfter('abcd'));
    expect(paddingAfter('cafe\u0301'), paddingAfter('cafe'));
  });

  test(
    'border uses active variant accent and permits an explicit override',
    () {
      ColorPolicy.run(const ColorPolicy(forceColor: true), () {
        final record = sample(LoggerKind.boxed);
        final light = Themes.catppuccinLatte;
        expect(
          emitter.text(record, theme: light),
          startsWith(light.borderFor(Level.info).apply('╭─')),
        );
        const custom = Theme(border: Style(fg: Color.ansi(1), bold: false));
        expect(emitter.text(record, theme: custom), startsWith('\x1b[31m╭─'));
        final pair = ThemePair(dark: custom, light: light);
        expect(
          emitter.text(record, theme: pair.forVariant(ThemeVariant.dark)),
          emitter.text(record, theme: custom),
        );
      });
    },
  );

  test('default logger uses the text emitter', () {
    final record = sample(LoggerKind.singleLine);
    expect(defaultLogger.handlers.single.format(record), emitter.text(record));
  });

  test('logfmt accepts a theme for the boxed frame', () {
    ColorPolicy.run(const ColorPolicy(forceColor: true), () {
      const custom = Theme(border: Style(fg: Color.ansi(1), bold: false));
      expect(
        emitter.logfmt(sample(LoggerKind.boxed), theme: custom),
        startsWith('\x1b[31m╭─'),
      );
    });
  });

  test('Uri-valued attrs emit OSC-8 hyperlinks via the hyperlink slot', () {
    ColorPolicy.run(const ColorPolicy(forceColor: true), () {
      final record = Record(
        time: DateTime.utc(2026),
        level: Level.info,
        message: 'm',
        kind: LoggerKind.singleLine,
        attrs: {'u': Uri.parse('https://a')},
      );
      final text = emitter.text(record);
      // OSC-8 open carries the URI; the closing escape terminates it.
      expect(text, contains('\x1b]8;;https://a\x1b\\'));
      expect(text, contains('\x1b]8;;\x1b\\'));
      // The hyperlink slot (underline) styles the label.
      expect(text.split('\x1b]8;;https://a\x1b\\').last, startsWith('\x1b[4;'));
    });
  });

  test('disabled color preserves OSC-8 hyperlinks without SGR styling', () {
    ColorPolicy.run(const ColorPolicy(forceColor: false), () {
      final record = Record(
        time: DateTime.utc(2026),
        level: Level.info,
        message: 'm',
        kind: LoggerKind.singleLine,
        attrs: {'u': Uri.parse('https://a')},
      );
      final text = emitter.text(record);
      expect(text, contains('\x1b]8;;https://a\x1b\\'));
      expect(text, contains('\x1b]8;;\x1b\\'));
      expect(text.contains('\x1b['), isFalse);
    });
  });

  test('boxed logfmt uses frame and preserves continuations', () {
    final result = stripAnsi(emitter.logfmt(sample(LoggerKind.boxed)));
    expect(result, startsWith('╭─  INFO  in svc 2026-01-01T00:00:00.000Z '));
    expect(result, contains('│ world'));
    expect(result, contains('attrs.nested.value="a'));
    expect(result.split('\n').map((s) => s.length).toSet(), hasLength(1));
  });
}
