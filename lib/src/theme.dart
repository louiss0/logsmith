import 'border_theme.dart';
import 'color.dart';
import 'level.dart';
import 'style.dart';

enum ThemeVariant { dark, light }

/// Variant-specific severity accents. Light defaults are deliberately darker
/// than their dark siblings; never reuse bright dark accents on white.
final class AccentPalette {
  const AccentPalette({
    required this.trace,
    required this.debug,
    required this.info,
    required this.success,
    required this.warning,
    required this.error,
    required this.fatal,
  });
  final Color trace, debug, info, success, warning, error, fatal;
  Color forLevel(Level level) {
    if (level == Level.success) return success;
    if (level >= Level.fatal) return fatal;
    if (level >= Level.error) return error;
    if (level >= Level.warning) return warning;
    if (level >= Level.info) return info;
    if (level >= Level.debug) return debug;
    return trace;
  }

  static const dark = AccentPalette(
    trace: Color.rgb(147, 153, 178),
    debug: Color.rgb(203, 166, 247),
    info: Color.rgb(137, 180, 250),
    success: Color.rgb(166, 227, 161),
    warning: Color.rgb(249, 226, 175),
    error: Color.rgb(243, 139, 168),
    fatal: Color.rgb(235, 160, 172),
  );
  static const light = AccentPalette(
    trace: Color.rgb(108, 111, 133),
    debug: Color.rgb(136, 57, 239),
    info: Color.rgb(30, 102, 245),
    success: Color.rgb(64, 160, 43),
    warning: Color.rgb(143, 94, 0),
    error: Color.rgb(210, 15, 57),
    fatal: Color.rgb(160, 0, 45),
  );
}

/// A level's optional label/icon, padding and badge border decoration.
final class LevelBadge {
  const LevelBadge({
    this.style = const Style(bold: true),
    this.label,
    this.glyph = '',
    this.padding = 1,
    this.border = const Style(),
  }) : assert(padding >= 0);
  final Style style, border;
  final String? label;
  final String glyph;
  final int padding;
}

/// Typed attr value slots. [Theme.attrValue] remains the general fallback.
final class ValueStyles {
  const ValueStyles({
    this.number = const Style(),
    this.string = const Style(),
    this.boolean = const Style(),
    this.nullValue = const Style(),
    this.url = const Style(underline: true),
    this.duration = const Style(),
  });
  final Style number, string, boolean, nullValue, url, duration;
}

/// Exception rendering slots, separate from the record's message style.
final class ErrorStyles {
  const ErrorStyles({
    this.type = const Style(bold: true),
    this.message = const Style(),
    this.frameFunction = const Style(),
    this.frameLocation = const Style(),
    this.note = const Style(dim: true),
    this.gutter = const Style(),
    this.border = const Style(),
  });
  final Style type, message, frameFunction, frameLocation, note, gutter, border;
}

/// Fixed formatter style slots. Maps supplied to const themes should themselves
/// be const (or caller-owned immutable maps).
class Theme {
  const Theme({
    this.name = '',
    this.variant = ThemeVariant.dark,
    this.pair,
    AccentPalette? accents,
    this.levelBadges = const {},
    this.levelGlyph = const Style(),
    this.timestamp = const Style(dim: true),
    this.loggerName = const Style(bold: true),
    this.message = const Style(),
    this.attrKey = const Style(),
    this.attrValue = const Style(),
    this.separator = const Style(dim: true),
    this.continuation = const Style(dim: true),
    this.muted = const Style(dim: true),
    this.emphasized = const Style(bold: true),
    this.connector = const Style(dim: true),
    this.brackets = const Style(),
    this.caller = const Style(dim: true),
    this.isolate = const Style(),
    this.lineGutter = const Style(dim: true),
    this.ellipsis = const Style(dim: true),
    this.hyperlink = const Style(underline: true),
    this.value = const ValueStyles(),
    this.perKey = const {},
    this.error = const ErrorStyles(),
    this.border = const Style(),
    this.borderTheme = BorderTheme.rounded,
    // Public named parameter intentionally initializes private storage.
    // ignore: prefer_initializing_formals
  }) : _accents = accents;

  /// Declare paired siblings. Select on the pair, not global mutable state.
  /// Terminal background probing can pass its detected variant to forVariant.
  const factory Theme.pair({required Theme dark, required Theme light}) =
      ThemePair;

  final String name;
  final ThemeVariant variant;

  /// Name of the paired opposite-variant sibling theme (e.g.
  /// `'catppuccin-latte'` from `'catppuccin-mocha'`). Stored as a name rather
  /// than a `Theme` reference because the pairing is mutually recursive —
  /// resolve it via `Themes.byName` / `Themes.siblingOf`. Null means
  /// unpaired: variant auto-switch falls back to the catppuccin default pair.
  final String? pair;
  final AccentPalette? _accents;
  AccentPalette get accents =>
      _accents ??
      (variant == ThemeVariant.dark ? AccentPalette.dark : AccentPalette.light);

  /// Keyed by Level.name, since Level overrides equality and cannot be used
  /// as a key in a Dart constant map. Supports custom level names too.
  final Map<String, LevelBadge> levelBadges;
  final Style levelGlyph, timestamp, loggerName, message, attrKey, attrValue;
  final Style separator, continuation, muted, emphasized, connector, brackets;
  final Style caller, isolate, lineGutter, ellipsis, hyperlink, border;
  final ValueStyles value;
  final Map<String, Style> perKey;
  final ErrorStyles error;
  final BorderTheme borderTheme;

  Theme forVariant(ThemeVariant variant) => this;
  Color accentFor(Level level) => accents.forLevel(level);
  LevelBadge badgeFor(Level level) {
    final badge = levelBadges[level.name] ?? const LevelBadge();
    return LevelBadge(
      style: badge.style.copyWith(fg: badge.style.fg ?? accentFor(level)),
      label: badge.label ?? level.name,
      glyph: badge.glyph,
      padding: badge.padding,
      border: badge.border,
    );
  }

  Style borderFor(Level level) => border.copyWith(
    fg: border.fg ?? accentFor(level),
    bold: border.bold ?? borderTheme.bold,
  );
  Style valueForKey(String key) => perKey[key] ?? attrValue;
}

/// An explicit immutable sibling declaration; both variants retain their own
/// complete slots and accents rather than inheriting the other's colors.
final class ThemePair extends Theme {
  const ThemePair({required this.dark, required this.light});
  final Theme dark, light;
  @override
  Theme forVariant(ThemeVariant variant) =>
      variant == ThemeVariant.dark ? dark : light;
}
