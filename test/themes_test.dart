import 'package:logsmith/logsmith.dart';
import 'package:test/test.dart';

void main() {
  group('catalog', () {
    test('bundles exactly 50 themes with unique names and accessors', () {
      expect(Themes.all, hasLength(50));
      expect(Themes.all.map((t) => t.name).toSet(), hasLength(50));
      for (final t in Themes.all) {
        expect(Themes.byName(t.name), same(t));
      }
      // Corpus split: 40 base16 + 4 catppuccin + 6 Gogh.
      expect(
        Themes.all.where((t) => t.name.startsWith('base16-')),
        hasLength(40),
      );
      expect(
        Themes.all.where((t) => t.name.startsWith('catppuccin-')),
        hasLength(4),
      );
      expect(
        Themes.all.where(
          (t) =>
              !t.name.startsWith('base16-') &&
              !t.name.startsWith('catppuccin-'),
        ),
        hasLength(6),
      );
      // Flat accessors exist and carry the right variants.
      expect(Themes.catppuccinMocha.variant, ThemeVariant.dark);
      expect(Themes.catppuccinLatte.variant, ThemeVariant.light);
      expect(Themes.base16Dracula.variant, ThemeVariant.dark);
      expect(Themes.tokyoNight.variant, ThemeVariant.dark);
      expect(Themes.tokyoNightLight.variant, ThemeVariant.light);
    });

    test('default pair is catppuccin mocha dark / latte light', () {
      expect(
        Themes.defaultPair.forVariant(ThemeVariant.dark),
        same(Themes.catppuccinMocha),
      );
      expect(
        Themes.defaultPair.forVariant(ThemeVariant.light),
        same(Themes.catppuccinLatte),
      );
    });
  });

  group('pairing integrity', () {
    test('every theme declares a pair that resolves and reciprocates', () {
      for (final t in Themes.all) {
        expect(t.pair, isNotNull, reason: t.name);
        final sibling = Themes.siblingOf(t);
        expect(sibling, isNotNull, reason: '${t.name} → ${t.pair}');
        expect(
          sibling!.variant,
          isNot(t.variant),
          reason: '${t.name} pairs same-variant ${sibling.name}',
        );
        // Reciprocity, or an intentional catppuccin fallback target.
        final reciprocates = sibling.pair == t.name;
        final isCatppuccinFallback =
            sibling.name == 'catppuccin-mocha' ||
            sibling.name == 'catppuccin-latte';
        expect(
          reciprocates || isCatppuccinFallback,
          isTrue,
          reason: '${t.name} → ${sibling.name} does not point back',
        );
      }
    });

    test('natural sibling pairs round-trip both ways', () {
      for (final name in [
        ('base16-solarized-dark', 'base16-solarized-light'),
        ('base16-onedark', 'base16-one-light'),
        ('tokyo-night', 'tokyo-night-light'),
        ('gogh-one-half-dark', 'gogh-one-half-light'),
        ('catppuccin-mocha', 'catppuccin-latte'),
      ]) {
        final a = Themes.byName(name.$1)!;
        final b = Themes.byName(name.$2)!;
        expect(Themes.siblingOf(a), same(b));
        expect(Themes.siblingOf(b), same(a));
      }
    });

    test('pairFor follows declarations and catppuccin fallback', () {
      final draculaPair = Themes.pairFor(Themes.base16Dracula);
      expect(
        draculaPair.forVariant(ThemeVariant.dark),
        same(Themes.base16Dracula),
      );
      expect(
        draculaPair.forVariant(ThemeVariant.light),
        same(Themes.catppuccinLatte),
      );
      final lattePair = Themes.pairFor(Themes.catppuccinLatte);
      expect(
        lattePair.forVariant(ThemeVariant.dark),
        same(Themes.catppuccinMocha),
      );
      // Unpaired custom theme falls back fully to the catppuccin default.
      const orphan = Theme(name: 'orphan');
      final resolved = Themes.pairFor(orphan);
      expect(
        resolved.forVariant(ThemeVariant.light),
        same(Themes.catppuccinLatte),
      );
      expect(Themes.siblingOf(orphan), isNull);
    });
  });

  group('derivation table', () {
    test('solarized-dark slots match the documented base16 mapping', () {
      final t = Themes.base16SolarizedDark;
      Color hex(int v) => Color.rgb(v >> 16 & 0xff, v >> 8 & 0xff, v & 0xff);
      // base00..base0F for solarized-dark.
      final p = [
        0x002b36,
        0x073642,
        0x586e75,
        0x657b83,
        0x839496,
        0x93a1a1,
        0xeee8d5,
        0xfdf6e3,
        0xdc322f,
        0xcb4b16,
        0xb58900,
        0x859900,
        0x2aa198,
        0x268bd2,
        0x6c71c4,
        0xd33682,
      ].map(hex).toList();
      // Accents: trace=04 debug=0E info=0D success=0B warn=0A error=08 fatal=09.
      expect(t.accents.trace, p[0x04]);
      expect(t.accents.debug, p[0x0E]);
      expect(t.accents.info, p[0x0D]);
      expect(t.accents.success, p[0x0B]);
      expect(t.accents.warning, p[0x0A]);
      expect(t.accents.error, p[0x08]);
      expect(t.accents.fatal, p[0x09]);
      // Ramp slots.
      expect(t.timestamp.fg, p[0x03]);
      expect(t.timestamp.dim, isTrue);
      expect(t.muted.fg, p[0x03]);
      expect(t.separator.fg, p[0x03]);
      expect(t.brackets.fg, p[0x03]);
      expect(t.loggerName.fg, p[0x06]);
      expect(t.loggerName.bold, isTrue);
      expect(t.message.fg, p[0x05]);
      expect(t.attrKey.fg, p[0x0D]);
      expect(t.attrValue.fg, p[0x05]);
      expect(t.emphasized.fg, p[0x0F]);
      expect(t.emphasized.bold, isTrue);
      expect(t.hyperlink.fg, p[0x0C]);
      expect(t.hyperlink.underline, isTrue);
      // Typed values.
      expect(t.value.number.fg, p[0x09]);
      expect(t.value.string.fg, p[0x0B]);
      expect(t.value.boolean.fg, p[0x0E]);
      expect(t.value.nullValue.fg, p[0x03]);
      expect(t.value.url.fg, p[0x0C]);
      expect(t.value.duration.fg, p[0x0A]);
      // Error sub-slots.
      expect(t.error.type.fg, p[0x08]);
      expect(t.error.frameLocation.fg, p[0x0D]);
      expect(t.error.note.fg, p[0x03]);
      // Border stays unset → level accent wins.
      expect(t.border.fg, isNull);
      expect(t.borderFor(Level.error).fg, p[0x08]);
    });

    test('every bundled theme has fully derived accents and ramp slots', () {
      for (final t in Themes.all) {
        expect(t.accents.error, isNot(t.accents.success), reason: t.name);
        expect(t.muted.fg, isNotNull, reason: t.name);
        expect(t.attrKey.fg, isNotNull, reason: t.name);
        expect(t.attrValue.fg, isNotNull, reason: t.name);
        expect(t.value.number.fg, isNotNull, reason: t.name);
        expect(t.error.type.fg, isNotNull, reason: t.name);
      }
    });
  });

  group('light-variant accents', () {
    test('light themes never reuse the dark accent palette', () {
      for (final t in Themes.all) {
        if (t.variant != ThemeVariant.light) continue;
        expect(
          t.accents.warning,
          isNot(AccentPalette.dark.warning),
          reason: t.name,
        );
        expect(
          t.accents.error,
          isNot(AccentPalette.dark.error),
          reason: t.name,
        );
        // Light accents are visibly darker than pure bright primaries:
        // no accent channel may sit in the top-10% luminance band together.
        final w = t.accents.warning;
        final lum = 0.2126 * w.red! + 0.7152 * w.green! + 0.0722 * w.blue!;
        expect(lum, lessThan(230), reason: '${t.name} warning too bright');
      }
    });

    test('paired light siblings have their own accent colors', () {
      for (final t in Themes.all) {
        if (t.variant != ThemeVariant.light) continue;
        final dark = Themes.siblingOf(t);
        if (dark == null || dark.variant != ThemeVariant.dark) continue;
        expect(t.accents.warning, isNot(dark.accents.warning), reason: t.name);
        expect(t.accentFor(Level.error), isNot(dark.accentFor(Level.error)));
      }
    });
  });
}
