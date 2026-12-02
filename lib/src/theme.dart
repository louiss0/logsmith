import 'border_theme.dart';
import 'color.dart';
import 'level.dart';
import 'style.dart';
import 'themes.dart';

/// Visual theme variant.
enum ThemeVariant {
  /// A theme designed for a dark terminal background.
  dark,

  /// A theme designed for a light terminal background.
  light,
}

/// Variant-specific severity accents. Light defaults are deliberately darker
/// than their dark siblings; never reuse bright dark accents on white.
final class AccentPalette {
  /// Creates severity accent colors for one theme variant.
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
  /// Creates a level badge presentation configuration.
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
  /// Creates typed attr value style slots.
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
  /// Creates error presentation style slots.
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
  /// Creates an immutable terminal theme.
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

  /// An explicit dark↔light pair is declared with [ThemePair]; selection
  /// happens on the pair, not global mutable state — terminal background
  /// probing can pass its detected variant to [ThemePair.forVariant].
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

  /// Secondary metadata slots inherit unset properties from [muted] when
  /// rendered; important content slots such as [message] and
  /// [ErrorStyles.type] inherit from [emphasized]. Explicit slot values,
  /// including false booleans, always win.
  final Style separator, continuation, muted, emphasized, connector, brackets;

  /// Style slot for the compact isolate identity rendered when a logger
  /// opts into isolate capture.
  final Style isolate;

  final Style caller, lineGutter, ellipsis, hyperlink, border;
  final ValueStyles value;
  final Map<String, Style> perKey;
  final ErrorStyles error;
  final BorderTheme borderTheme;

  /// Returns the theme to render with for [variant].
  ///
  /// A theme already on the requested variant returns itself. Otherwise
  /// the declared [pair] name is resolved through the bundled catalog
  /// (`Themes.siblingOf`); if the sibling exists and matches [variant]
  /// it is returned. Themes without a resolvable sibling fall back to
  /// the catppuccin default pair — the spec'd fallback pairing (spec §6).
  ///
  /// `theme.dart` imports `themes.dart` for this lookup while
  /// `themes.dart` already imports `theme.dart` — a deliberate cycle:
  /// the alternative (an injected lookup registry) adds global mutable
  /// wiring for no behavioral gain, and Dart resolves the cycle lazily.
  Theme forVariant(ThemeVariant variant) {
    if (variant == this.variant) return this;
    final sibling = Themes.siblingOf(this);
    if (sibling != null && sibling.variant == variant) return sibling;
    return variant == ThemeVariant.dark
        ? Themes.catppuccinMocha
        : Themes.catppuccinLatte;
  }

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

/// An explicit immutable dark↔light pair: selects between two complete
/// themes by variant. Deliberately **not** a [Theme] — a pair holds two
/// themes by composition rather than inheriting an unrelated third
/// configuration's slots and accents.
///
/// Obtain one via `ThemePair(dark: ..., light: ...)`,
/// `Themes.pairFor`, or `Themes.defaultPair`.
final class ThemePair {
  /// Creates an immutable dark/light theme pair.
  const ThemePair({required this.dark, required this.light});

  /// The theme rendered for [ThemeVariant.dark].
  final Theme dark;

  /// The theme rendered for [ThemeVariant.light].
  final Theme light;

  /// The [dark] or [light] theme for [variant].
  Theme forVariant(ThemeVariant variant) =>
      variant == ThemeVariant.dark ? dark : light;
}
