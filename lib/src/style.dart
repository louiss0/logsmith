import 'color.dart';

/// An immutable ANSI style with inheritable slots.
///
/// A null attribute means “inherit” or “unspecified”; an explicit false is a
/// real value and therefore overrides an inherited true. This distinction is
/// especially important for boolean attributes such as boldness.
final class Style {
  /// Creates an immutable ANSI style with inheritable slots.
  const Style({
    this.fg,
    this.bg,
    this.bold,
    this.dim,
    this.italic,
    this.underline,
    this.blink,
    this.inverse,
    this.hidden,
    this.strikethrough,
  });

  /// The foreground and background colors, or null when inherited.
  final Color? fg, bg;

  /// Boolean text attributes, or null when inherited.
  ///
  /// Explicit false values disable the corresponding rendition even when a
  /// fallback style enables it.
  final bool? bold,
      dim,
      italic,
      underline,
      blink,
      inverse,
      hidden,
      strikethrough;

  /// Returns a copy with the supplied non-null values replacing current ones.
  ///
  /// Because null means “unchanged” in this method, `copyWith` cannot clear
  /// an already-set slot. Construct a new [Style] directly when a slot must
  /// return to the inherited state.
  Style copyWith({
    Color? fg,
    Color? bg,
    bool? bold,
    bool? dim,
    bool? italic,
    bool? underline,
    bool? blink,
    bool? inverse,
    bool? hidden,
    bool? strikethrough,
  }) => Style(
    fg: fg ?? this.fg,
    bg: bg ?? this.bg,
    bold: bold ?? this.bold,
    dim: dim ?? this.dim,
    italic: italic ?? this.italic,
    underline: underline ?? this.underline,
    blink: blink ?? this.blink,
    inverse: inverse ?? this.inverse,
    hidden: hidden ?? this.hidden,
    strikethrough: strikethrough ?? this.strikethrough,
  );

  /// Returns this style with unset properties inherited from [base].
  ///
  /// Explicit false values still win over true values in [base].
  Style fallback(Style base) => Style(
    fg: fg ?? base.fg,
    bg: bg ?? base.bg,
    bold: bold ?? base.bold,
    dim: dim ?? base.dim,
    italic: italic ?? base.italic,
    underline: underline ?? base.underline,
    blink: blink ?? base.blink,
    inverse: inverse ?? base.inverse,
    hidden: hidden ?? base.hidden,
    strikethrough: strikethrough ?? base.strikethrough,
  );

  /// Applies this style to [text] at the color depth described by [policy].
  ///
  /// Nested reset sequences are reopened so surrounding terminal styles do not
  /// leak into the styled text. When [policy] is omitted, the current detected
  /// terminal policy is used. If styling is disabled, SGR styling is stripped
  /// while non-styling terminal sequences are preserved.
  String apply(String text, {ColorPolicy? policy}) {
    final target = policy ?? ColorPolicy.current;
    if (!target.enabled) return stripAnsiStyling(text);
    final codes = <String>[
      if (bold == true) '1',
      if (dim == true) '2',
      if (italic == true) '3',
      if (underline == true) '4',
      if (blink == true) '5',
      if (inverse == true) '7',
      if (hidden == true) '8',
      if (strikethrough == true) '9',
      if (fg != null) fg!.sgr(background: false, profile: target.profile),
      if (bg != null) bg!.sgr(background: true, profile: target.profile),
    ];
    if (codes.isEmpty || text.isEmpty) return text;
    final open = '\x1b[${codes.join(';')}m';
    return '$open${text.replaceAll('\x1b[0m', '\x1b[0m$open')}\x1b[0m';
  }
}
