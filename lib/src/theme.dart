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

  /// Accent colors for each built-in severity.
  final Color trace, debug, info, success, warning, error, fatal;

  /// Returns the accent appropriate for [level].
  ///
  /// Custom levels select the accent of the highest built-in threshold whose
  /// numeric severity is not greater than the custom value; levels below debug
  /// use [trace].
  Color forLevel(Level level) {
    if (level == Level.success) return success;
    if (level >= Level.fatal) return fatal;
    if (level >= Level.error) return error;
    if (level >= Level.warning) return warning;
    if (level >= Level.info) return info;
    if (level >= Level.debug) return debug;
    return trace;
  }

  /// Default accents tuned for dark terminal backgrounds.
  static const dark = AccentPalette(
    trace: Color.rgb(147, 153, 178),
    debug: Color.rgb(203, 166, 247),
    info: Color.rgb(137, 180, 250),
    success: Color.rgb(166, 227, 161),
    warning: Color.rgb(249, 226, 175),
    error: Color.rgb(243, 139, 168),
    fatal: Color.rgb(235, 160, 172),
  );

  /// Default accents tuned for light terminal backgrounds.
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

  /// Text style for the badge label and glyph.
  final Style style;

  /// Border decoration around the badge.
  final Style border;

  /// Display label, or null to use the level's standard name.
  final String? label;

  /// Optional icon or symbol rendered with the label.
  final String glyph;

  /// Horizontal padding cells on each side of the badge content.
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

  /// Styles used for numbers, strings, booleans, explicit nulls, URLs, and
  /// durations.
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

  /// Styles for the error type, message, stack-frame function and location,
  /// explanatory notes, gutter, and enclosing border.
  final Style type, message, frameFunction, frameLocation, note, gutter, border;
}

/// A fixed set of formatter style slots for terminal output.
///
/// Themes are immutable configuration values. Maps supplied to const themes
/// should themselves be const (or caller-owned immutable maps). Unset style
/// slots inherit through the fallback rules documented on [Style].
class Theme {
  /// Creates an immutable terminal theme.
  ///
  /// When [accents] is omitted, a variant-appropriate default palette is
  /// selected. [borderTheme] supplies default boxed-frame glyphs and can be
  /// overridden per terminal logger.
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

  /// The stable display or lookup name of this theme.
  final String name;

  /// Whether this theme is designed for a dark or light terminal background.
  final ThemeVariant variant;

  /// Name of the paired opposite-variant sibling theme (e.g.
  /// `'catppuccin-latte'` from `'catppuccin-mocha'`).
  ///
  /// The sibling is stored as a name rather than a `Theme` reference because
  /// pairing is mutually recursive. Resolve it with `Themes.byName` or
  /// `Themes.siblingOf`. Null means unpaired: variant auto-switching falls
  /// back to the Catppuccin default pair.
  final String? pair;

  final AccentPalette? _accents;

  /// Severity accent colors for this theme.
  ///
  /// Returns the explicitly supplied palette or the default palette for
  /// [variant].
  AccentPalette get accents =>
      _accents ??
      (variant == ThemeVariant.dark ? AccentPalette.dark : AccentPalette.light);

  /// Badge configuration keyed by [Level.name].
  ///
  /// Levels cannot be constant-map keys because [Level] overrides equality.
  /// Custom level names may be given entries here as well.
  final Map<String, LevelBadge> levelBadges;

  /// Styles for level glyphs, timestamps, logger names, messages, attribute
  /// keys, and untyped attribute values.
  final Style levelGlyph, timestamp, loggerName, message, attrKey, attrValue;

  /// Styles for separators, continuations, muted metadata, emphasized content,
  /// connectors, and grouping brackets.
  ///
  /// Secondary metadata slots inherit unset properties from [muted] when
  /// rendered; important content slots such as [message] and
  /// [ErrorStyles.type] inherit from [emphasized]. Explicit slot values,
  /// including false booleans, always win.
  final Style separator, continuation, muted, emphasized, connector, brackets;

  /// Style slot for the compact isolate identity rendered when a logger
  /// opts into isolate capture.
  final Style isolate;

  /// Styles for caller locations, line gutters, truncation ellipses,
  /// hyperlinks, and boxed-record borders.
  final Style caller, lineGutter, ellipsis, hyperlink, border;

  /// Styles for typed scalar attribute values.
  final ValueStyles value;

  /// Per-attribute-key overrides for [attrValue].
  final Map<String, Style> perKey;

  /// Styles used when rendering errors and stack traces.
  final ErrorStyles error;

  /// Default glyph set used for boxed records.
  final BorderTheme borderTheme;

  /// Returns the theme to render for [variant].
  ///
  /// A theme already on the requested variant returns itself. Otherwise the
  /// declared [pair] name is resolved through the bundled catalog; a matching
  /// sibling is returned when available. Themes without a resolvable sibling
  /// fall back to the Catppuccin default pair.
  Theme forVariant(ThemeVariant variant) {
    if (variant == this.variant) return this;
    final sibling = Themes.siblingOf(this);
    if (sibling != null && sibling.variant == variant) return sibling;
    return variant == ThemeVariant.dark
        ? Themes.catppuccinMocha
        : Themes.catppuccinLatte;
  }

  /// Returns the severity accent color for [level].
  Color accentFor(Level level) => accents.forLevel(level);

  /// Returns the effective badge for [level].
  ///
  /// Missing badge entries use the default configuration, with the level
  /// accent filling an unspecified foreground and the standard level name
  /// filling an unspecified label.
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

  /// Returns the effective border style for [level].
  ///
  /// Unspecified foreground and weight inherit the level accent and the
  /// [borderTheme] weight hint respectively.
  Style borderFor(Level level) => border.copyWith(
    fg: border.fg ?? accentFor(level),
    bold: border.bold ?? borderTheme.bold,
  );

  /// Returns the attribute value style for [key].
  ///
  /// A [perKey] override wins; otherwise the general [attrValue] style is
  /// used. Typed scalar styles in [value] are applied by the formatter when
  /// it knows the value type.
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
