import 'dart:async';
import 'dart:io';

import 'record.dart';
import 'record_aware_sink.dart';

/// The maximum color depth supported by an output target.
enum ColorProfile {
  /// The original 16-color ANSI palette.
  ansi16,

  /// The xterm 256-color palette.
  ansi256,

  /// Direct 24-bit RGB color.
  truecolor,
}

/// An ANSI color, xterm palette index, or 24-bit RGB color.
///
/// Construct colors with [Color.ansi], [Color.indexed], or [Color.rgb]. The
/// rendering layer quantizes colors to the target [ColorProfile] when needed.
final class Color {
  /// Creates a color in the original 16-color ANSI palette.
  ///
  /// Valid indexes are 0 through 15. Range enforcement uses Dart assertions.
  const Color.ansi(int index)
    : assert(index >= 0 && index < 16),
      index = index,
      red = null,
      green = null,
      blue = null;

  /// Creates a color in the xterm 256-color palette.
  ///
  /// Valid indexes are 0 through 255. Range enforcement uses Dart assertions.
  const Color.indexed(int index)
    : assert(index >= 0 && index < 256),
      index = index,
      red = null,
      green = null,
      blue = null;

  /// Creates a 24-bit RGB color.
  ///
  /// Each channel ranges from 0 through 255. Range enforcement uses Dart
  /// assertions.
  const Color.rgb(int red, int green, int blue)
    : assert(red >= 0 && red <= 255),
      assert(green >= 0 && green <= 255),
      assert(blue >= 0 && blue <= 255),
      red = red,
      green = green,
      blue = blue,
      index = null;

  /// The palette index for ANSI or xterm colors; null for RGB colors.
  final int? index;

  /// The red, green, and blue channels for RGB colors; null for palette
  /// colors.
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

  /// Returns this color constrained to [profile].
  ///
  /// Truecolor output preserves the color unchanged. Lower-depth profiles use
  /// the nearest Euclidean RGB match in the standard xterm palette; ties
  /// prefer the lower index. Existing supported indexes are preserved.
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

  /// Returns the SGR color parameter for this color.
  ///
  /// Set [background] to select the background form of the sequence. The
  /// result is first constrained to [profile].
  String sgr({required bool background, required ColorProfile profile}) {
    final c = quantize(profile);
    final base = background ? 48 : 38;
    if (c.index == null) return '$base;2;${c.red};${c.green};${c.blue}';
    final i = c.index!;
    if (i < 8) return '${(background ? 40 : 30) + i}';
    if (i < 16) return '${(background ? 100 : 90) + i - 8}';
    return '$base;5;$i';
  }

  /// Colors are equal when they use the same representation and channel or
  /// index values.
  ///
  /// An RGB color is not considered equal to a visually similar palette index.
  @override
  bool operator ==(Object other) =>
      other is Color &&
      index == other.index &&
      red == other.red &&
      green == other.green &&
      blue == other.blue;

  /// Hash code consistent with color equality.
  @override
  int get hashCode => Object.hash(index, red, green, blue);
}

/// Terminal capability information exposed by an output target. Unknown
/// custom sinks are treated as non-terminals unless they implement this.
abstract interface class TerminalCapabilities {
  bool get isTerminal;
  bool get supportsAnsiEscapes;
}

(bool, bool) _capabilitiesForSink(StringSink sink) {
  if (identical(sink, stdout)) {
    return (stdout.hasTerminal, stdout.supportsAnsiEscapes);
  }
  if (identical(sink, stderr)) {
    return (stderr.hasTerminal, stderr.supportsAnsiEscapes);
  }
  if (sink case final TerminalCapabilities capabilities) {
    return (capabilities.isTerminal, capabilities.supportsAnsiEscapes);
  }
  return (false, false);
}

/// Output-specific color policy. Explicit force overrides NO_COLOR and TTY
/// detection; environment force variables lose to NO_COLOR. Use [run] for
/// async-safe, nested overrides without global state.
final class ColorPolicy {
  const ColorPolicy({
    this.isTerminal = true,
    this.supportsAnsi = true,
    this.isMachineConsumer = false,
    this.noColor = false,
    this.forceColor,
    this.profile = ColorProfile.truecolor,
  });
  final bool isTerminal, supportsAnsi, isMachineConsumer, noColor;
  final bool? forceColor;
  final ColorProfile profile;
  bool get enabled =>
      forceColor ??
      (isTerminal && supportsAnsi && !isMachineConsumer && !noColor);

  /// High-confidence environment markers for machine consumers.
  static const defaultMachineConsumerEnvironmentKeys = <String>{
    'AI_AGENT',
    'AGENT',
    'CLAUDECODE',
    'CLAUDE_CODE',
    'CLAUDE_CODE_CHILD_SESSION',
    'CODEX_THREAD_ID',
    'CODEX_CI',
    'GEMINI_CLI',
    'CURSOR_AGENT',
    'OPENCODE',
    'GOOSE_TERMINAL',
    'COPILOT_CLI',
    'COPILOT_AGENT_SESSION_ID',
  };

  static bool _activeValue(String? value) {
    final normalized = value?.trim().toLowerCase();
    return normalized != null &&
        normalized.isNotEmpty &&
        normalized != '0' &&
        normalized != 'false' &&
        normalized != 'no' &&
        normalized != 'off';
  }

  static bool _markerActive(Map<String, String> env, String key) =>
      _activeValue(env[key]);

  factory ColorPolicy.detect({
    bool? isTerminal,
    bool? supportsAnsi,
    bool? isMachineConsumer,
    Map<String, String>? environment,
    bool? forceColor,
    ColorProfile? profile,
    Iterable<String> machineConsumerEnvironmentKeys = const [],
  }) {
    final env = environment ?? Platform.environment;
    final term = env['TERM'] ?? '';
    final colorTerm = env['COLORTERM'] ?? '';
    final terminal = isTerminal ?? stdout.hasTerminal;
    final machineConsumer =
        isMachineConsumer ??
        {
          ...defaultMachineConsumerEnvironmentKeys,
          ...machineConsumerEnvironmentKeys,
        }.any((key) => _markerActive(env, key));
    final noColor =
        (env['NO_COLOR']?.isNotEmpty ?? false) ||
        env['CLICOLOR']?.trim() == '0';
    final environmentForce =
        _activeValue(env['FORCE_COLOR']) || _activeValue(env['CLICOLOR_FORCE']);
    final ansi =
        (supportsAnsi ??
            (isTerminal == null ? stdout.supportsAnsiEscapes : true)) &&
        term.toLowerCase() != 'dumb';
    return ColorPolicy(
      isTerminal: terminal,
      supportsAnsi: ansi,
      isMachineConsumer: machineConsumer,
      noColor: noColor,
      forceColor: forceColor ?? (environmentForce && !noColor ? true : null),
      profile:
          profile ??
          (colorTerm == 'truecolor' || colorTerm == '24bit'
              ? ColorProfile.truecolor
              : term.contains('256color')
              ? ColorProfile.ansi256
              : ColorProfile.ansi16),
    );
  }

  /// Detects policy for a specific output sink. `stdout` and `stderr` use
  /// their own terminal state; sinks implementing [TerminalCapabilities]
  /// report their own; all other sinks default to non-terminal.
  factory ColorPolicy.detectForSink(
    StringSink sink, {
    Map<String, String>? environment,
    bool? forceColor,
    ColorProfile? profile,
    bool? isMachineConsumer,
    Iterable<String> machineConsumerEnvironmentKeys = const [],
  }) {
    final (terminal, ansi) = _capabilitiesForSink(sink);
    return ColorPolicy.detect(
      isTerminal: terminal,
      supportsAnsi: ansi,
      isMachineConsumer: isMachineConsumer,
      environment: environment,
      forceColor: forceColor,
      profile: profile,
      machineConsumerEnvironmentKeys: machineConsumerEnvironmentKeys,
    );
  }

  static final Object _zoneKey = Object();

  /// The policy explicitly installed in the current zone, if any.
  static ColorPolicy? get zoneOverride =>
      Zone.current[_zoneKey] as ColorPolicy?;

  static ColorPolicy get current => zoneOverride ?? ColorPolicy.detect();
  static T run<T>(ColorPolicy policy, T Function() body) =>
      runZoned(body, zoneValues: {_zoneKey: policy});
  String apply(String text) => enabled ? text : stripAnsiStyling(text);
}

final _ansiPattern = RegExp(
  r'\x1B\][^\x07\x1B]*(?:\x07|\x1B\\)|\x1B\[[0-?]*[ -/]*[@-~]|\x1B[@-_]',
);

final _sgrPattern = RegExp(r'\x1B\[[0-?]*[ -/]*m');

/// Removes CSI styling/control sequences and OSC sequences (including links).
String stripAnsi(String text) => text.replaceAll(_ansiPattern, '');

/// Removes only SGR styling sequences, preserving OSC hyperlinks and other
/// non-styling terminal sequences.
String stripAnsiStyling(String text) => text.replaceAll(_sgrPattern, '');

/// String sink wrapper for a target's policy. Write complete escape sequences
/// in each call (as Style.apply does); arbitrary chunked byte streams are not
/// parsed incrementally. The wrapped sink remains owned by its caller.
final class AnsiSink
    implements StringSink, TerminalCapabilities, RecordAwareSink {
  AnsiSink(this.sink, {ColorPolicy? policy})
    : policy = policy ?? ColorPolicy.current;
  final StringSink sink;
  final ColorPolicy policy;

  @override
  bool get isTerminal => _capabilitiesForSink(sink).$1;

  @override
  bool get supportsAnsiEscapes => _capabilitiesForSink(sink).$2;

  @override
  void write(Object? object) {
    final text = '$object';
    sink.write(policy.enabled ? text : stripAnsi(text));
  }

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

  @override
  void afterWrite(Record record) {
    if (sink case final RecordAwareSink aware) aware.afterWrite(record);
  }
}
