import 'dart:async';
import 'dart:io';

import '../border_theme.dart';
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

/// Runs [body] with terminal-logger output redirected to test sinks.
///
/// This is an internal test seam: TerminalLogger's public contract deliberately
/// does not expose sink assembly machinery.
R runWithTerminalLoggerSinks<R>({
  required StringSink stdoutSink,
  required StringSink stderrSink,
  required R Function() body,
}) => runZoned(
  body,
  zoneValues: {_stdoutSinkKey: stdoutSink, _stderrSinkKey: stderrSink},
);

/// A human-oriented terminal text logger.
final class TerminalLogger extends Logger {
  /// Creates a terminal logger whose records always occupy one physical line.
  factory TerminalLogger.singleLine({
    String? name,
    Theme? theme,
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
    stderrThreshold: stderrThreshold,
    maxMessageWidth: maxMessageWidth,
    maxValueWidth: maxValueWidth,
    borderTheme: null,
    stdoutSink: _zoneSink(_stdoutSinkKey) ?? stdout,
    stderrSink: _zoneSink(_stderrSinkKey) ?? stderr,
    name: name,
  );

  /// Creates a terminal logger that preserves newlines with continuations.
  factory TerminalLogger.multiline({
    String? name,
    Theme? theme,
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
    stderrThreshold: stderrThreshold,
    maxMessageWidth: maxMessageWidth,
    maxValueWidth: maxValueWidth,
    borderTheme: null,
    stdoutSink: _zoneSink(_stdoutSinkKey) ?? stdout,
    stderrSink: _zoneSink(_stderrSinkKey) ?? stderr,
    name: name,
  );

  /// Creates a terminal logger that renders records inside a border frame.
  factory TerminalLogger.boxed({
    String? name,
    Theme? theme,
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
    stderrThreshold: stderrThreshold,
    maxMessageWidth: maxMessageWidth,
    maxValueWidth: maxValueWidth,
    borderTheme: borderTheme,
    stdoutSink: _zoneSink(_stdoutSinkKey) ?? stdout,
    stderrSink: _zoneSink(_stderrSinkKey) ?? stderr,
    name: name,
  );

  TerminalLogger._({
    required LoggerCore loggerCore,
    required LoggerKind kind,
    required Theme theme,
    required Level? stderrThreshold,
    required int? maxMessageWidth,
    required int? maxValueWidth,
    required BorderTheme? borderTheme,
    required StringSink stdoutSink,
    required StringSink stderrSink,
    super.name,
  }) : _core = loggerCore,
       _kind = kind,
       _theme = theme,
       _stderrThreshold = stderrThreshold,
       _maxMessageWidth = maxMessageWidth,
       _maxValueWidth = maxValueWidth,
       _borderTheme = borderTheme,
       _stdout = stdoutSink,
       _stderr = stderrSink,
       _handler = _buildHandler(
         kind: kind,
         theme: theme,
         stderrThreshold: stderrThreshold,
         maxMessageWidth: maxMessageWidth,
         maxValueWidth: maxValueWidth,
         borderTheme: borderTheme,
         stdoutSink: stdoutSink,
         stderrSink: stderrSink,
       );

  final LoggerCore _core;
  final LoggerKind _kind;
  final Theme _theme;
  final Level? _stderrThreshold;
  final int? _maxMessageWidth;
  final int? _maxValueWidth;
  final BorderTheme? _borderTheme;
  final StringSink _stdout;
  final StringSink _stderr;
  final Handler _handler;

  static StringSink? _zoneSink(Object key) {
    final sink = Zone.current[key];
    return sink is StringSink ? sink : null;
  }

  static Handler _buildHandler({
    required LoggerKind kind,
    required Theme theme,
    required Level? stderrThreshold,
    required int? maxMessageWidth,
    required int? maxValueWidth,
    required BorderTheme? borderTheme,
    required StringSink stdoutSink,
    required StringSink stderrSink,
  }) {
    final encoder = TextRecordEncoder(
      theme: theme,
      maxValueLength: maxValueWidth,
      maxMessageLength: maxMessageWidth,
      borderTheme: borderTheme,
    );
    return Handler(
      format: encoder.encode,
      kinds: {kind},
      policy: stderrThreshold == null
          ? StreamPolicy.always(stdoutSink)
          : StreamPolicy.level(
              threshold: stderrThreshold,
              errorSink: stderrSink,
            ),
      sink: stdoutSink,
    );
  }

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
    _handler.handle(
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

  @override
  TerminalLogger withAttrs(Map<String, Object?> attrs) => TerminalLogger._(
    loggerCore: _core.derive(attrs),
    kind: _kind,
    theme: _theme,
    stderrThreshold: _stderrThreshold,
    maxMessageWidth: _maxMessageWidth,
    maxValueWidth: _maxValueWidth,
    borderTheme: _borderTheme,
    stdoutSink: _stdout,
    stderrSink: _stderr,
    name: name,
  );
}
