import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../level.dart';
import 'logger.dart';
import 'logger_core.dart';
import 'logfmt_encoder.dart';
import 'machine_schema.dart';
import 'record.dart';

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
final class MachineLogger extends Logger {
  /// Creates a JSON machine logger.
  ///
  /// Null [jsonIndent] emits compact JSON Lines; a non-null indent emits
  /// multiline pretty JSON with that many spaces per indentation level.
  factory MachineLogger({
    String? name,
    int? jsonIndent,
    Level? stderrThreshold = Level.warning,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  }) {
    final jsonEncoder = _jsonEncoderFor(jsonIndent);
    return MachineLogger._(
      LoggerCore(
        captureCaller: captureCaller,
        captureIsolate: captureIsolate,
        zoneAttrs: zoneAttrs,
      ),
      encodeRecord: (record) =>
          jsonEncoder.convert(machineRecordToValueTree(record)),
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
    encodeRecord: encodeLogfmtRecord,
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

  static JsonEncoder _jsonEncoderFor(int? indent) {
    if (indent != null && indent < 0) {
      throw ArgumentError.value(indent, 'jsonIndent', 'must be nonnegative');
    }
    return JsonEncoder.withIndent(indent == null ? null : ' ' * indent);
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
    try {
      final target = _targetFor(record);
      target.write('${_encodeRecord(record)}\n');
    } catch (error) {
      _reportOutputFailure(error, _stderr);
    }
  }

  StringSink _targetFor(Record record) {
    final threshold = _stderrThreshold;
    if (threshold == null) return _stdout;
    return record.level >= threshold ? _stderr : _stdout;
  }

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
