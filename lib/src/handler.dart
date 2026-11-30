import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'color.dart';
import 'emitter.dart';
import 'level.dart';
import 'logger_kind.dart';
import 'record.dart';
import 'record_aware_sink.dart';
import 'stream_policy.dart';
import 'theme.dart';
import 'themes.dart';

/// Called when a sink write fails.
///
/// The default writes a fallback line to stderr; sink errors never
/// throw into app code (spec §5 failure model).
typedef SinkErrorHandler = void Function(Object error, StackTrace stackTrace);

/// The single sink-error reporting path shared by [Handler] and the
/// sinks in `sinks.dart` (spec §5 failure model: sink errors never
/// throw into app code). Reports through [onSinkError] when given,
/// else writes a fallback line to stderr.
///
/// Internal to the package — not part of the stable API surface.
void reportSinkError(
  SinkErrorHandler? onSinkError,
  Object error,
  StackTrace stackTrace,
) {
  final hook = onSinkError;
  if (hook != null) {
    try {
      hook(error, stackTrace);
    } catch (hookError) {
      try {
        stderr.writeln(
          'logsmith: sink write failed: $error; '
          'onSinkError hook failed: $hookError',
        );
      } catch (_) {
        // Nothing left to do — sink errors never throw.
      }
    }
    return;
  }
  try {
    stderr.writeln('logsmith: sink write failed: $error');
  } catch (_) {
    // Nothing left to do — sink errors never throw.
  }
}

/// The pluggable pipeline stage: formats a [Record] and routes it to
/// exactly one sink (spec §3). Fan-out = multiple handlers.
final class Handler {
  /// Creates a handler.
  ///
  /// [format] is the formatter seam — anything with the shape
  /// `String Function(Record)` works (e.g. `emitter.json`). A tear-off
  /// erases the originating encoder's identity, so a handler cannot
  /// introspect which kinds the bound formatter supports — the
  /// authoritative kind/format check is therefore the `Logger`
  /// constructor's validation of [kinds] against the logger's kind
  /// (spec §3 "kind/format mismatch fails fast at wiring").
  ///
  /// [kinds] declares the logger kinds this handler supports; it must
  /// be non-empty (default: all [LoggerKind] values). A record whose
  /// [Record.kind] is not declared fails fast with an [ArgumentError].
  ///
  /// [zoneAttrs] maps attr names to zone keys (spec §2 opt-in zone
  /// reading): before formatting, [handle] reads each key from
  /// `record.zone` (the zone captured at record creation, following
  /// the `LogRecord.zone` precedent) and merges the resolved values
  /// into the record's attrs at the lowest precedence — record attrs
  /// win over zone-sourced attrs. Absent zone keys contribute nothing.
  /// This is the handler-side counterpart of `Logger.zoneAttrs`, which
  /// stamps zone attrs at record creation; both may be used together.
  ///
  /// [policy] resolves the stream per record (default:
  /// `const StreamPolicy.level()` — warning+ → stderr). [sink] is the
  /// primary stream, defaulting to [stdout]. [onSinkError] observes
  /// sink failures; the default writes a fallback line to stderr.
  Handler({
    required String Function(Record record) format,
    Set<LoggerKind> kinds = LoggerKinds.all,
    StreamPolicy policy = const StreamPolicy.level(),
    StringSink? sink,
    SinkErrorHandler? onSinkError,
    Map<String, Object?> zoneAttrs = const {},
    ColorPolicy? colorPolicy,
    Map<String, String>? colorEnvironment,
    Iterable<String> machineConsumerEnvironmentKeys = const [],
  }) : this._(
         format: format,
         kinds: kinds,
         policy: policy,
         sink: sink,
         onSinkError: onSinkError,
         zoneAttrs: zoneAttrs,
         colorPolicy: colorPolicy,
         colorEnvironment: colorEnvironment,
         machineConsumerEnvironmentKeys: machineConsumerEnvironmentKeys,
         adaptive: null,
       );

  Handler._({
    required this.format,
    required Set<LoggerKind> kinds,
    required this.policy,
    required StringSink? sink,
    required this.onSinkError,
    required Map<String, Object?> zoneAttrs,
    required this.colorPolicy,
    required Map<String, String>? colorEnvironment,
    required Iterable<String> machineConsumerEnvironmentKeys,
    required _AdaptiveTextController? adaptive,
  }) : _adaptive = adaptive,
       sink = sink ?? stdout,
       kinds = Set.unmodifiable(kinds),
       colorEnvironment = colorEnvironment == null
           ? null
           : Map.unmodifiable(colorEnvironment),
       machineConsumerEnvironmentKeys = List.unmodifiable(
         machineConsumerEnvironmentKeys,
       ),
       _zoneAttrs = Map.unmodifiable(zoneAttrs) {
    if (this.kinds.isEmpty) {
      throw ArgumentError.value(kinds, 'kinds', 'must not be empty');
    }
  }

  /// Creates a terminal-text handler that adapts its dark/light theme to
  /// the terminal background.
  ///
  /// The handler writes one OSC-11 background-color query and listens briefly
  /// for the terminal's response (default timeout: 50ms). Records produced
  /// while the query is unresolved are bounded-buffered and drained in order
  /// once the probe answers or times out. If the probe is unavailable or does
  /// not answer, `COLORFGBG` is used as an environment hint; failing that,
  /// [fallbackVariant] is used.
  ///
  /// This interaction necessarily reads stdin temporarily and may briefly
  /// disable terminal line/echo mode. Applications that own stdin should
  /// either construct the adaptive handler before starting
  /// their input loop or prefer explicit `ThemePair.forVariant` selection.
  /// Fatal records never wait for adaptation. If the probe is still
  /// unresolved, pending output is flushed immediately with the fallback
  /// variant before the fatal record is written.
  ///
  /// The probe is skipped for non-terminal or color-disabled targets,
  /// including detected machine consumers. [probeInput] is primarily an
  /// embedding/test seam; when omitted, stdin is used. [colorEnvironment] is
  /// also the source of the `COLORFGBG` fallback hint.
  factory Handler.adaptiveText({
    ThemePair? pair,
    ThemeVariant fallbackVariant = ThemeVariant.dark,
    Duration probeTimeout = const Duration(milliseconds: 50),
    int bufferCapacity = 256,
    bool probeTerminal = true,
    Stream<List<int>>? probeInput,
    int? maxValueLength,
    Set<LoggerKind> kinds = LoggerKinds.all,
    StreamPolicy policy = const StreamPolicy.level(),
    StringSink? sink,
    SinkErrorHandler? onSinkError,
    Map<String, Object?> zoneAttrs = const {},
    ColorPolicy? colorPolicy,
    Map<String, String>? colorEnvironment,
    Iterable<String> machineConsumerEnvironmentKeys = const [],
  }) {
    if (probeTimeout.isNegative) {
      throw ArgumentError.value(
        probeTimeout,
        'probeTimeout',
        'must not be negative',
      );
    }
    if (bufferCapacity < 1) {
      throw ArgumentError.value(
        bufferCapacity,
        'bufferCapacity',
        'must be positive',
      );
    }
    late _AdaptiveTextController controller;
    String format(Record record) => controller.format(record);
    controller = _AdaptiveTextController(
      pair: pair ?? Themes.defaultPair,
      fallbackVariant: fallbackVariant,
      probeTimeout: probeTimeout,
      bufferCapacity: bufferCapacity,
      probeTerminal: probeTerminal,
      probeInput: probeInput,
      maxValueLength: maxValueLength,
      sink: sink ?? stdout,
      policy: policy,
      onSinkError: onSinkError,
      colorPolicy: colorPolicy,
      colorEnvironment: colorEnvironment,
      machineConsumerEnvironmentKeys: machineConsumerEnvironmentKeys,
    );
    return Handler._(
      format: format,
      kinds: kinds,
      policy: policy,
      sink: sink,
      onSinkError: onSinkError,
      zoneAttrs: zoneAttrs,
      colorPolicy: colorPolicy,
      colorEnvironment: colorEnvironment,
      machineConsumerEnvironmentKeys: machineConsumerEnvironmentKeys,
      adaptive: controller,
    );
  }

  /// Serializes a record to a single output string.
  final String Function(Record record) format;

  /// The logger kinds this handler accepts (unmodifiable).
  final Set<LoggerKind> kinds;

  /// The routing rule deciding which stream each record takes.
  final StreamPolicy policy;

  /// The primary stream — stdout unless configured otherwise.
  final StringSink sink;

  /// Explicit color policy overriding target detection for every sink.
  final ColorPolicy? colorPolicy;

  /// Environment used when detecting [ColorPolicy] for a target.
  final Map<String, String>? colorEnvironment;

  /// Additional environment variables treated as machine-consumer markers.
  final List<String> machineConsumerEnvironmentKeys;

  /// Observes sink write failures; see [SinkErrorHandler].
  final SinkErrorHandler? onSinkError;

  /// Attr name → zone key, read from `record.zone` before formatting.
  final Map<String, Object?> _zoneAttrs;

  final _AdaptiveTextController? _adaptive;

  /// Whether [kind] is among the declared [kinds].
  bool supports(LoggerKind kind) => kinds.contains(kind);

  /// Every sink this handler may route to: the primary [sink] plus any
  /// sinks declared by [policy]. Used by `AsyncHandler.close` to flush
  /// and close inner sinks on shutdown (spec §5).
  Set<StringSink> get sinks => {sink, ...policy.declaredSinks};

  /// Formats [record] and writes it plus a newline to the resolved
  /// sink. Throws [ArgumentError] when [Record.kind] is not supported.
  /// Sink errors never propagate.
  void handle(Record record) {
    if (!kinds.contains(record.kind)) {
      throw ArgumentError.value(
        record.kind,
        'record.kind',
        'handler does not support this logger kind '
            '(declared: ${kinds.join(', ')})',
      );
    }
    final effective = _mergeZoneAttrs(record);
    final adaptive = _adaptive;
    if (adaptive != null) {
      adaptive.handle(this, effective);
      return;
    }
    _writeEffective(effective);
  }

  void _writeEffective(
    Record effective, [
    String Function(Record record)? formatter,
  ]) {
    final target = policy.resolve(effective, primary: sink);
    try {
      final sinkColorPolicy = target is AnsiSink ? target.policy : null;
      final effectiveColorPolicy =
          ColorPolicy.zoneOverride ??
          colorPolicy ??
          sinkColorPolicy ??
          ColorPolicy.detectForSink(
            target,
            environment: colorEnvironment,
            machineConsumerEnvironmentKeys: machineConsumerEnvironmentKeys,
          );
      final writeFormatter = formatter ?? format;
      final formatted = ColorPolicy.run(
        effectiveColorPolicy,
        () => writeFormatter(effective),
      );
      target
        ..write(
          effectiveColorPolicy.enabled
              ? formatted
              : stripAnsiStyling(formatted),
        )
        ..write('\n');
      if (target is RecordAwareSink) target.afterWrite(effective);
    } catch (e, st) {
      reportSinkError(onSinkError, e, st);
    }
  }

  /// Merges [zoneAttrs]-mapped values from `record.zone` into the
  /// record's attrs, at the lowest precedence (record attrs win).
  Record _mergeZoneAttrs(Record record) {
    if (_zoneAttrs.isEmpty) return record;
    final zone = record.zone;
    final merged = <String, Object?>{
      for (final MapEntry(:key, :value) in _zoneAttrs.entries)
        if (zone[value] != null) key: zone[value],
      ...record.attrs,
    };
    return merged.length == record.attrs.length
        ? record
        : record.copyWith(attrs: merged);
  }
}

class _AdaptiveTextController {
  _AdaptiveTextController({
    required this.pair,
    required this.fallbackVariant,
    required this.probeTimeout,
    required this.bufferCapacity,
    required this.probeTerminal,
    required this.probeInput,
    required this.maxValueLength,
    required this.sink,
    required this.policy,
    required this.onSinkError,
    required this.colorPolicy,
    required this.colorEnvironment,
    required this.machineConsumerEnvironmentKeys,
  }) {
    _startProbe();
  }

  static bool _probeActive = false;

  final ThemePair pair;
  final ThemeVariant fallbackVariant;
  final Duration probeTimeout;
  final int bufferCapacity;
  final bool probeTerminal;
  final Stream<List<int>>? probeInput;
  final int? maxValueLength;
  final StringSink sink;
  final StreamPolicy policy;
  final SinkErrorHandler? onSinkError;
  final ColorPolicy? colorPolicy;
  final Map<String, String>? colorEnvironment;
  final Iterable<String> machineConsumerEnvironmentKeys;

  final Queue<Record> _pending = Queue();
  final _emitter = const Emitter();
  ThemeVariant? _variant;
  Handler? _handler;
  Timer? _timer;
  StreamSubscription<List<int>>? _subscription;
  bool? _restoreLineMode;
  bool? _restoreEchoMode;

  Theme get _theme => pair.forVariant(_variant ?? fallbackVariant);

  String format(Record record) => _formatWithTheme(record, _theme);

  String _formatWithTheme(Record record, Theme theme) =>
      _emitter.text(record, theme: theme, maxValueLength: maxValueLength);

  void handle(Handler handler, Record record) {
    _handler ??= handler;
    if (record.level >= Level.fatal) {
      // Crash output must never wait for terminal input. Resolving first
      // also drains lower-severity records ahead of the fatal record.
      _resolve(null);
      handler._writeEffective(record, (r) => _formatWithTheme(r, _theme));
      return;
    }
    if (_variant != null) {
      handler._writeEffective(record, (r) => _formatWithTheme(r, _theme));
      return;
    }
    if (_pending.length >= bufferCapacity) {
      _pending.removeFirst();
      reportSinkError(
        onSinkError,
        StateError('adaptive text probe buffer full; dropped oldest record'),
        StackTrace.current,
      );
    }
    _pending.add(record);
  }

  void _startProbe() {
    if (!probeTerminal || _probeActive) {
      _resolve(null);
      return;
    }
    final querySink = _selectQuerySink();
    if (querySink == null) {
      _resolve(null);
      return;
    }
    final sinkColorPolicy = querySink is AnsiSink ? querySink.policy : null;
    final effectiveColorPolicy =
        ColorPolicy.zoneOverride ??
        colorPolicy ??
        sinkColorPolicy ??
        ColorPolicy.detectForSink(
          querySink,
          environment: colorEnvironment,
          machineConsumerEnvironmentKeys: machineConsumerEnvironmentKeys,
        );
    if (!effectiveColorPolicy.enabled) {
      // Variant selection is irrelevant when output styling is disabled;
      // do not write terminal queries into machine-consumer or NO_COLOR output.
      _resolve(null);
      return;
    }
    final input = probeInput ?? stdin;
    _probeActive = true;
    try {
      final escape = String.fromCharCode(27);
      final backslash = String.fromCharCode(92);
      querySink.write('$escape]11;?$escape$backslash');
    } catch (e, st) {
      reportSinkError(onSinkError, e, st);
      _resolve(null);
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
            _resolve(null);
            return;
          }
          final variant = _variantFromOsc11(response.toString());
          if (variant != null) _resolve(variant);
        },
        onError: (Object error, StackTrace stackTrace) {
          reportSinkError(onSinkError, error, stackTrace);
          _resolve(null);
        },
        onDone: () => _resolve(null),
        cancelOnError: true,
      );
    } catch (_) {
      _resolve(null);
      return;
    }
    _timer = Timer(probeTimeout, () => _resolve(null));
  }

  StringSink? _selectQuerySink() {
    // Only output targets declared by this handler are considered. In
    // particular, a file-only adaptive handler must not write an OSC query
    // to an unrelated terminal stream merely because the process has one.
    final candidates = <StringSink>[sink, ...policy.declaredSinks];
    for (final candidate in candidates) {
      if (_isTerminalSink(candidate)) return candidate;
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

  void _resolve(ThemeVariant? probed) {
    if (_variant != null) return;
    _variant =
        probed ??
        _variantFromEnvironment(
          (colorEnvironment ?? Platform.environment)['COLORFGBG'],
        ) ??
        fallbackVariant;
    _probeActive = false;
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

    final handler = _handler;
    if (handler == null) return;
    final theme = _theme;
    while (_pending.isNotEmpty) {
      final record = _pending.removeFirst();
      handler._writeEffective(record, (r) => _formatWithTheme(r, theme));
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
