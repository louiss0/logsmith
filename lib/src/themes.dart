import 'style.dart';
import 'theme.dart';
import 'color.dart';

/// Parse `#rrggbb`/`rrggbb` into a truecolor [Color].
Color _hex(String h) {
  final v = int.parse(h.replaceFirst('#', ''), radix: 16);
  return Color.rgb((v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff);
}

/// The bundled terminal theme catalog.
///
/// The catalog contains 50 theme definitions: 40 base16-derived schemes
/// (favoring dark+light sibling families), all 4 Catppuccin flavors, and 6
/// Gogh ports. Use [all] to enumerate the catalog, [byName] to resolve a
/// stable name slug, and [pairFor] or [defaultPair] when explicit dark/light
/// variants are needed.
///
/// ## base16 → slot derivation table
///
/// Every base16 palette supplies 16 colors (`base00`–`base0F`): `base00`–
/// `base07` is the background→foreground ramp, `base08`–`base0F` are
/// red/orange/yellow/green/cyan/blue/magenta/brown. Bundled ports use this
/// fixed mapping unless a theme declares a manual override:
///
/// | Theme slot                | base16 source                        |
/// |---------------------------|--------------------------------------|
/// | accents.trace             | base04 (dimmed fg)                   |
/// | accents.debug             | base0E (magenta)                     |
/// | accents.info              | base0D (blue)                        |
/// | accents.success           | base0B (green)                       |
/// | accents.warning           | base0A (yellow)                      |
/// | accents.error             | base08 (red)                         |
/// | accents.fatal             | base09 (orange)                      |
/// | timestamp / muted         | base03 + dim                         |
/// | separator / continuation  | base03 + dim                         |
/// | connector / caller        | base03 + dim                         |
/// | lineGutter / ellipsis     | base03 + dim                         |
/// | brackets                  | base03                               |
/// | loggerName                | base06 + bold                        |
/// | message / attrValue       | base05 (default fg)                  |
/// | attrKey                   | base0D (blue)                        |
/// | emphasized                | base0F + bold                        |
/// | hyperlink / value.url     | base0C (cyan) + underline            |
/// | value.number              | base09 (orange)                      |
/// | value.string              | base0B (green)                       |
/// | value.boolean             | base0E (magenta)                     |
/// | value.nullValue           | base03 + italic                      |
/// | value.duration            | base0A (yellow)                      |
/// | error.type                | base08 + bold                        |
/// | error.message / frameFn   | base05 / base05                      |
/// | error.frameLocation       | base0D                               |
/// | error.note / gutter       | base03 + dim                         |
/// | border                    | unset → active level accent          |
///
/// Gogh schemes (bg, fg, ANSI color_01–color_16) have no base16 ramp, so
/// they are first normalized into base16 layout — background→base00,
/// bright black→base03, foreground→base05, bright white→base06, ANSI
/// red→base08, bright red→base09 (orange slot), yellow→base0A, green→
/// base0B, cyan→base0C, blue→base0D, magenta→base0E, bright yellow→base0F —
/// then passed through the same derivation table. See [_gogh].
abstract final class Themes {
  /// Build a [Theme] from a 16-entry base16-style palette using the
  /// derivation table documented on [Themes]. [p] indexes as base00..base0F.
  static Theme _scheme(
    String name,
    ThemeVariant variant,
    String? pair,
    List<String> p, {
    AccentPalette? accents,
  }) {
    final c = p.map(_hex).toList(growable: false);
    final muted = Style(fg: c[0x03], dim: true);
    return Theme(
      name: name,
      variant: variant,
      pair: pair,
      accents:
          accents ??
          AccentPalette(
            trace: c[0x04],
            debug: c[0x0E],
            info: c[0x0D],
            success: c[0x0B],
            warning: c[0x0A],
            error: c[0x08],
            fatal: c[0x09],
          ),
      timestamp: muted,
      separator: muted,
      continuation: muted,
      connector: muted,
      caller: muted,
      lineGutter: muted,
      ellipsis: muted,
      muted: muted,
      brackets: Style(fg: c[0x03]),
      loggerName: Style(fg: c[0x06], bold: true),
      message: Style(fg: c[0x05]),
      attrKey: Style(fg: c[0x0D]),
      attrValue: Style(fg: c[0x05]),
      emphasized: Style(fg: c[0x0F], bold: true),
      hyperlink: Style(fg: c[0x0C], underline: true),
      value: ValueStyles(
        number: Style(fg: c[0x09]),
        string: Style(fg: c[0x0B]),
        boolean: Style(fg: c[0x0E]),
        nullValue: Style(fg: c[0x03], italic: true),
        url: Style(fg: c[0x0C], underline: true),
        duration: Style(fg: c[0x0A]),
      ),
      error: ErrorStyles(
        type: Style(fg: c[0x08], bold: true),
        message: Style(fg: c[0x05]),
        frameFunction: Style(fg: c[0x05]),
        frameLocation: Style(fg: c[0x0D]),
        note: muted,
        gutter: muted,
      ),
    );
  }

  /// Normalize a Gogh entry (`background`, `foreground`, `color_01`–
  /// `color_16` ANSI order) into base16 layout, then derive via [_scheme].
  ///
  /// Gogh → base16 index map: base00←bg, base01←color_01(black),
  /// base02←color_01, base03←color_09(bright black), base04←color_08(white
  /// dimmed), base05←fg, base06←color_16(bright white), base07←fg,
  /// base08←color_02(red), base09←color_10(bright red → orange slot),
  /// base0A←color_04(yellow), base0B←color_03(green), base0C←color_07(cyan),
  /// base0D←color_05(blue), base0E←color_06(magenta), base0F←color_12
  /// (bright yellow → brown/emph slot).
  static Theme _gogh(
    String name,
    ThemeVariant variant,
    String? pair,
    String bg,
    String fg,
    List<String> ansi16,
  ) => _scheme(name, variant, pair, [
    bg, // 00
    ansi16[0], // 01
    ansi16[0], // 02
    ansi16[8], // 03 bright black
    ansi16[7], // 04 white
    fg, // 05
    ansi16[15], // 06 bright white
    fg, // 07
    ansi16[1], // 08 red
    ansi16[9], // 09 bright red → orange
    ansi16[3], // 0A yellow
    ansi16[2], // 0B green
    ansi16[6], // 0C cyan
    ansi16[4], // 0D blue
    ansi16[5], // 0E magenta
    ansi16[11], // 0F bright yellow → brown/emph
  ]);

  // ── catppuccin (4 flavors) ─────────────────────────────────────────────

  /// Bundled dark theme using the `catppuccin-mocha` palette.
  static final catppuccinMocha = _scheme(
    'catppuccin-mocha',
    ThemeVariant.dark,
    'catppuccin-latte',
    const [
      '1e1e2e',
      '313244',
      '585b70',
      '6c7086',
      'a6adc8',
      'cdd6f4',
      'cdd6f4',
      '11111b',
      'f38ba8',
      'fab387',
      'f9e2af',
      'a6e3a1',
      '94e2d5',
      '89b4fa',
      'cba6f7',
      'eba0ac',
    ],
  );

  /// Bundled light theme using the `catppuccin-latte` palette.
  static final catppuccinLatte = _scheme(
    'catppuccin-latte',
    ThemeVariant.light,
    'catppuccin-mocha',
    const [
      'eff1f5',
      'ccd0da',
      'acb0be',
      '9ca0b0',
      '6c6f85',
      '4c4f69',
      '4c4f69',
      'dce0e8',
      'd20f39',
      'fe640b',
      'df8e1d',
      '40a02b',
      '179299',
      '1e66f5',
      '8839ef',
      'e64553',
    ],
  );

  /// Bundled dark theme using the `catppuccin-frappe` palette.
  static final catppuccinFrappe = _scheme(
    'catppuccin-frappe',
    ThemeVariant.dark,
    'catppuccin-latte',
    const [
      '303446',
      '414559',
      '626880',
      '737994',
      'a5adce',
      'c6d0f5',
      'c6d0f5',
      '232634',
      'e78284',
      'ef9f76',
      'e5c890',
      'a6d189',
      '81c8be',
      '8caaee',
      'ca9ee6',
      'ea999c',
    ],
  );

  /// Bundled dark theme using the `catppuccin-macchiato` palette.
  static final catppuccinMacchiato = _scheme(
    'catppuccin-macchiato',
    ThemeVariant.dark,
    'catppuccin-latte',
    const [
      '24273a',
      '363a4f',
      '5b6078',
      '6e738d',
      '939ab7',
      'cad3f5',
      'cad3f5',
      '181926',
      'ed8796',
      'f5a97f',
      'eed49f',
      'a6da95',
      '8bd5ca',
      '8aadf4',
      'c6a0f6',
      'ee99a0',
    ],
  );

  // ── base16 families (40) ───────────────────────────────────────────────

  /// Bundled dark theme using the `base16-gruvbox-dark-medium` palette.
  static final base16GruvboxDarkMedium = _scheme(
    'base16-gruvbox-dark-medium',
    ThemeVariant.dark,
    'base16-gruvbox-light-medium',
    const [
      '282828',
      '3c3836',
      '504945',
      '928374',
      'bdae93',
      'd5c4a1',
      'ebdbb2',
      'fbf1c7',
      'fb4934',
      'fe8019',
      'fabd2f',
      'b8bb26',
      '8ec07c',
      '83a598',
      'd3869b',
      'd65d0e',
    ],
  );

  /// Bundled dark theme using the `base16-gruvbox-dark-hard` palette.
  static final base16GruvboxDarkHard = _scheme(
    'base16-gruvbox-dark-hard',
    ThemeVariant.dark,
    'base16-gruvbox-light-hard',
    const [
      '1d2021',
      '3c3836',
      '504945',
      '928374',
      'bdae93',
      'd5c4a1',
      'ebdbb2',
      'fbf1c7',
      'fb4934',
      'fe8019',
      'fabd2f',
      'b8bb26',
      '8ec07c',
      '83a598',
      'd3869b',
      'd65d0e',
    ],
  );

  /// Bundled light theme using the `base16-gruvbox-light-medium` palette.
  static final base16GruvboxLightMedium = _scheme(
    'base16-gruvbox-light-medium',
    ThemeVariant.light,
    'base16-gruvbox-dark-medium',
    const [
      'fbf1c7',
      'ebdbb2',
      'd5c4a1',
      '928374',
      '665c54',
      '504945',
      '3c3836',
      '282828',
      '9d0006',
      'af3a03',
      'b57614',
      '79740e',
      '076678',
      '458588',
      '8f3f71',
      'd65d0e',
    ],
  );

  /// Bundled light theme using the `base16-gruvbox-light-hard` palette.
  static final base16GruvboxLightHard = _scheme(
    'base16-gruvbox-light-hard',
    ThemeVariant.light,
    'base16-gruvbox-dark-hard',
    const [
      'f9f5d7',
      'ebdbb2',
      'd5c4a1',
      '928374',
      '665c54',
      '504945',
      '3c3836',
      '282828',
      '9d0006',
      'af3a03',
      'b57614',
      '79740e',
      '076678',
      '458588',
      '8f3f71',
      'd65d0e',
    ],
  );

  /// Bundled dark theme using the `base16-solarized-dark` palette.
  static final base16SolarizedDark = _scheme(
    'base16-solarized-dark',
    ThemeVariant.dark,
    'base16-solarized-light',
    const [
      '002b36',
      '073642',
      '586e75',
      '657b83',
      '839496',
      '93a1a1',
      'eee8d5',
      'fdf6e3',
      'dc322f',
      'cb4b16',
      'b58900',
      '859900',
      '2aa198',
      '268bd2',
      '6c71c4',
      'd33682',
    ],
  );

  /// Bundled light theme using the `base16-solarized-light` palette.
  static final base16SolarizedLight = _scheme(
    'base16-solarized-light',
    ThemeVariant.light,
    'base16-solarized-dark',
    const [
      'fdf6e3',
      'eee8d5',
      '93a1a1',
      '839496',
      '657b83',
      '586e75',
      '073642',
      '002b36',
      'dc322f',
      'cb4b16',
      'b58900',
      '859900',
      '2aa198',
      '268bd2',
      '6c71c4',
      'd33682',
    ],
    // Upstream solarized reuses the dark accents verbatim; override with
    // darker variants — bright accents are illegible on white.
    accents: const AccentPalette(
      trace: Color.rgb(0x65, 0x7b, 0x83),
      debug: Color.rgb(0x55, 0x60, 0xb0),
      info: Color.rgb(0x1d, 0x6f, 0xb8),
      success: Color.rgb(0x6b, 0x8a, 0x00),
      warning: Color.rgb(0x9c, 0x7a, 0x00),
      error: Color.rgb(0xb0, 0x26, 0x1f),
      fatal: Color.rgb(0xa2, 0x3a, 0x12),
    ),
  );

  /// Bundled dark theme using the `base16-tomorrow-night` palette.
  static final base16TomorrowNight = _scheme(
    'base16-tomorrow-night',
    ThemeVariant.dark,
    'base16-tomorrow',
    const [
      '1d1f21',
      '282a2e',
      '373b41',
      '969896',
      'b4b7bd',
      'c5c8c6',
      'e0e0e0',
      'ffffff',
      'cc6666',
      'de935f',
      'f0c674',
      'b5bd68',
      '8abeb7',
      '81a2be',
      'b294bb',
      'a3685a',
    ],
  );

  /// Bundled light theme using the `base16-tomorrow` palette.
  static final base16Tomorrow = _scheme(
    'base16-tomorrow',
    ThemeVariant.light,
    'base16-tomorrow-night',
    const [
      'ffffff',
      'e0e0e0',
      'd6d6d6',
      '8e908c',
      '969896',
      '4d4d4c',
      '282a2e',
      '1d1f21',
      'c82829',
      'f5871f',
      'eab700',
      '718c00',
      '3e999f',
      '4271ae',
      '8959a8',
      'a3685a',
    ],
  );

  /// Bundled dark theme using the `base16-tomorrow-night-eighties` palette.
  static final base16TomorrowNightEighties = _scheme(
    'base16-tomorrow-night-eighties',
    ThemeVariant.dark,
    'catppuccin-latte',
    const [
      '2d2d2d',
      '393939',
      '515151',
      '999999',
      'b4b7bd',
      'cccccc',
      'e0e0e0',
      'f2f0ec',
      'f2777a',
      'f99157',
      'ffcc66',
      '99cc99',
      '66cccc',
      '6699cc',
      'cc99cc',
      'd27b53',
    ],
  );

  /// Bundled dark theme using the `base16-atelier-forest` palette.
  static final base16AtelierForest = _scheme(
    'base16-atelier-forest',
    ThemeVariant.dark,
    'base16-atelier-forest-light',
    const [
      '1b1912',
      '2c2421',
      '68615e',
      '9c9491',
      'a8a19f',
      'e6e2e0',
      'f1efee',
      'f4fbec',
      'f22c40',
      'df5320',
      'c38418',
      '7b9726',
      '00ad9c',
      '407ee7',
      '6666ea',
      'c33ff3',
    ],
  );

  /// Bundled light theme using the `base16-atelier-forest-light` palette.
  static final base16AtelierForestLight = _scheme(
    'base16-atelier-forest-light',
    ThemeVariant.light,
    'base16-atelier-forest',
    const [
      'f1efee',
      'e6e2e0',
      'a8a19f',
      '9c9491',
      '68615e',
      '2c2421',
      '1b1912',
      '1b1912',
      'f22c40',
      'df5320',
      'c38418',
      '7b9726',
      '00ad9c',
      '407ee7',
      '6666ea',
      'c33ff3',
    ],
    // Atelier light variants share the dark accent hexes upstream; darken
    // them per the light-variant accent rule.
    accents: const AccentPalette(
      trace: Color.rgb(0x6e, 0x62, 0x5f),
      debug: Color.rgb(0x53, 0x53, 0xc9),
      info: Color.rgb(0x2e, 0x63, 0xc4),
      success: Color.rgb(0x5f, 0x7a, 0x1e),
      warning: Color.rgb(0x9c, 0x6a, 0x12),
      error: Color.rgb(0xc2, 0x24, 0x35),
      fatal: Color.rgb(0xa3, 0x2f, 0xc9),
    ),
  );

  /// Bundled dark theme using the `base16-atelier-heath` palette.
  static final base16AtelierHeath = _scheme(
    'base16-atelier-heath',
    ThemeVariant.dark,
    'base16-atelier-heath-light',
    const [
      '1b181b',
      '292329',
      '585052',
      '9e8f9e',
      'ab9bab',
      'd8cad8',
      'f7f3f7',
      'ffffff',
      'ca402b',
      'a65926',
      'bb8a35',
      '918b3b',
      '159393',
      '516aec',
      '7b59c0',
      'cc33cc',
    ],
  );

  /// Bundled light theme using the `base16-atelier-heath-light` palette.
  static final base16AtelierHeathLight = _scheme(
    'base16-atelier-heath-light',
    ThemeVariant.light,
    'base16-atelier-heath',
    const [
      'f7f3f7',
      'd8cad8',
      'ab9bab',
      '9e8f9e',
      '776977',
      '292329',
      '1b181b',
      '1b181b',
      'ca402b',
      'a65926',
      'bb8a35',
      '918b3b',
      '159393',
      '516aec',
      '7b59c0',
      'cc33cc',
    ],
    accents: const AccentPalette(
      trace: Color.rgb(0x77, 0x69, 0x77),
      debug: Color.rgb(0x68, 0x48, 0xa6),
      info: Color.rgb(0x3d, 0x55, 0xc9),
      success: Color.rgb(0x6e, 0x6b, 0x2f),
      warning: Color.rgb(0x96, 0x71, 0x2a),
      error: Color.rgb(0xa8, 0x36, 0x23),
      fatal: Color.rgb(0xa8, 0x28, 0xa4),
    ),
  );

  /// Bundled dark theme using the `base16-material-darker` palette.
  static final base16MaterialDarker = _scheme(
    'base16-material-darker',
    ThemeVariant.dark,
    'base16-material-lighter',
    const [
      '212121',
      '303030',
      '353535',
      '4a4a4a',
      'b2ccd6',
      'eeffff',
      'eeffff',
      'ffffff',
      'f07178',
      'f78c6c',
      'ffcb6b',
      'c3e88d',
      '89ddff',
      '82aaff',
      'c792ea',
      'ff5370',
    ],
  );

  /// Bundled light theme using the `base16-material-lighter` palette.
  static final base16MaterialLighter = _scheme(
    'base16-material-lighter',
    ThemeVariant.light,
    'base16-material-darker',
    const [
      'fafafa',
      'e7eaec',
      'cceae7',
      'ccd7da',
      '8796b0',
      '80cbc4',
      '80cbc4',
      '000000',
      'ff5370',
      'f76d47',
      'f6a434',
      '91b859',
      '39adb5',
      '6182b8',
      '7c4dff',
      'e53935',
    ],
  );

  /// Bundled dark theme using the `base16-google-dark` palette.
  static final base16GoogleDark = _scheme(
    'base16-google-dark',
    ThemeVariant.dark,
    'base16-google-light',
    const [
      '1d1f21',
      '282a2e',
      '373b41',
      '969896',
      'b4b7bd',
      'c5c8c6',
      'e0e0e0',
      'ffffff',
      'cc342b',
      'f96a38',
      'fdba4b',
      '198844',
      '3971ed',
      '3971ed',
      'a36ac7',
      '3971ed',
    ],
  );

  /// Bundled light theme using the `base16-google-light` palette.
  static final base16GoogleLight = _scheme(
    'base16-google-light',
    ThemeVariant.light,
    'base16-google-dark',
    const [
      'ffffff',
      'e0e0e0',
      'c5c8c6',
      'b4b7bd',
      '969896',
      '373b41',
      '282a2e',
      '1d1f21',
      'cc342b',
      'f96a38',
      'fdba4b',
      '198844',
      '3971ed',
      '3971ed',
      'a36ac7',
      '3971ed',
    ],
    accents: const AccentPalette(
      trace: Color.rgb(0x8e, 0x8e, 0x8e),
      debug: Color.rgb(0x8a, 0x4f, 0xb0),
      info: Color.rgb(0x2b, 0x5f, 0xc9),
      success: Color.rgb(0x0f, 0x6b, 0x31),
      warning: Color.rgb(0xd9, 0xa0, 0x3a),
      error: Color.rgb(0xb0, 0x2a, 0x22),
      fatal: Color.rgb(0xc9, 0x50, 0x2b),
    ),
  );

  /// Bundled dark theme using the `base16-ia-dark` palette.
  static final base16IaDark = _scheme(
    'base16-ia-dark',
    ThemeVariant.dark,
    'base16-ia-light',
    const [
      '1a1a1a',
      '1d1d1d',
      '383838',
      '8e8e8e',
      'b8b8b8',
      'e8e8e8',
      'efeae0',
      'ffffff',
      'd88568',
      'd86868',
      'b99353',
      '83a471',
      '7c9cae',
      '8eccdd',
      'b98eb2',
      '8b6c37',
    ],
  );

  /// Bundled light theme using the `base16-ia-light` palette.
  static final base16IaLight = _scheme(
    'base16-ia-light',
    ThemeVariant.light,
    'base16-ia-dark',
    const [
      'f6f6f6',
      'dedede',
      'b8b8b8',
      '898989',
      '767676',
      '181818',
      '181818',
      '1a1a1a',
      '9c5a02',
      'c43e18',
      'c48200',
      '38781c',
      '48bac2',
      '2f7ee2',
      'a945c5',
      '8b6c37',
    ],
  );

  /// Bundled dark theme using the `base16-edge-dark` palette.
  static final base16EdgeDark = _scheme(
    'base16-edge-dark',
    ThemeVariant.dark,
    'base16-edge-light',
    const [
      '262729',
      '2c2d30',
      '3e4244',
      'b7bec9',
      'c5cdd9',
      'e4e6eb',
      'e9eef2',
      'e9eef2',
      'e77171',
      'e77171',
      'dbb774',
      'a1bf78',
      '5ebaa5',
      '73b8f1',
      'd390e4',
      '5e81ac',
    ],
  );

  /// Bundled light theme using the `base16-edge-light` palette.
  static final base16EdgeLight = _scheme(
    'base16-edge-light',
    ThemeVariant.light,
    'base16-edge-dark',
    const [
      'fafafa',
      'eef1f4',
      'dde2e7',
      'b8bcc5',
      '8791a0',
      '5e6b7e',
      '5e6b7e',
      '262729',
      'de5e68',
      'ba7936',
      'b69817',
      '76a65b',
      '48a69a',
      '0583d9',
      'a173be',
      '5e81ac',
    ],
  );

  /// Bundled dark theme using the `base16-standardized-dark` palette.
  static final base16StandardizedDark = _scheme(
    'base16-standardized-dark',
    ThemeVariant.dark,
    'base16-standardized-light',
    const [
      '222222',
      '303030',
      '555555',
      '898989',
      'b5b5b5',
      'd5d5d5',
      'e0e0e0',
      'ffffff',
      'e15d67',
      'fc804e',
      'e1b31e',
      '8db380',
      '5da9f6',
      'e78c45',
      'b07ec8',
      'aa793f',
    ],
  );

  /// Bundled light theme using the `base16-standardized-light` palette.
  static final base16StandardizedLight = _scheme(
    'base16-standardized-light',
    ThemeVariant.light,
    'base16-standardized-dark',
    const [
      'ffffff',
      'eeeeee',
      'cccccc',
      '767676',
      '444444',
      '333333',
      '222222',
      '222222',
      'b03b48',
      'd48400',
      'a98300',
      '4d7c43',
      '006fbe',
      '895100',
      '7e50a2',
      'aa793f',
    ],
  );

  /// Bundled dark theme using the `base16-horizon-dark` palette.
  static final base16HorizonDark = _scheme(
    'base16-horizon-dark',
    ThemeVariant.dark,
    'base16-horizon-light',
    const [
      '1c1e26',
      '232530',
      '2e303e',
      '6f6f70',
      '9da0a2',
      'c7c9cb',
      'dcdfe4',
      'e3e6ee',
      'e95678',
      'fab795',
      'fac29a',
      '29d398',
      '59e1e3',
      '26bbd9',
      'ee64ac',
      'f09383',
    ],
  );

  /// Bundled light theme using the `base16-horizon-light` palette.
  static final base16HorizonLight = _scheme(
    'base16-horizon-light',
    ThemeVariant.light,
    'base16-horizon-dark',
    const [
      'fdf0ed',
      'fadad1',
      'f9cbbe',
      'bdb3b1',
      '948c8a',
      '403c3d',
      '302c2d',
      '201a1c',
      'e95678',
      'f9cec3',
      'fadad1',
      '29d398',
      '59e1e3',
      '26bbd9',
      'ee64ac',
      'f09383',
    ],
    accents: const AccentPalette(
      trace: Color.rgb(0x8a, 0x85, 0x83),
      debug: Color.rgb(0xc4, 0x52, 0x8f),
      info: Color.rgb(0x1d, 0x8f, 0xa8),
      success: Color.rgb(0x1e, 0xa8, 0x7c),
      warning: Color.rgb(0xc9, 0x8a, 0x6a),
      error: Color.rgb(0xc9, 0x40, 0x63),
      fatal: Color.rgb(0xd1, 0x7f, 0x6c),
    ),
  );

  /// Bundled dark theme using the `base16-rose-pine` palette.
  static final base16RosePine = _scheme(
    'base16-rose-pine',
    ThemeVariant.dark,
    'base16-rose-pine-dawn',
    const [
      '191724',
      '1f1d2e',
      '26233a',
      '555169',
      '6e6a86',
      'e0def4',
      'e0def4',
      'faf4ed',
      'eb6f92',
      'f6c177',
      'ea9a97',
      '9ccfd8',
      '31748f',
      'c4a7e7',
      'ebbcba',
      '9ccfd8',
    ],
  );

  /// Bundled dark theme using the `base16-rose-pine-moon` palette.
  static final base16RosePineMoon = _scheme(
    'base16-rose-pine-moon',
    ThemeVariant.dark,
    'catppuccin-latte',
    const [
      '232136',
      '2a273f',
      '393552',
      '59546d',
      '817c9c',
      'e0def4',
      'e0def4',
      'faf4ed',
      'eb6f92',
      'ea9a97',
      'f6c177',
      '3e8fb0',
      '9ccfd8',
      'c4a7e7',
      'b9a5a4',
      '9ccfd8',
    ],
  );

  /// Bundled light theme using the `base16-rose-pine-dawn` palette.
  static final base16RosePineDawn = _scheme(
    'base16-rose-pine-dawn',
    ThemeVariant.light,
    'base16-rose-pine',
    const [
      'faf4ed',
      'fffaf3',
      'f2e9de',
      '9893a5',
      '797593',
      '575279',
      '575279',
      '191724',
      'b4637a',
      'ea9d34',
      'd7827e',
      '28698a',
      '56949f',
      '907aa9',
      'c5c3ce',
      '56949f',
    ],
  );

  /// Bundled dark theme using the `base16-onedark` palette.
  static final base16Onedark = _scheme(
    'base16-onedark',
    ThemeVariant.dark,
    'base16-one-light',
    const [
      '282c34',
      '353b45',
      '3e4451',
      '545862',
      '565c64',
      'abb2bf',
      'b6bdca',
      'c8ccd4',
      'e06c75',
      'd19a66',
      'e5c07b',
      '98c379',
      '56b6c2',
      '61afef',
      'c678dd',
      'be5046',
    ],
  );

  /// Bundled light theme using the `base16-one-light` palette.
  static final base16OneLight = _scheme(
    'base16-one-light',
    ThemeVariant.light,
    'base16-onedark',
    const [
      'fafafa',
      'f0f0f0',
      'e5e5e5',
      'a0a1a7',
      '696c77',
      '383a42',
      '383a42',
      '202227',
      'e45649',
      '986801',
      'c18401',
      '50a14f',
      '0184bc',
      '4078f2',
      'a626a4',
      'ca1243',
    ],
  );

  /// Bundled dark theme using the `base16-papercolor-dark` palette.
  static final base16PapercolorDark = _scheme(
    'base16-papercolor-dark',
    ThemeVariant.dark,
    'base16-papercolor-light',
    const [
      '1c1c1c',
      '393939',
      '515151',
      '808080',
      'b2b2b2',
      'd0d0d0',
      'eeeeee',
      'eeeeee',
      'af005f',
      'd75f00',
      'd7005f',
      '5faf00',
      '00afaf',
      '0087af',
      'af87d7',
      'd70000',
    ],
  );

  /// Bundled light theme using the `base16-papercolor-light` palette.
  static final base16PapercolorLight = _scheme(
    'base16-papercolor-light',
    ThemeVariant.light,
    'base16-papercolor-dark',
    const [
      'eeeeee',
      'ffd7af',
      'd7d7d7',
      '008700',
      '878787',
      '444444',
      '444444',
      '005f87',
      'af0000',
      'd70000',
      '8700af',
      '005f00',
      '00875f',
      '005faf',
      'd75f00',
      '005f87',
    ],
  );

  /// Bundled dark theme using the `base16-summerfruit-dark` palette.
  static final base16SummerfruitDark = _scheme(
    'base16-summerfruit-dark',
    ThemeVariant.dark,
    'base16-summerfruit-light',
    const [
      '151515',
      '202020',
      '303030',
      '505050',
      'b0b0b0',
      'd0d0d0',
      'e0e0e0',
      'ffffff',
      'ff0086',
      'fd8900',
      'aba800',
      '00c918',
      '1faaaa',
      '3777e6',
      'ad00a1',
      'cc6633',
    ],
  );

  /// Bundled light theme using the `base16-summerfruit-light` palette.
  static final base16SummerfruitLight = _scheme(
    'base16-summerfruit-light',
    ThemeVariant.light,
    'base16-summerfruit-dark',
    const [
      'ffffff',
      'e0e0e0',
      'd0d0d0',
      'c0c0c0',
      '000000',
      '101010',
      '151515',
      '202020',
      'ff0086',
      'fd8900',
      'aba800',
      '00c918',
      '1faaaa',
      '3777e6',
      'ad00a1',
      'cc6633',
    ],
    accents: const AccentPalette(
      trace: Color.rgb(0x80, 0x80, 0x80),
      debug: Color.rgb(0x8a, 0x00, 0x80),
      info: Color.rgb(0x2c, 0x5f, 0xc4),
      success: Color.rgb(0x00, 0xa3, 0x14),
      warning: Color.rgb(0x8f, 0x8f, 0x00),
      error: Color.rgb(0xcc, 0x00, 0x6a),
      fatal: Color.rgb(0x9e, 0x5a, 0x00),
    ),
  );

  // base16 dark-only picks (pair falls back to catppuccin-latte)

  /// Bundled dark theme using the `base16-dracula` palette.
  static final base16Dracula = _scheme(
    'base16-dracula',
    ThemeVariant.dark,
    'catppuccin-latte',
    const [
      '282a36',
      '363848',
      '44475a',
      '7081b7',
      '9ea8c7',
      'f8f8f2',
      'f8f8f2',
      'ffffff',
      'ff5555',
      'ffb86c',
      'f1fa8c',
      '50fa7b',
      '8be9fd',
      'bd93f9',
      'ff79c6',
      '00f769',
    ],
  );

  /// Bundled dark theme using the `base16-nord` palette.
  static final base16Nord = _scheme(
    'base16-nord',
    ThemeVariant.dark,
    'catppuccin-latte',
    const [
      '2e3440',
      '3b4252',
      '434c5e',
      '4c566a',
      'd8dee9',
      'e5e9f0',
      'eceff4',
      '8fbcbb',
      'bf616a',
      'd08770',
      'ebcb8b',
      'a3be8c',
      '88c0d0',
      '81a1c1',
      'b48ead',
      '5e81ac',
    ],
  );

  /// Bundled dark theme using the `base16-ocean` palette.
  static final base16Ocean = _scheme(
    'base16-ocean',
    ThemeVariant.dark,
    'catppuccin-latte',
    const [
      '2b303b',
      '343d46',
      '4f5b66',
      '65737e',
      'a7adba',
      'c0c5ce',
      'dfe1e8',
      'eff1f5',
      'bf616a',
      'd08770',
      'ebcb8b',
      'a3be8c',
      '96b5b4',
      '8fa1b3',
      'b48ead',
      'ab7967',
    ],
  );

  /// Bundled dark theme using the `base16-oceanic-next` palette.
  static final base16OceanicNext = _scheme(
    'base16-oceanic-next',
    ThemeVariant.dark,
    'catppuccin-latte',
    const [
      '1b2b34',
      '343d46',
      '4f5b66',
      '65737e',
      'a7adba',
      'c0c5ce',
      'd8dee9',
      'ffffff',
      'ec5f67',
      'f99157',
      'fac863',
      '99c794',
      '5fb3b3',
      '6699cc',
      'c594c5',
      'ab7967',
    ],
  );

  /// Bundled dark theme using the `base16-monokai` palette.
  static final base16Monokai = _scheme(
    'base16-monokai',
    ThemeVariant.dark,
    'catppuccin-latte',
    const [
      '272822',
      '383830',
      '49483e',
      '75715e',
      'a59f85',
      'f8f8f2',
      'f5f4f1',
      'f9f8f5',
      'f92672',
      'fd971f',
      'f4bf75',
      'a6e22e',
      'a1efe4',
      '66d9ef',
      'ae81ff',
      'cc6633',
    ],
  );

  /// Bundled dark theme using the `base16-gruvbox-material-dark-medium` palette.
  static final base16GruvboxMaterialDarkMedium = _scheme(
    'base16-gruvbox-material-dark-medium',
    ThemeVariant.dark,
    'catppuccin-latte',
    const [
      '282828',
      '32302f',
      '45403d',
      '5a524c',
      'bdae93',
      'ddc7a1',
      'ddc7a1',
      'fbf1c7',
      'ea6962',
      'e78a4e',
      'd8a657',
      'a9b665',
      '89b482',
      '7daea3',
      'd3869b',
      'e78a4e',
    ],
  );

  // ── Gogh picks (6) ─────────────────────────────────────────────────────

  /// Bundled dark theme using the `tokyo-night` palette.
  static final tokyoNight = _gogh(
    'tokyo-night',
    ThemeVariant.dark,
    'tokyo-night-light',
    '1a1b26',
    'c0caf5',
    const [
      '15161e',
      'f7768e',
      '9ece6a',
      'e0af68',
      '7aa2f7',
      'bb9af7',
      '7dcfff',
      'a9b1d6',
      '414868',
      'f7768e',
      '9ece6a',
      'e0af68',
      '7aa2f7',
      'bb9af7',
      '7dcfff',
      'c0caf5',
    ],
  );

  /// Bundled light theme using the `tokyo-night-light` palette.
  static final tokyoNightLight = _gogh(
    'tokyo-night-light',
    ThemeVariant.light,
    'tokyo-night',
    'e1e2e7',
    '3760bf',
    const [
      '0f0f14',
      'f52a65',
      '587539',
      '8c6c3e',
      '2e7de9',
      '9854f1',
      '007197',
      '6172b0',
      'a1a6c5',
      'f52a65',
      '587539',
      '8c6c3e',
      '2e7de9',
      '9854f1',
      '007197',
      '3760bf',
    ],
  );

  /// Bundled dark theme using the `gogh-one-half-dark` palette.
  static final goghOneHalfDark = _gogh(
    'gogh-one-half-dark',
    ThemeVariant.dark,
    'gogh-one-half-light',
    '282c34',
    'dcdfe4',
    const [
      '282c34',
      'e06c75',
      '98c379',
      'e5c07b',
      '61afef',
      'c678dd',
      '56b6c2',
      'dcdfe4',
      '282c34',
      'e06c75',
      '98c379',
      'e5c07b',
      '61afef',
      'c678dd',
      '56b6c2',
      'dcdfe4',
    ],
  );

  /// Bundled light theme using the `gogh-one-half-light` palette.
  static final goghOneHalfLight = _gogh(
    'gogh-one-half-light',
    ThemeVariant.light,
    'gogh-one-half-dark',
    'fafafa',
    '383a42',
    const [
      '383a42',
      'e45649',
      '50a14f',
      'c18401',
      '0184bc',
      'a626a4',
      '0997b3',
      'fafafa',
      '4f525e',
      'e45649',
      '50a14f',
      'c18401',
      '0184bc',
      'a626a4',
      '0997b3',
      'fafafa',
    ],
  );

  /// Bundled dark theme using the `gogh-horizon` palette.
  static final goghHorizon = _gogh(
    'gogh-horizon',
    ThemeVariant.dark,
    'catppuccin-latte',
    '1c1e26',
    'd5c1ac',
    const [
      '1c1e26',
      'e95678',
      '09f7a0',
      'fab795',
      '25b0bc',
      'b877db',
      '59e1e3',
      'd5c1ac',
      '5b5858',
      'ec6a88',
      '3fdaa4',
      'fac29a',
      '3fc4de',
      'c075fe',
      '6be6e6',
      'fdf0ed',
    ],
  );

  /// Bundled dark theme using the `gogh-palenight` palette.
  static final goghPalenight = _gogh(
    'gogh-palenight',
    ThemeVariant.dark,
    'catppuccin-latte',
    '292d3e',
    'a6accd',
    const [
      '292d3e',
      'f07178',
      'c3e88d',
      'ffcb6b',
      '82aaff',
      'c792ea',
      '89ddff',
      'a6accd',
      '434758',
      'f8b1b5',
      'd5f2b1',
      'ffe08f',
      'a6c6ff',
      'dfbeff',
      'b2ecf4',
      'ffffff',
    ],
  );

  /// Every bundled theme, in catalog order. 50 entries.
  static final List<Theme> all = List.unmodifiable([
    catppuccinMocha,
    catppuccinLatte,
    catppuccinFrappe,
    catppuccinMacchiato,
    base16GruvboxDarkMedium,
    base16GruvboxDarkHard,
    base16GruvboxLightMedium,
    base16GruvboxLightHard,
    base16SolarizedDark,
    base16SolarizedLight,
    base16TomorrowNight,
    base16Tomorrow,
    base16TomorrowNightEighties,
    base16AtelierForest,
    base16AtelierForestLight,
    base16AtelierHeath,
    base16AtelierHeathLight,
    base16MaterialDarker,
    base16MaterialLighter,
    base16GoogleDark,
    base16GoogleLight,
    base16IaDark,
    base16IaLight,
    base16EdgeDark,
    base16EdgeLight,
    base16StandardizedDark,
    base16StandardizedLight,
    base16HorizonDark,
    base16HorizonLight,
    base16RosePine,
    base16RosePineMoon,
    base16RosePineDawn,
    base16Onedark,
    base16OneLight,
    base16PapercolorDark,
    base16PapercolorLight,
    base16SummerfruitDark,
    base16SummerfruitLight,
    base16Dracula,
    base16Nord,
    base16Ocean,
    base16OceanicNext,
    base16Monokai,
    base16GruvboxMaterialDarkMedium,
    tokyoNight,
    tokyoNightLight,
    goghOneHalfDark,
    goghOneHalfLight,
    goghHorizon,
    goghPalenight,
  ]);

  static final Map<String, Theme> _byName = Map.unmodifiable({
    for (final t in all) t.name: t,
  });

  /// Returns the bundled theme for its `name` slug, or null when absent.
  static Theme? byName(String name) => _byName[name];

  /// The declared opposite-variant sibling of [theme], resolved through the
  /// catalog. Null when [Theme.pair] is unset or names a non-bundled theme.
  static Theme? siblingOf(Theme theme) =>
      theme.pair == null ? null : _byName[theme.pair];

  /// Resolves [theme] into a dark/light [ThemePair].
  ///
  /// The result follows the theme's declared [Theme.pair]. Unpaired or
  /// mismatched declarations fall back to the Catppuccin default pair for the
  /// missing side.
  static ThemePair pairFor(Theme theme) {
    final sibling = siblingOf(theme);
    if (theme.variant == ThemeVariant.dark) {
      return ThemePair(
        dark: theme,
        light: (sibling != null && sibling.variant == ThemeVariant.light)
            ? sibling
            : catppuccinLatte,
      );
    }
    return ThemePair(
      dark: (sibling != null && sibling.variant == ThemeVariant.dark)
          ? sibling
          : catppuccinMocha,
      light: theme,
    );
  }

  /// The default theme pair: catppuccin mocha ↔ latte.
  static final ThemePair defaultPair = ThemePair(
    dark: catppuccinMocha,
    light: catppuccinLatte,
  );
}
