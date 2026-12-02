import 'dart:async';

import 'package:logsmith/logsmith.dart';
import 'package:logsmith/src/color.dart' show AnsiSink, ColorPolicy, stripAnsi;
import 'package:test/test.dart';

void main() {
  test('style fallback inherits unset properties and preserves overrides', () {
    const base = Style(fg: Color.ansi(1), bold: true, dim: true);
    final inherited = const Style(fg: Color.ansi(2), dim: false).fallback(base);
    expect(inherited.fg, const Color.ansi(2));
    expect(inherited.bold, isTrue);
    expect(inherited.dim, isFalse);
  });

  test('style ANSI positions and stripped golden', () {
    const style = Style(
      fg: Color.rgb(255, 0, 0),
      bg: Color.ansi(0),
      bold: true,
      italic: true,
      underline: true,
    );
    ColorPolicy.run(const ColorPolicy(forceColor: true), () {
      final output = style.apply('ERROR');
      expect(output, '\x1b[1;3;4;38;2;255;0;0;40mERROR\x1b[0m');
      expect(stripAnsi(output), 'ERROR');
      expect(const Style().apply('plain'), 'plain');
    });
  });

  test('style composes nested resets and all attributes', () {
    const policy = ColorPolicy(forceColor: true);
    expect(
      const Style(bold: true).apply('a\x1b[0mb', policy: policy),
      '\x1b[1ma\x1b[0m\x1b[1mb\x1b[0m',
    );
    expect(
      const Style(
        dim: true,
        blink: true,
        inverse: true,
        hidden: true,
        strikethrough: true,
      ).apply('x', policy: policy),
      '\x1b[2;5;7;8;9mx\x1b[0m',
    );
    expect(const Style(bold: true).apply('', policy: policy), '');
    expect(
      const Style(bold: true)
          .apply('\x1b[31mx\x1b[0m', policy: const ColorPolicy(noColor: true)),
      'x',
    );
  });

  test('256 cube, grayscale, supported indices and background quantize', () {
    expect(
      const Color.rgb(95, 135, 175).quantize(ColorProfile.ansi256).index,
      67,
    );
    expect(
      const Color.rgb(238, 238, 238).quantize(ColorProfile.ansi256).index,
      255,
    );
    for (var i = 0; i < 256; i++) {
      final color = Color.indexed(i);
      expect(color.quantize(ColorProfile.ansi256), color);
      expect(
        color.quantize(ColorProfile.ansi16).index,
        inInclusiveRange(0, 15),
      );
    }
    const color = Color.rgb(95, 135, 175);
    expect(color.quantize(ColorProfile.truecolor), color);
    expect(
      const Style(bg: color).apply(
        'x',
        policy: const ColorPolicy(
          forceColor: true,
          profile: ColorProfile.ansi256,
        ),
      ),
      '\x1b[48;5;67mx\x1b[0m',
    );
    expect(
      ColorPolicy.detect(environment: {'TERM': 'xterm-256color'}).profile,
      ColorProfile.ansi256,
    );
    expect(
      ColorPolicy.detect(environment: {'COLORTERM': 'truecolor'}).profile,
      ColorProfile.truecolor,
    );
    expect(ColorPolicy.detect(environment: {}).profile, ColorProfile.ansi16);
  });

  test('quantization uses nearest xterm colors and ANSI palette', () {
    expect(const Color.rgb(255, 0, 0).quantize(ColorProfile.ansi256).index, 9);
    expect(
      const Color.rgb(128, 128, 128).quantize(ColorProfile.ansi256).index,
      8,
    );
    expect(const Color.rgb(255, 0, 0).quantize(ColorProfile.ansi16).index, 9);
    expect(const Color.indexed(196).quantize(ColorProfile.ansi16).index, 9);
    ColorPolicy.run(
      const ColorPolicy(forceColor: true, profile: ColorProfile.ansi16),
      () {
        expect(
          const Style(fg: Color.rgb(255, 0, 0)).apply('x'),
          '\x1b[91mx\x1b[0m',
        );
      },
    );
  });

  test('NO_COLOR, non-TTY, force precedence and ANSI sink wrapper', () {
    expect(
      ColorPolicy.detect(
        isTerminal: true,
        environment: {'NO_COLOR': ''},
      ).enabled,
      isTrue,
    );
    expect(
      ColorPolicy.detect(isTerminal: false, environment: {}).enabled,
      isFalse,
    );
    expect(
      ColorPolicy.detect(
        isTerminal: false,
        environment: {'NO_COLOR': '1'},
        forceColor: true,
      ).enabled,
      isTrue,
    );
    final buffer = StringBuffer();
    final sink = AnsiSink(buffer, policy: const ColorPolicy(isTerminal: false));
    sink.write('\x1b[31mred\x1b[0m');
    sink.writeln('\x1b]8;;https://example.com\x1b\\link\x1b]8;;\x1b\\');
    expect(buffer.toString(), 'redlink\n');
  });

  test('terminal capability and environment color precedence', () {
    expect(
      ColorPolicy.detect(
        isTerminal: true,
        supportsAnsi: false,
        environment: {},
      ).enabled,
      isFalse,
    );
    expect(
      ColorPolicy.detect(
        isTerminal: true,
        environment: {'TERM': 'dumb'},
      ).enabled,
      isFalse,
    );
    expect(
      ColorPolicy.detect(
        isTerminal: true,
        environment: {'CLICOLOR': '0'},
      ).enabled,
      isFalse,
    );
    expect(
      ColorPolicy.detect(
        isTerminal: false,
        environment: {'FORCE_COLOR': '1'},
      ).enabled,
      isTrue,
    );
    expect(
      ColorPolicy.detect(
        isTerminal: false,
        environment: {'CLICOLOR_FORCE': '1'},
      ).enabled,
      isTrue,
    );
    expect(
      ColorPolicy.detect(
        isTerminal: false,
        environment: {'NO_COLOR': '1', 'FORCE_COLOR': '1'},
      ).enabled,
      isFalse,
    );
    expect(
      ColorPolicy.detect(
        isTerminal: false,
        environment: {'NO_COLOR': '1'},
        forceColor: true,
      ).enabled,
      isTrue,
    );
  });

  test('machine consumer markers disable color even on a terminal', () {
    for (final key in [
      'AI_AGENT',
      'AGENT',
      'CLAUDECODE',
      'CLAUDE_CODE_CHILD_SESSION',
      'CODEX_THREAD_ID',
      'CODEX_CI',
      'GEMINI_CLI',
      'CURSOR_AGENT',
      'OPENCODE',
      'GOOSE_TERMINAL',
      'COPILOT_CLI',
      'COPILOT_AGENT_SESSION_ID',
    ]) {
      expect(
        ColorPolicy.detect(isTerminal: true, environment: {key: '1'}).enabled,
        isFalse,
        reason: key,
      );
    }
    expect(
      ColorPolicy.detect(isTerminal: true, environment: {'AGENT': '0'}).enabled,
      isTrue,
    );
    expect(
      ColorPolicy.detect(
        isTerminal: true,
        environment: {'MY_AGENT': '1'},
        machineConsumerEnvironmentKeys: ['MY_AGENT'],
      ).enabled,
      isFalse,
    );
    expect(
      ColorPolicy.detect(
        isTerminal: true,
        environment: {'AI_AGENT': 'claude'},
        isMachineConsumer: false,
      ).enabled,
      isTrue,
    );
  });

  test('disabled color removes SGR styling but preserves hyperlinks', () {
    const link = '\x1b]8;;https://example.com\x1b\\link\x1b]8;;\x1b\\';
    final output = const Style(fg: Color.ansi(1), bold: true).apply(
      '\x1b[1;31mred\x1b[0m $link',
      policy: const ColorPolicy(noColor: true),
    );
    expect(output, 'red $link');
  });

  test('zone overrides nest, survive awaits and restore', () async {
    await ColorPolicy.run(const ColorPolicy(forceColor: false), () async {
      expect(const Style(bold: true).apply('x'), 'x');
      await ColorPolicy.run(const ColorPolicy(forceColor: true), () async {
        await Future<void>.delayed(Duration.zero);
        expect(const Style(bold: true).apply('x'), '\x1b[1mx\x1b[0m');
      });
      expect(const Style(bold: true).apply('x'), 'x');
    });
  });

  test('all 25 borders port eight glyphs and weight hints', () {
    expect(BorderTheme.values.length, 25);
    expect(BorderTheme.values.map((b) => b.name).toSet().length, 25);
    expect(BorderTheme.outerBlock.bottomHorizontal, '▄');
    expect(BorderTheme.outerBlock.rightVertical, '▐');
    expect(BorderTheme.parens.topRight, ')');
    expect(BorderTheme.ascii.topLeft, '+');
    expect(BorderTheme.lightSquare.bold, isTrue);
  });

  test('border stripped golden and slot style positions', () {
    const theme = Theme(
      timestamp: Style(dim: true),
      attrKey: Style(underline: true),
      borderTheme: BorderTheme.ascii,
    );
    const policy = ColorPolicy(forceColor: true);
    final b = theme.borderTheme;
    final rule = theme
        .borderFor(Level.error)
        .apply('${b.topLeft}${b.horizontal * 6}${b.topRight}', policy: policy);
    final key = theme.attrKey.apply('key', policy: policy);
    final output =
        '$rule\n${b.vertical} $key  ${b.rightVertical}\n'
        '${b.bottomLeft}${b.bottomHorizontal * 6}${b.bottomRight}';
    expect(stripAnsi(output), '+------+\n| key  |\n+------+');
    expect(output, contains('| \x1b[4mkey\x1b[0m  |'));
    expect(theme.badgeFor(Level.warning).label, 'WARN');
    expect(
      theme.badgeFor(Level.warning).style.fg,
      theme.accentFor(Level.warning),
    );
    const overridden = Theme(
      perKey: {'secret': Style(hidden: true)},
      levelBadges: {
        'INFO': LevelBadge(
          label: 'I',
          glyph: 'i',
          padding: 0,
          style: Style(bg: Color.ansi(4)),
        ),
      },
    );
    expect(overridden.valueForKey('secret').hidden, isTrue);
    expect(overridden.valueForKey('other'), overridden.attrValue);
    expect(overridden.badgeFor(Level.info).style.bg, const Color.ansi(4));
    expect(overridden.badgeFor(Level.info).label, 'I');
  });

  test('paired variants own accents and border inherits active level', () {
    const pair = ThemePair(
      dark: Theme(variant: ThemeVariant.dark),
      light: Theme(variant: ThemeVariant.light),
    );
    final dark = pair.forVariant(ThemeVariant.dark);
    final light = pair.forVariant(ThemeVariant.light);
    expect(
      dark.accentFor(Level.warning),
      isNot(light.accentFor(Level.warning)),
    );
    expect(light.borderFor(Level.error).fg, light.accentFor(Level.error));
    expect(dark.borderFor(Level.success).fg, dark.accentFor(Level.success));
    const custom = Theme(
      border: Style(fg: Color.ansi(5), bold: false),
      borderTheme: BorderTheme.lightSquare,
    );
    expect(custom.borderFor(Level.error).fg, const Color.ansi(5));
    expect(custom.borderFor(Level.error).bold, isFalse);
    expect(Themes.catppuccinMocha.variant, ThemeVariant.dark);
  });

  test('forVariant resolves the declared pair through the catalog', () {
    // Paired bundled themes switch to their declared sibling.
    expect(
      Themes.catppuccinMocha.forVariant(ThemeVariant.light),
      same(Themes.catppuccinLatte),
    );
    expect(
      Themes.catppuccinLatte.forVariant(ThemeVariant.dark),
      same(Themes.catppuccinMocha),
    );
    // Same-variant requests return the theme itself.
    expect(
      Themes.catppuccinMocha.forVariant(ThemeVariant.dark),
      same(Themes.catppuccinMocha),
    );
    // Unpaired themes fall back to the catppuccin default pair side.
    const orphan = Theme(name: 'orphan', variant: ThemeVariant.dark);
    expect(orphan.forVariant(ThemeVariant.light), same(Themes.catppuccinLatte));
    // A pair name that resolves to the wrong variant also falls back.
    const mismatched = Theme(
      name: 'm',
      variant: ThemeVariant.light,
      pair: 'catppuccin-mocha',
    );
    expect(
      mismatched.forVariant(ThemeVariant.dark),
      same(Themes.catppuccinMocha),
    );
  });
}
