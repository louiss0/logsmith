/// Where the heading is placed along the top rule.
enum HeadingPlacement { left, center, right }

/// Eight glyphs for a boxed record. The ASCII set is the limited-terminal
/// fallback. Weight is a recommendation, overridden by an explicit Style.bold.
final class BorderTheme {
  /// Creates an immutable frame glyph set.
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
  final String name;
  final String topLeft, topRight, bottomLeft, bottomRight;
  final String horizontal, vertical, bottomHorizontal, rightVertical;
  final HeadingPlacement headingPlacement;
  final bool bold;

  static const rounded = BorderTheme('rounded', '╭', '╮', '╰', '╯', '─', '│');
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
  static const heavy = BorderTheme('heavy', '┏', '┓', '┗', '┛', '━', '┃');
  static const double = BorderTheme('double', '╔', '╗', '╚', '╝', '═', '║');
  static const doubleHSingleV = BorderTheme(
    'double-h-single-v',
    '╒',
    '╕',
    '╘',
    '╛',
    '═',
    '│',
  );
  static const singleHDoubleV = BorderTheme(
    'single-h-double-v',
    '╓',
    '╖',
    '╙',
    '╜',
    '─',
    '║',
  );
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
  static const shadedDense = BorderTheme(
    'shaded-dense',
    '▓',
    '▓',
    '▓',
    '▓',
    '▓',
    '▓',
  );
  static const shadedMedium = BorderTheme(
    'shaded-medium',
    '▒',
    '▒',
    '▒',
    '▒',
    '▒',
    '▒',
  );
  static const shadedLight = BorderTheme(
    'shaded-light',
    '░',
    '░',
    '░',
    '░',
    '░',
    '░',
  );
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
  static const dashHeavy = BorderTheme(
    'dash-heavy',
    '┏',
    '┓',
    '┗',
    '┛',
    '╍',
    '┇',
  );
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
