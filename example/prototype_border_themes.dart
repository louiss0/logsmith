// PROTOTYPE — throwaway. Answers: "what should the ~25 boxed-border themes look like?"
// Run: dart run example/prototype_border_themes.dart
// Each candidate renders the same boxed log entry: heading (level+name+time) in the
// top rule, message + attrs as the body. Not production code — a menu to curate from.

class BorderSet {
  const BorderSet(
    this.name,
    this.tl,
    this.tr,
    this.bl,
    this.br,
    this.h,
    this.v, {
    this.hb,
    this.vr,
    this.bold = false,
    this.note = '',
  });

  final String name;
  final String tl, tr, bl, br, h, v;
  final String? hb, vr; // bottom-horizontal + right-vertical overrides
  final bool bold;
  final String note;
}

const sets = <BorderSet>[
  BorderSet('rounded', '╭', '╮', '╰', '╯', '─', '│', note: 'default candidate'),
  BorderSet('light-square', '┌', '┐', '└', '┘', '─', '│', bold: true),
  BorderSet('heavy', '┏', '┓', '┗', '┛', '━', '┃'),
  BorderSet('double', '╔', '╗', '╚', '╝', '═', '║'),
  BorderSet('double-h-single-v', '╒', '╕', '╘', '╛', '═', '│'),
  BorderSet('single-h-double-v', '╓', '╖', '╙', '╜', '─', '║'),
  BorderSet('outer-block', '▛', '▜', '▙', '▟', '▀', '▌', hb: '▄', vr: '▐'),
  BorderSet('full-block', '█', '█', '█', '█', '▀', '█', hb: '▄'),
  BorderSet('shaded-dense', '▓', '▓', '▓', '▓', '▓', '▓'),
  BorderSet('shaded-medium', '▒', '▒', '▒', '▒', '▒', '▒'),
  BorderSet('shaded-light', '░', '░', '░', '░', '░', '░'),
  BorderSet('dash-light', '┌', '┐', '└', '┘', '╌', '╎', bold: true),
  BorderSet('dash-heavy', '┏', '┓', '┗', '┛', '╍', '┇'),
  BorderSet('triple-dash', '┌', '┐', '└', '┘', '┄', '┆', bold: true),
  BorderSet('quad-dash', '┌', '┐', '└', '┘', '┈', '┊', bold: true),
  BorderSet(
    'corners-only',
    '⌜',
    '⌝',
    '⌞',
    '⌟',
    ' ',
    ' ',
    note: 'floating heading, no rules',
    bold: true,
  ),
  BorderSet('brackets', '⌈', '⌉', '⌊', '⌋', ' ', '│', bold: true),
  BorderSet('parens', '(', ', bold: true)', '(', ')', '─', '│'),
  BorderSet('star', '✦', '✦', '✦', '✦', '─', '│', bold: true),
  BorderSet('diamond', '◆', '◆', '◆', '◆', '─', '│', bold: true),
  BorderSet('circle', '●', '●', '●', '●', '─', '│', bold: true),
  BorderSet('asterisk', '*', '*', '*', '*', '-', '|', bold: true),
  BorderSet('ascii', '+', '+', '+', '+', '-', '|', bold: true),
  BorderSet('ascii-equals', '+', '+', '+', '+', '=', '|', bold: true),
  BorderSet('hash', '#', '#', '#', '#', '-', '|', bold: true),
];

String render(BorderSet b) {
  const heading = ' ERROR  billing  14:03:11 ';
  const body = [
    'charge retry exhausted',
    'attempts = 3',
    'last_error = connection reset by peer',
  ];
  const width = 46;

  final topFill = width - heading.length - 4;
  final hb = b.hb ?? b.h;
  final vr = b.vr ?? b.v;
  final buf = StringBuffer()
    ..writeln('${b.tl}${b.h} $heading ${b.h * topFill}${b.tr}');
  for (final line in body) {
    buf.writeln('${b.v}  $line${' ' * (width - line.length - 4)}  $vr');
  }
  buf.write('${b.bl}${hb * (width - 2)}${b.br}');
  final out = buf.toString();
  return b.bold ? '\x1B[1m$out\x1B[0m' : out;
}

void main() {
  for (final s in sets) {
    final note = s.note.isEmpty ? '' : '   // ${s.note}';
    final tag = s.bold ? '  [bold recommended]' : '';
    print('── ${s.name}$tag $note');
    print(render(s));
    print('');
  }
}
