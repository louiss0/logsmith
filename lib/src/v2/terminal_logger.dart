import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import '../border_theme.dart';
import '../color.dart';
import '../handler.dart';
import '../level.dart';
import '../logger_kind.dart';
import '../record.dart' as v1;
import '../stream_policy.dart';
import '../text_encoder.dart';
import '../theme.dart';
import '../themes.dart';
import 'logger.dart';
import 'logger_core.dart';

final _stdoutSinkKey = Object();
final _stderrSinkKey = Object();
final _probeInputKey = Object();
final _colorEnvironmentKey = Object();
final _sinkErrorHandlerKey = Object();

/// How a terminal logger selects its dark or light theme.
enum TerminalThemeMode {
  /// Probe the terminal background once, then reuse that process result.
  adaptive,

  /// Use COLORFGBG or the dark fallback without actively probing.
  ///
  /// This is the default theme mode.
  passive,

  /// Use the exact theme supplied to the logger.
  static,
}

/// How a terminal logger controls ANSI styling.
enum TerminalColorMode {
  /// Detect styling support independently for each output target.
  auto,

  /// Force SGR styling while still suppressing probes for machine consumers.
  always,

  /// Strip SGR styling while preserving non-color terminal sequences.
  never,
}

/// Runs [body] with terminal-logger output redirected to test sinks.
///
/// This is an internal test seam: TerminalLogger's public contract deliberately
/// does not expose sink assembly or probe machinery.
R runWithTerminalLoggerSinks<R>({
  required StringSink stdoutSink,
  required StringSink stderrSink,
  Stream<List<int>>? probeInput,
  Map<String, String>? colorEnvironment,
  SinkErrorHandler? onSinkError,
  required R Function() body,
}) => runZoned(
  body,
  zoneValues: {
    _stdoutSinkKey: stdoutSink,
    _stderrSinkKey: stderrSink,
    _probeInputKey: ?probeInput,
    _colorEnvironmentKey: ?colorEnvironment,
    _sinkErrorHandlerKey: ?onSinkError,
  },
);

final class _TerminalProbeCache {
  ThemeVariant? variant;
  bool inProgress = false;
  final listeners = <void Function(ThemeVariant)>[];

  void complete(ThemeVariant result) {
    variant = result;
    inProgress = false;
    final waiting = List<void Function(ThemeVariant)>.of(listeners);
    listeners.clear();
    for (final listener in waiting) {
      listener(result);
    }
  }
}

_TerminalProbeCache _processProbeCache = _TerminalProbeCache();

/// Resets the process probe cache between tests.
///
/// This is intentionally available only through the internal source import.
void resetTerminalLoggerProbeCacheForTesting() {
  _processProbeCache = _TerminalProbeCache();
}

/// A human-oriented terminal text logger.
///
/// Terminal capability affects styling and presentation only; it never changes
/// records into JSON, logfmt, or another machine format. Choose the physical
/// rendering shape with [TerminalLogger.singleLine],
/// [TerminalLogger.multiline], or [TerminalLogger.boxed]. By default, warnings
/// and more severe events go to stderr while lower severities go to stdout.
///
/// ```dart
/// import 'package:logsmith/logsmith.dart';
///
/// void main() {
///   final compact = TerminalLogger.singleLine(name: 'api');
///   compact.info('request started', attrs: {'route': '/orders'});
///
///   final expanded = TerminalLogger.multiline(name: 'worker');
///   expanded.warning('upstream timed out\nretrying with a backoff');
///
///   final framed = TerminalLogger.boxed(
///     name: 'release',
///     borderTheme: BorderTheme.rounded,
///   );
///   framed.success('deployment complete');
/// }
/// ```
final class TerminalLogger extends Logger {
  /// Creates a terminal logger whose records always occupy one physical line.
  ///
  /// Embedded newlines are escaped. Message and scalar-value widths default to
  /// 120 terminal cells; pass null to either width parameter for unlimited
  /// width. [theme], [themeMode], and [colorMode] control presentation,
  /// [stderrThreshold] controls stream routing (pass null to keep every event
  /// on stdout), `captureCaller` / `captureIsolate` opt into diagnostic
  /// metadata, and [zoneAttrs] copies selected zone values into each record
  /// (map keys are attr names and map values are zone keys).
  factory TerminalLogger.singleLine({
    String? name,
    Theme? theme,
    TerminalThemeMode themeMode = TerminalThemeMode.passive,
    TerminalColorMode colorMode = TerminalColorMode.auto,
    Level? stderrThreshold = Level.warning,
    int? maxMessageWidth = 120,
    int? maxValueWidth = 120,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  }) => TerminalLogger._(
    kind: LoggerKind.singleLine,
    loggerCore: LoggerCore(
      captureCaller: captureCaller,
      captureIsolate: captureIsolate,
      zoneAttrs: zoneAttrs,
    ),
    theme: theme ?? Themes.catppuccinMocha,
    themeMode: themeMode,
    colorMode: colorMode,
    stderrThreshold: stderrThreshold,
    maxMessageWidth: maxMessageWidth,
    maxValueWidth: maxValueWidth,
    borderTheme: null,
    stdoutSink: _zoneSink(_stdoutSinkKey) ?? stdout,
    stderrSink: _zoneSink(_stderrSinkKey) ?? stderr,
    probeInput: _zoneProbeInput(),
    colorEnvironment: _zoneColorEnvironment(),
    onSinkError: _zoneSinkErrorHandler(),
    name: name,
  );

  /// Creates a terminal logger that preserves newlines with continuations.
  ///
  /// Multiline messages and values are rendered as expanded blocks using
  /// visual continuation indentation. Widths default to unlimited; pass a
  /// positive integer to either width parameter to truncate presentation.
  /// Presentation, routing, and metadata options have the same meaning as in
  /// [TerminalLogger.singleLine].
  factory TerminalLogger.multiline({
    String? name,
    Theme? theme,
    TerminalThemeMode themeMode = TerminalThemeMode.passive,
    TerminalColorMode colorMode = TerminalColorMode.auto,
    Level? stderrThreshold = Level.warning,
    int? maxMessageWidth,
    int? maxValueWidth,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  }) => TerminalLogger._(
    kind: LoggerKind.multiline,
    loggerCore: LoggerCore(
      captureCaller: captureCaller,
      captureIsolate: captureIsolate,
      zoneAttrs: zoneAttrs,
    ),
    theme: theme ?? Themes.catppuccinMocha,
    themeMode: themeMode,
    colorMode: colorMode,
    stderrThreshold: stderrThreshold,
    maxMessageWidth: maxMessageWidth,
    maxValueWidth: maxValueWidth,
    borderTheme: null,
    stdoutSink: _zoneSink(_stdoutSinkKey) ?? stdout,
    stderrSink: _zoneSink(_stderrSinkKey) ?? stderr,
    probeInput: _zoneProbeInput(),
    colorEnvironment: _zoneColorEnvironment(),
    onSinkError: _zoneSinkErrorHandler(),
    name: name,
  );

  /// Creates a terminal logger that renders records inside a border frame.
  ///
  /// The top rule carries the level badge, logger name, and timestamp.
  /// [borderTheme] overrides the theme's frame glyphs, except that `TERM=dumb`
  /// forces the ASCII fallback. Other options have the same meaning as in
  /// [TerminalLogger.singleLine].
  factory TerminalLogger.boxed({
    String? name,
    Theme? theme,
    TerminalThemeMode themeMode = TerminalThemeMode.passive,
    TerminalColorMode colorMode = TerminalColorMode.auto,
    Level? stderrThreshold = Level.warning,
    int? maxMessageWidth,
    int? maxValueWidth,
    BorderTheme? borderTheme,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  }) => TerminalLogger._(
    kind: LoggerKind.boxed,
    loggerCore: LoggerCore(
      captureCaller: captureCaller,
      captureIsolate: captureIsolate,
      zoneAttrs: zoneAttrs,
    ),
    theme: theme ?? Themes.catppuccinMocha,
    themeMode: themeMode,
    colorMode: colorMode,
    stderrThreshold: stderrThreshold,
    maxMessageWidth: maxMessageWidth,
    maxValueWidth: maxValueWidth,
    borderTheme: borderTheme,
    stdoutSink: _zoneSink(_stdoutSinkKey) ?? stdout,
    stderrSink: _zoneSink(_stderrSinkKey) ?? stderr,
    probeInput: _zoneProbeInput(),
    colorEnvironment: _zoneColorEnvironment(),
    onSinkError: _zoneSinkErrorHandler(),
    name: name,
  );

  TerminalLogger._({
    required LoggerCore loggerCore,
    required LoggerKind kind,
    required Theme theme,
    required TerminalThemeMode themeMode,
    required TerminalColorMode colorMode,
    required Level? stderrThreshold,
    required int? maxMessageWidth,
    required int? maxValueWidth,
    required BorderTheme? borderTheme,
    required StringSink stdoutSink,
    required StringSink stderrSink,
    required Stream<List<int>>? probeInput,
    required Map<String, String>? colorEnvironment,
    required SinkErrorHandler? onSinkError,
    super.name,
  }) : _core = loggerCore,
       _kind = kind,
       _theme = theme,
       _themeMode = themeMode,
       _colorMode = colorMode,
       _stderrThreshold = stderrThreshold,
       _maxMessageWidth = maxMessageWidth,
       _maxValueWidth = maxValueWidth,
       _borderTheme = borderTheme,
       _stdout = stdoutSink,
       _stderr = stderrSink,
       _probeInput = probeInput,
       _colorEnvironment = colorEnvironment == null
           ? null
           : Map.unmodifiable(colorEnvironment),
       _onSinkError = onSinkError,
       _output = _TerminalOutputController(
         kind: kind,
         seedTheme: theme,
         themeMode: themeMode,
         colorMode: colorMode,
         stderrThreshold: stderrThreshold,
         maxMessageWidth: maxMessageWidth,
         maxValueWidth: maxValueWidth,
         borderTheme: borderTheme,
         stdoutSink: stdoutSink,
         stderrSink: stderrSink,
         probeInput: probeInput,
         colorEnvironment: colorEnvironment,
         onSinkError: onSinkError,
       );

  final LoggerCore _core;
  final LoggerKind _kind;
  final Theme _theme;
  final TerminalThemeMode _themeMode;
  final TerminalColorMode _colorMode;
  final Level? _stderrThreshold;
  final int? _maxMessageWidth;
  final int? _maxValueWidth;
  final BorderTheme? _borderTheme;
  final StringSink _stdout;
  final StringSink _stderr;
  final Stream<List<int>>? _probeInput;
  final Map<String, String>? _colorEnvironment;
  final SinkErrorHandler? _onSinkError;
  final _TerminalOutputController _output;

  static StringSink? _zoneSink(Object key) {
    final sink = Zone.current[key];
    return sink is StringSink ? sink : null;
  }

  static Stream<List<int>>? _zoneProbeInput() {
    final input = Zone.current[_probeInputKey];
    return input is Stream<List<int>> ? input : null;
  }

  static Map<String, String>? _zoneColorEnvironment() {
    final environment = Zone.current[_colorEnvironmentKey];
    return environment is Map<String, String> ? environment : null;
  }

  static SinkErrorHandler? _zoneSinkErrorHandler() {
    final handler = Zone.current[_sinkErrorHandlerKey];
    return handler is SinkErrorHandler ? handler : null;
  }

  /// Renders one terminal-text event and routes it to stdout or stderr.
  ///
  /// While adaptive theme detection is unresolved, non-fatal output may be
  /// briefly bounded-buffered. Fatal output does not wait for terminal probing.
  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    final record = _core.buildRecord(
      name: name,
      level: level,
      message: message,
      attrs: attrs,
      error: error,
      stackTrace: stackTrace,
    );
    _output.handle(
      v1.Record(
        time: record.time,
        level: record.level,
        message: record.message,
        attrs: record.attrs,
        name: record.name,
        error: record.error,
        stackTrace: record.stackTrace,
        kind: _kind,
        caller: record.caller,
        isolate: record.isolate,
      ),
    );
  }

  /// Returns a terminal logger with additional persistent attrs.
  ///
  /// Rendering shape, theme behavior, color behavior, stream routing, width
  /// limits, metadata capture, and logger name are preserved.
  @override
  TerminalLogger withAttrs(Map<String, Object?> attrs) => TerminalLogger._(
    loggerCore: _core.derive(attrs),
    kind: _kind,
    theme: _theme,
    themeMode: _themeMode,
    colorMode: _colorMode,
    stderrThreshold: _stderrThreshold,
    maxMessageWidth: _maxMessageWidth,
    maxValueWidth: _maxValueWidth,
    borderTheme: _borderTheme,
    stdoutSink: _stdout,
    stderrSink: _stderr,
    probeInput: _probeInput,
    colorEnvironment: _colorEnvironment,
    onSinkError: _onSinkError,
    name: name,
  );
}

final class _TerminalOutputController {
  _TerminalOutputController({
    required this.kind,
    required this.seedTheme,
    required this.themeMode,
    required this.colorMode,
    required this.stderrThreshold,
    required this.maxMessageWidth,
    required this.maxValueWidth,
    required this.borderTheme,
    required this.stdoutSink,
    required this.stderrSink,
    required this.probeInput,
    required Map<String, String>? colorEnvironment,
    required this.onSinkError,
  }) : colorEnvironment = colorEnvironment == null
           ? null
           : Map.unmodifiable(colorEnvironment),
       pair = Themes.pairFor(seedTheme) {
    if (maxMessageWidth != null && maxMessageWidth! < 1) {
      throw ArgumentError.value(
        maxMessageWidth,
        'maxMessageWidth',
        'must be positive',
      );
    }
    if (maxValueWidth != null && maxValueWidth! < 1) {
      throw ArgumentError.value(
        maxValueWidth,
        'maxValueWidth',
        'must be positive',
      );
    }
    final threshold = stderrThreshold;
    _handler = Handler(
      format: _format,
      kinds: {kind},
      policy: threshold == null
          ? StreamPolicy.always(stdoutSink)
          : StreamPolicy.level(threshold: threshold, errorSink: stderrSink),
      sink: stdoutSink,
      colorPolicy: _colorPolicyFor(colorMode),
      colorEnvironment: this.colorEnvironment,
      onSinkError: onSinkError,
    );
    switch (themeMode) {
      case TerminalThemeMode.static:
        _variant = seedTheme.variant;
        break;
      case TerminalThemeMode.passive:
        _variant =
            _variantFromEnvironment(_environmentValue('COLORFGBG')) ??
            ThemeVariant.dark;
        break;
      case TerminalThemeMode.adaptive:
        _startAdaptive();
        break;
    }
  }

  static const _probeTimeout = Duration(milliseconds: 50);
  static const _bufferCapacity = 256;

  final LoggerKind kind;
  final Theme seedTheme;
  final TerminalThemeMode themeMode;
  final TerminalColorMode colorMode;
  final Level? stderrThreshold;
  final int? maxMessageWidth;
  final int? maxValueWidth;
  final BorderTheme? borderTheme;
  final StringSink stdoutSink;
  final StringSink stderrSink;
  final Stream<List<int>>? probeInput;
  final Map<String, String>? colorEnvironment;
  final SinkErrorHandler? onSinkError;
  final ThemePair pair;
  late final Handler _handler;

  final Queue<v1.Record> _pending = Queue();
  ThemeVariant? _variant;
  Timer? _timer;
  StreamSubscription<List<int>>? _subscription;
  bool? _restoreLineMode;
  bool? _restoreEchoMode;
  _TerminalProbeCache? _probeCache;
  void Function(ThemeVariant)? _cacheListener;
  bool _ownsProbe = false;

  String _format(v1.Record record) {
    final theme = themeMode == TerminalThemeMode.static
        ? seedTheme
        : pair.forVariant(_variant ?? ThemeVariant.dark);
    return TextRecordEncoder(
      theme: theme,
      maxValueLength: maxValueWidth,
      maxMessageLength: maxMessageWidth,
      borderTheme: _effectiveBorderTheme(),
    ).encode(record);
  }

  BorderTheme? _effectiveBorderTheme() {
    final term = _environmentValue('TERM');
    if (term != null && term.toLowerCase() == 'dumb') {
      return BorderTheme.ascii;
    }
    return borderTheme;
  }

  String? _environmentValue(String key) =>
      (colorEnvironment ?? Platform.environment)[key];

  static ColorPolicy? _colorPolicyFor(TerminalColorMode mode) => switch (mode) {
    TerminalColorMode.auto => null,
    TerminalColorMode.always => const ColorPolicy(forceColor: true),
    TerminalColorMode.never => const ColorPolicy(forceColor: false),
  };

  bool? get _forceColor => switch (colorMode) {
    TerminalColorMode.auto => null,
    TerminalColorMode.always => true,
    TerminalColorMode.never => false,
  };

  void handle(v1.Record record) {
    if (record.level >= Level.fatal) {
      if (_variant == null) {
        _resolveProbe(null, publishCache: _ownsProbe);
      }
      _handler.handle(record);
      return;
    }
    if (_variant != null) {
      _handler.handle(record);
      return;
    }
    if (_pending.length >= _bufferCapacity) {
      _pending.removeFirst();
      reportSinkError(
        onSinkError,
        StateError('adaptive text probe buffer full; dropped oldest record'),
        StackTrace.current,
      );
    }
    _pending.add(record);
  }

  void _startAdaptive() {
    final cache = _processProbeCache;
    _probeCache = cache;
    final cached = cache.variant;
    if (cached != null) {
      _variant = cached;
      return;
    }
    if (cache.inProgress) {
      void listener(ThemeVariant result) {
        _finishResolution(result, publishCache: false);
      }

      _cacheListener = listener;
      cache.listeners.add(listener);
      return;
    }
    cache.inProgress = true;
    _ownsProbe = true;
    _startProbe();
  }

  void _startProbe() {
    final querySink = _selectQuerySink();
    if (querySink == null) {
      _resolveProbe(null, publishCache: true);
      return;
    }
    final input = probeInput ?? stdin;
    try {
      final escape = String.fromCharCode(27);
      final backslash = String.fromCharCode(92);
      querySink.write('$escape]11;?$escape$backslash');
    } catch (e, st) {
      reportSinkError(onSinkError, e, st);
      _resolveProbe(null, publishCache: true);
      return;
    }

    if (identical(input, stdin) && stdin.hasTerminal) {
      try {
        _restoreLineMode = stdin.lineMode;
      } catch (_) {
        _restoreLineMode = null;
      }
      try {
        _restoreEchoMode = stdin.echoMode;
      } catch (_) {
        _restoreEchoMode = null;
      }
      try {
        stdin.lineMode = false;
      } catch (_) {
        // Best-effort; probing still works on terminals that deliver bytes.
      }
      try {
        stdin.echoMode = false;
      } catch (_) {
        // Best-effort; probing still works on terminals that deliver bytes.
      }
    }

    final response = StringBuffer();
    try {
      _subscription = input.listen(
        (bytes) {
          response.write(ascii.decode(bytes, allowInvalid: true));
          if (response.length > 4096) {
            _resolveProbe(null, publishCache: true);
            return;
          }
          final variant = _variantFromOsc11(response.toString());
          if (variant != null) _resolveProbe(variant, publishCache: true);
        },
        onError: (Object error, StackTrace stackTrace) {
          reportSinkError(onSinkError, error, stackTrace);
          _resolveProbe(null, publishCache: true);
        },
        onDone: () => _resolveProbe(null, publishCache: true),
        cancelOnError: true,
      );
    } catch (_) {
      _resolveProbe(null, publishCache: true);
      return;
    }
    _timer = Timer(
      _probeTimeout,
      () => _resolveProbe(null, publishCache: true),
    );
  }

  StringSink? _selectQuerySink() {
    final candidates = <StringSink>[
      stdoutSink,
      if (!identical(stdoutSink, stderrSink)) stderrSink,
    ];
    for (final candidate in candidates) {
      if (!_isTerminalSink(candidate)) continue;
      final policy = ColorPolicy.detectForSink(
        candidate,
        environment: colorEnvironment,
        forceColor: _forceColor,
      );
      if (policy.enabled && !policy.isMachineConsumer) return candidate;
    }
    return null;
  }

  static bool _isTerminalSink(StringSink sink) {
    if (identical(sink, stdout)) return stdout.hasTerminal;
    if (identical(sink, stderr)) return stderr.hasTerminal;
    if (sink case final TerminalCapabilities capabilities) {
      return capabilities.isTerminal && capabilities.supportsAnsiEscapes;
    }
    return false;
  }

  void _resolveProbe(ThemeVariant? probed, {required bool publishCache}) {
    final resolved =
        probed ??
        _variantFromEnvironment(_environmentValue('COLORFGBG')) ??
        ThemeVariant.dark;
    _finishResolution(resolved, publishCache: publishCache);
  }

  void _finishResolution(ThemeVariant resolved, {required bool publishCache}) {
    if (_variant != null) return;
    _variant = resolved;
    _timer?.cancel();
    _timer = null;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    if (identical(probeInput ?? stdin, stdin)) {
      final lineMode = _restoreLineMode;
      if (lineMode != null) {
        try {
          stdin.lineMode = lineMode;
        } catch (_) {
          // Terminal mode restoration is best-effort; logging must not throw.
        }
      }
      final echoMode = _restoreEchoMode;
      if (echoMode != null) {
        try {
          stdin.echoMode = echoMode;
        } catch (_) {
          // Terminal mode restoration is best-effort; logging must not throw.
        }
      }
    }

    final listener = _cacheListener;
    if (listener != null) {
      _probeCache?.listeners.remove(listener);
      _cacheListener = null;
    }
    while (_pending.isNotEmpty) {
      _handler.handle(_pending.removeFirst());
    }
    if (publishCache && _ownsProbe) {
      _ownsProbe = false;
      _probeCache?.complete(resolved);
    }
  }

  static ThemeVariant? _variantFromEnvironment(String? colorFgBg) {
    if (colorFgBg == null) return null;
    final parts = colorFgBg
        .split(';')
        .map(int.tryParse)
        .whereType<int>()
        .toList();
    if (parts.isEmpty) return null;
    final background = parts.last;
    if (background == 7 || background == 15) return ThemeVariant.light;
    if (background >= 0 && background < 16) return ThemeVariant.dark;
    return null;
  }

  static ThemeVariant? _variantFromOsc11(String response) {
    final match = RegExp(
      'rgb:([0-9a-fA-F]{1,4})/([0-9a-fA-F]{1,4})/([0-9a-fA-F]{1,4})',
    ).firstMatch(response);
    if (match == null) return null;
    double channel(String hex) {
      final value = int.parse(hex, radix: 16);
      final maximum = (1 << (hex.length * 4)) - 1;
      return value * 255 / maximum;
    }

    final red = channel(match[1]!);
    final green = channel(match[2]!);
    final blue = channel(match[3]!);
    final luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue;
    return luminance >= 128 ? ThemeVariant.light : ThemeVariant.dark;
  }
}
