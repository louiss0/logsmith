import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../level.dart';
import '../value_tree.dart' show valueToTree;
import 'logger.dart';
import 'logger_core.dart';
import 'record.dart';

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

/// Converts a v2 [Record] to the stable machine-consumer structured schema.
Map<String, Object?> machineRecordToValueTree(Record record) => {
  'level': record.level.name,
  'levelValue': record.level.value,
  'time': record.time.toUtc().toIso8601String(),
  'message': record.message,
  if (record.name != null) 'name': record.name,
  'attrs': valueToTree(record.attrs),
  if (record.error != null) 'error': record.error.toString(),
  if (record.stackTrace != null) 'stackTrace': record.stackTrace.toString(),
  if (record.caller != null) 'caller': record.caller,
  if (record.isolate case final isolate?)
    'isolate': {
      'id': isolate.id,
      if (isolate.vmId != null) 'vmId': isolate.vmId,
      if (isolate.name != null) 'name': isolate.name,
    },
};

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
    encodeRecord: _encodeLogfmtRecord,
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

String _encodeLogfmtRecord(Record record) {
  final parts = <String>[];

  void append(String key, Object? value) {
    if (value is Map && value.isNotEmpty) {
      for (final entry in value.entries) {
        append('$key.${entry.key}', entry.value);
      }
      return;
    }
    final text = value is String ? value : jsonEncode(value);
    parts.add('${_quoteLogfmt(key)}=${_quoteLogfmt(text)}');
  }

  for (final entry in machineRecordToValueTree(record).entries) {
    if (entry.key == 'attrs' && (entry.value as Map).isEmpty) continue;
    append(entry.key, entry.value);
  }
  return parts.join(' ');
}

final _logfmtNeedsQuotes = RegExp(r'[\s="\\\x00-\x1f\x7f]');

String _quoteLogfmt(String value) {
  if (value.isNotEmpty && !_logfmtNeedsQuotes.hasMatch(value)) return value;
  if (value.contains('\n')) {
    final lines = value.split('\n').map((line) {
      final quoted = jsonEncode(line);
      return quoted.substring(1, quoted.length - 1);
    });
    return '"${lines.join('\n  │ ')}"';
  }
  return jsonEncode(value);
}

void _reportOutputFailure(Object error, StringSink stderrSink) {
  try {
    stderrSink.writeln('logsmith: machine output failed: $error');
  } catch (_) {
    // Output failures never escape the logging call.
  }
}
