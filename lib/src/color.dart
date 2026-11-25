import 'dart:async';
import 'dart:io';

/// The maximum color depth supported by an output target.
enum ColorProfile { ansi16, ansi256, truecolor }

/// An ANSI color, xterm palette index, or 24-bit RGB color.
final class Color {
  const Color.ansi(int index)
    : assert(index >= 0 && index < 16),
      index = index,
      red = null,
      green = null,
      blue = null;
  const Color.indexed(int index)
    : assert(index >= 0 && index < 256),
      index = index,
      red = null,
      green = null,
      blue = null;
  const Color.rgb(int red, int green, int blue)
    : assert(red >= 0 && red <= 255),
      assert(green >= 0 && green <= 255),
      assert(blue >= 0 && blue <= 255),
      red = red,
      green = green,
      blue = blue,
      index = null;

  final int? index;
  final int? red, green, blue;

  static const _ansi = <(int, int, int)>[
    (0, 0, 0),
    (128, 0, 0),
    (0, 128, 0),
    (128, 128, 0),
    (0, 0, 128),
    (128, 0, 128),
    (0, 128, 128),
    (192, 192, 192),
    (128, 128, 128),
    (255, 0, 0),
    (0, 255, 0),
    (255, 255, 0),
    (0, 0, 255),
    (255, 0, 255),
    (0, 255, 255),
    (255, 255, 255),
  ];

  static (int, int, int) _rgb(int i) {
    if (i < 16) return _ansi[i];
    if (i >= 232) {
      final v = 8 + (i - 232) * 10;
      return (v, v, v);
    }
    const steps = [0, 95, 135, 175, 215, 255];
    final n = i - 16;
    return (steps[n ~/ 36], steps[(n ~/ 6) % 6], steps[n % 6]);
  }

  /// Nearest Euclidean RGB match in the standard xterm palette.
  /// Ties prefer the lower index. Existing supported indexes are preserved.
  Color quantize(ColorProfile profile) {
    final limit = profile == ColorProfile.ansi16 ? 16 : 256;
    if (profile == ColorProfile.truecolor ||
        (index != null && index! < limit)) {
      return this;
    }
    final (r, g, b) = index == null ? (red!, green!, blue!) : _rgb(index!);
    var nearest = 0;
    var distance = 1 << 30;
    for (var i = 0; i < limit; i++) {
      final (pr, pg, pb) = _rgb(i);
      final d = (r - pr) * (r - pr) + (g - pg) * (g - pg) + (b - pb) * (b - pb);
      if (d < distance) {
        nearest = i;
        distance = d;
      }
    }
    return Color.indexed(nearest);
  }

  String sgr({required bool background, required ColorProfile profile}) {
    final c = quantize(profile);
    final base = background ? 48 : 38;
    if (c.index == null) return '$base;2;${c.red};${c.green};${c.blue}';
    final i = c.index!;
    if (i < 8) return '${(background ? 40 : 30) + i}';
    if (i < 16) return '${(background ? 100 : 90) + i - 8}';
    return '$base;5;$i';
  }

  @override
  bool operator ==(Object other) =>
      other is Color &&
      index == other.index &&
      red == other.red &&
      green == other.green &&
      blue == other.blue;
  @override
  int get hashCode => Object.hash(index, red, green, blue);
}

/// Output-specific color policy. Force overrides NO_COLOR and TTY detection.
/// Use [run] for async-safe, nested overrides without global state.
final class ColorPolicy {
  const ColorPolicy({
    this.isTerminal = true,
    this.noColor = false,
    this.forceColor,
    this.profile = ColorProfile.truecolor,
  });
  final bool isTerminal, noColor;
  final bool? forceColor;
  final ColorProfile profile;
  bool get enabled => forceColor ?? (isTerminal && !noColor);

  factory ColorPolicy.detect({
    bool? isTerminal,
    Map<String, String>? environment,
    bool? forceColor,
    ColorProfile? profile,
  }) {
    final env = environment ?? Platform.environment;
    final term = env['TERM'] ?? '';
    final colorTerm = env['COLORTERM'] ?? '';
    return ColorPolicy(
      isTerminal: isTerminal ?? stdout.hasTerminal,
      noColor: env.containsKey('NO_COLOR'),
      forceColor: forceColor,
      profile:
          profile ??
          (colorTerm == 'truecolor' || colorTerm == '24bit'
              ? ColorProfile.truecolor
              : term.contains('256color')
              ? ColorProfile.ansi256
              : ColorProfile.ansi16),
    );
  }

  static final Object _zoneKey = Object();
  static ColorPolicy get current =>
      Zone.current[_zoneKey] as ColorPolicy? ?? ColorPolicy.detect();
  static T run<T>(ColorPolicy policy, T Function() body) =>
      runZoned(body, zoneValues: {_zoneKey: policy});
  String apply(String text) => enabled ? text : stripAnsi(text);
}

final _ansiPattern = RegExp(
  r'\x1B\][^\x07\x1B]*(?:\x07|\x1B\\)|\x1B\[[0-?]*[ -/]*[@-~]|\x1B[@-_]',
);

/// Removes CSI styling/control sequences and OSC sequences (including links).
String stripAnsi(String text) => text.replaceAll(_ansiPattern, '');

/// String sink wrapper for a target's policy. Write complete escape sequences
/// in each call (as Style.apply does); arbitrary chunked byte streams are not
/// parsed incrementally. The wrapped sink remains owned by its caller.
final class AnsiSink implements StringSink {
  AnsiSink(this.sink, {ColorPolicy? policy})
    : policy = policy ?? ColorPolicy.current;
  final StringSink sink;
  final ColorPolicy policy;
  @override
  void write(Object? object) => sink.write(policy.apply('$object'));
  @override
  void writeln([Object? object = '']) {
    write(object);
    sink.writeln();
  }

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      write(objects.join(separator));
  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));
}
