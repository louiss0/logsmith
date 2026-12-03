import 'dart:async';
import 'dart:io';

import '../level.dart';
import 'logger.dart';
import 'logger_core.dart';
import 'record.dart';
import 'serialization.dart';

export 'machine_schema.dart' show machineRecordToValueTree;

final _stdoutSinkKey = Object();
final _stderrSinkKey = Object();

/// Runs [body] with machine-logger output redirected to test sinks.
///
/// This is an internal test seam: MachineLogger's public contract deliberately
/// does not expose sink assembly machinery.
R runWithMachineLoggerSinks<R>({
  required StringSink stdoutSink,
  required StringSink stderrSink,
  required R Function() body,
}) => runZoned(
  body,
  zoneValues: {_stdoutSinkKey: stdoutSink, _stderrSinkKey: stderrSink},
);

/// A machine-oriented stdout/stderr logger that emits structured output.
///
/// The selected format is explicit and terminal detection never changes it.
/// The default constructor writes JSON; [MachineLogger.logfmt] writes
/// dot-flattened logfmt. By default, warnings and more severe events go to
/// stderr while lower severities go to stdout. Each event is emitted as one
/// complete frame in a single write.
///
/// ```dart
/// import 'package:logsmith/logsmith.dart';
///
/// void main() {
///   final json = MachineLogger(name: 'audit');
///   json.info('user signed in', attrs: {'user_id': 42});
///
///   final logfmt = MachineLogger.logfmt(name: 'audit');
///   logfmt.warning('login requires review', attrs: {'reason': 'new device'});
/// }
/// ```
final class MachineLogger extends Logger {
  /// Creates a JSON machine logger.
  ///
  /// Null [jsonIndent] emits compact JSON Lines; a non-null indent emits
  /// multiline pretty JSON with that many spaces per indentation level.
  /// [stderrThreshold] compares levels numerically; pass null to keep every
  /// event on stdout. [captureCaller] and [captureIsolate] opt into diagnostic
  /// metadata, while [zoneAttrs] copies selected zone values into each record
  /// (map keys are attr names and map values are zone keys).
  factory MachineLogger({
    String? name,
    int? jsonIndent,
    Level? stderrThreshold = Level.warning,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  }) {
    if (jsonIndent != null && jsonIndent < 0) {
      throw ArgumentError.value(
        jsonIndent,
        'jsonIndent',
        'must be nonnegative',
      );
    }
    return MachineLogger._(
      LoggerCore(
        captureCaller: captureCaller,
        captureIsolate: captureIsolate,
        zoneAttrs: zoneAttrs,
      ),
      encodeRecord: JsonRecordSerializer(indent: jsonIndent).encode,
      stderrThreshold: stderrThreshold,
      stdout: _zoneSink(_stdoutSinkKey) ?? stdout,
      stderr: _zoneSink(_stderrSinkKey) ?? stderr,
      name: name,
    );
  }

  /// Creates a machine logger that emits dot-flattened logfmt records.
  ///
  /// Newline-containing strings use visual continuations; the transformation
  /// is presentational and does not preserve machine-parseable newline data.
  /// Routing and metadata options have the same meaning as in the JSON
  /// constructor.
  factory MachineLogger.logfmt({
    String? name,
    Level? stderrThreshold = Level.warning,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  }) => MachineLogger._(
    LoggerCore(
      captureCaller: captureCaller,
      captureIsolate: captureIsolate,
      zoneAttrs: zoneAttrs,
    ),
    encodeRecord: const LogfmtRecordSerializer().encode,
    stderrThreshold: stderrThreshold,
    stdout: _zoneSink(_stdoutSinkKey) ?? stdout,
    stderr: _zoneSink(_stderrSinkKey) ?? stderr,
    name: name,
  );

  MachineLogger._(
    this._core, {
    required this._encodeRecord,
    required this._stderrThreshold,
    required this._stdout,
    required this._stderr,
    super.name,
  });

  final LoggerCore _core;
  final String Function(Record record) _encodeRecord;
  final Level? _stderrThreshold;
  final StringSink _stdout;
  final StringSink _stderr;

  static StringSink? _zoneSink(Object key) {
    final sink = Zone.current[key];
    return sink is StringSink ? sink : null;
  }

  /// Serializes and writes one complete machine-readable event frame.
  ///
  /// The frame is routed according to the configured stderr threshold. Output
  /// failures are contained and reported through the fallback diagnostic path.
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
    try {
      final target = _targetFor(record);
      target.write(_encodeRecord(record));
    } catch (error) {
      _reportOutputFailure(error, _stderr);
    }
  }

  StringSink _targetFor(Record record) {
    final threshold = _stderrThreshold;
    if (threshold == null) return _stdout;
    return record.level >= threshold ? _stderr : _stdout;
  }

  /// Returns a machine logger with additional persistent attrs.
  ///
  /// Format, stream routing, metadata capture, and logger name are preserved.
  @override
  MachineLogger withAttrs(Map<String, Object?> attrs) => MachineLogger._(
    _core.derive(attrs),
    encodeRecord: _encodeRecord,
    stderrThreshold: _stderrThreshold,
    stdout: _stdout,
    stderr: _stderr,
    name: name,
  );
}

void _reportOutputFailure(Object error, StringSink stderrSink) {
  try {
    stderrSink.writeln('logsmith: machine output failed: $error');
  } catch (_) {
    // Output failures never escape the logging call.
  }
}
