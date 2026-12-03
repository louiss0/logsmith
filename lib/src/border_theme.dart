/// Where the heading is placed along the top rule.
///
/// The heading contains the level badge, logger name, and timestamp for a
/// boxed record.
enum HeadingPlacement {
  /// Align the heading with the left edge of the frame.
  left,

  /// Center the heading within the top rule.
  center,

  /// Align the heading with the right edge of the frame.
  right,
}

/// The immutable glyph set and heading behavior for a boxed record.
///
/// The ASCII set is the limited-terminal fallback. [bold] is only a weight
/// recommendation; an explicitly configured `Style.bold` takes precedence.
final class BorderTheme {
  /// Creates an immutable frame glyph set.
  ///
  /// The positional glyphs are the four corners followed by the top
  /// horizontal and left vertical rules. [bottomHorizontal] defaults to
  /// [horizontal], and [rightVertical] defaults to [vertical].
  const BorderTheme(
    this.name,
    this.topLeft,
    this.topRight,
    this.bottomLeft,
    this.bottomRight,
    this.horizontal,
    this.vertical, {
    String? bottomHorizontal,
    String? rightVertical,
    this.headingPlacement = HeadingPlacement.left,
    this.bold = false,
  }) : bottomHorizontal = bottomHorizontal ?? horizontal,
       rightVertical = rightVertical ?? vertical;

  /// A stable human-readable name for this glyph set.
  final String name;

  /// The glyphs used at the four frame corners.
  final String topLeft, topRight, bottomLeft, bottomRight;

  /// The glyphs used for horizontal and vertical frame rules.
  ///
  /// [bottomHorizontal] and [rightVertical] allow asymmetric frames; otherwise
  /// they mirror [horizontal] and [vertical].
  final String horizontal, vertical, bottomHorizontal, rightVertical;

  /// Where the record heading is placed in the top rule.
  final HeadingPlacement headingPlacement;

  /// Whether renderers should prefer a bold border when no explicit border
  /// weight is configured.
  final bool bold;

  /// Rounded single-line box glyphs.
  static const rounded = BorderTheme('rounded', '╭', '╮', '╰', '╯', '─', '│');

  /// Light square-corner box glyphs with a bold weight hint.
  static const lightSquare = BorderTheme(
    'light-square',
    '┌',
    '┐',
    '└',
    '┘',
    '─',
    '│',
    bold: true,
  );

  /// Heavy box-drawing glyphs.
  static const heavy = BorderTheme('heavy', '┏', '┓', '┗', '┛', '━', '┃');

  /// Double-line box glyphs.
  static const double = BorderTheme('double', '╔', '╗', '╚', '╝', '═', '║');

  /// Double horizontal rules with single vertical rules.
  static const doubleHSingleV = BorderTheme(
    'double-h-single-v',
    '╒',
    '╕',
    '╘',
    '╛',
    '═',
    '│',
  );

  /// Single horizontal rules with double vertical rules.
  static const singleHDoubleV = BorderTheme(
    'single-h-double-v',
    '╓',
    '╖',
    '╙',
    '╜',
    '─',
    '║',
  );

  /// Block glyphs with emphasis on the outer frame edge.
  static const outerBlock = BorderTheme(
    'outer-block',
    '▛',
    '▜',
    '▙',
    '▟',
    '▀',
    '▌',
    bottomHorizontal: '▄',
    rightVertical: '▐',
  );

  /// Solid full-block frame glyphs.
  static const fullBlock = BorderTheme(
    'full-block',
    '█',
    '█',
    '█',
    '█',
    '▀',
    '█',
    bottomHorizontal: '▄',
  );

  /// Dense shaded-block frame glyphs.
  static const shadedDense = BorderTheme(
    'shaded-dense',
    '▓',
    '▓',
    '▓',
    '▓',
    '▓',
    '▓',
  );

  /// Medium shaded-block frame glyphs.
  static const shadedMedium = BorderTheme(
    'shaded-medium',
    '▒',
    '▒',
    '▒',
    '▒',
    '▒',
    '▒',
  );

  /// Light shaded-block frame glyphs.
  static const shadedLight = BorderTheme(
    'shaded-light',
    '░',
    '░',
    '░',
    '░',
    '░',
    '░',
  );

  /// Light dashed frame rules.
  static const dashLight = BorderTheme(
    'dash-light',
    '┌',
    '┐',
    '└',
    '┘',
    '╌',
    '╎',
    bold: true,
  );

  /// Heavy dashed frame rules.
  static const dashHeavy = BorderTheme(
    'dash-heavy',
    '┏',
    '┓',
    '┗',
    '┛',
    '╍',
    '┇',
  );

  /// Triple-dash horizontal frame rules.
  static const tripleDash = BorderTheme(
    'triple-dash',
    '┌',
    '┐',
    '└',
    '┘',
    '┄',
    '┆',
    bold: true,
  );

  /// Quad-dash horizontal frame rules.
  static const quadDash = BorderTheme(
    'quad-dash',
    '┌',
    '┐',
    '└',
    '┘',
    '┈',
    '┊',
    bold: true,
  );

  /// Corner glyphs with blank horizontal and vertical rules.
  static const cornersOnly = BorderTheme(
    'corners-only',
    '⌜',
    '⌝',
    '⌞',
    '⌟',
    ' ',
    ' ',
    bold: true,
  );

  /// Bracket-like corners with vertical side rules.
  static const brackets = BorderTheme(
    'brackets',
    '⌈',
    '⌉',
    '⌊',
    '⌋',
    ' ',
    '│',
    bold: true,
  );
  // Corrects the prototype's accidentally embedded ', bold: true' text.

  /// Parenthesis corners with horizontal rules.
  static const parens = BorderTheme(
    'parens',
    '(',
    ')',
    '(',
    ')',
    '─',
    '│',
    bold: true,
  );

  /// Star ornaments at the frame corners.
  static const star = BorderTheme(
    'star',
    '✦',
    '✦',
    '✦',
    '✦',
    '─',
    '│',
    bold: true,
  );

  /// Diamond ornaments at the frame corners.
  static const diamond = BorderTheme(
    'diamond',
    '◆',
    '◆',
    '◆',
    '◆',
    '─',
    '│',
    bold: true,
  );

  /// Circle ornaments at the frame corners.
  static const circle = BorderTheme(
    'circle',
    '●',
    '●',
    '●',
    '●',
    '─',
    '│',
    bold: true,
  );

  /// Asterisk corners with ASCII rules.
  static const asterisk = BorderTheme(
    'asterisk',
    '*',
    '*',
    '*',
    '*',
    '-',
    '|',
    bold: true,
  );

  /// ASCII-compatible plus, hyphen, and pipe frame glyphs.
  static const ascii = BorderTheme(
    'ascii',
    '+',
    '+',
    '+',
    '+',
    '-',
    '|',
    bold: true,
  );

  /// ASCII-compatible plus corners, equals rules, and pipe sides.
  static const asciiEquals = BorderTheme(
    'ascii-equals',
    '+',
    '+',
    '+',
    '+',
    '=',
    '|',
    bold: true,
  );

  /// Hash-sign corners with ASCII rules.
  static const hash = BorderTheme(
    'hash',
    '#',
    '#',
    '#',
    '#',
    '-',
    '|',
    bold: true,
  );

  /// All bundled frame glyph sets, in catalog order.
  static const values = <BorderTheme>[
    rounded,
    lightSquare,
    heavy,
    double,
    doubleHSingleV,
    singleHDoubleV,
    outerBlock,
    fullBlock,
    shadedDense,
    shadedMedium,
    shadedLight,
    dashLight,
    dashHeavy,
    tripleDash,
    quadDash,
    cornersOnly,
    brackets,
    parens,
    star,
    diamond,
    circle,
    asterisk,
    ascii,
    asciiEquals,
    hash,
  ];
}
