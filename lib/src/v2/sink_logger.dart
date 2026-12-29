import 'dart:convert';

import '../level.dart';
import 'fallback_diagnostics.dart';
import 'logger.dart';
import 'logger_core.dart';
import 'machine_schema.dart';
import 'record.dart';
import 'record_serializer.dart';

/// Called when sink output fails.
///
/// The callback receives serialization or sink write failures reported through
/// the sink logger error path. Throwing from the callback does not make the
/// logging call rethrow; failures remain contained by the logger.
typedef SinkErrorHandler = void Function(Object error, StackTrace stackTrace);

final class _DefaultJsonRecordSerializer implements RecordSerializer {
  const _DefaultJsonRecordSerializer();

  @override
  String encode(Record record) =>
      '${const JsonEncoder().convert(machineRecordToValueTree(record))}\n';
}

void _reportSinkFailure(
  SinkErrorHandler? onError,
  Object error,
  StackTrace stackTrace,
) {
  final errorText = _describeFailure(error);
  final hook = onError;
  if (hook != null) {
    try {
      hook(error, stackTrace);
    } catch (hookError) {
      writeFallbackDiagnostic(
        'logsmith: sink output failed: $errorText; '
        'onError hook failed: ${_describeFailure(hookError)}',
      );
    }
    return;
  }
  writeFallbackDiagnostic('logsmith: sink output failed: $errorText');
}

String _describeFailure(Object error) {
  try {
    return error.toString();
  } catch (_) {
    return 'Instance of ${error.runtimeType}';
  }
}

/// A portable logger that writes complete serialized frames to text sinks.
///
/// `SinkLogger` writes one complete serialized frame per accepted record to a
/// caller-supplied primary [StringSink] or error sink. By default, warning and
/// more severe records go to the error sink while lower-severity records go to
/// the primary sink, mirroring machine routing. Passing `errorThreshold: null`
/// routes every record to the primary sink, and omitting [errorSink] falls
/// back to the primary sink for routed records.
///
/// The default serializer emits compact newline-terminated JSON equivalent to
/// `JsonRecordSerializer()`. Callers may supply any [RecordSerializer]; its
/// returned string is written unchanged as one frame. The sink seam does not
/// imply stdout, stderr, files, browser console methods, or terminal
/// capability.
///
/// Serialization and sink write failures are contained and reported to
/// [onError] when configured, or to the portable fallback diagnostic path
/// otherwise. They never escape the logging call.
///
/// ```dart
/// import 'package:logsmith/logsmith_core.dart';
///
/// void main() {
///   final primary = StringBuffer();
///   final errors = StringBuffer();
///   final log = SinkLogger(
///     primary,
///     errorSink: errors,
///     errorThreshold: Level.warning,
///     name: 'audit',
///   );
///
///   log.info('request started', attrs: {'request_id': 'req-42'});
///   log.warning('request slowed', attrs: {'duration_ms': 1200});
/// }
/// ```
final class SinkLogger extends Logger {
  /// Creates a sink logger writing to [primarySink] and optionally [errorSink].
  ///
  /// Records at [errorThreshold] and above route to [errorSink]; lower
  /// severities route to [primarySink]. The default threshold is
  /// [Level.warning]; an explicit null threshold routes every record to
  /// [primarySink]. When [errorSink] is omitted, routed records fall back to
  /// [primarySink].
  ///
  /// [serializer] defaults to compact newline-terminated JSON. [onError]
  /// observes serialization and write failures; without a hook, failures are
  /// written through the portable fallback diagnostic path.
  factory SinkLogger(
    StringSink primarySink, {
    StringSink? errorSink,
    Level? errorThreshold = Level.warning,
    RecordSerializer? serializer,
    SinkErrorHandler? onError,
    String? name,
  }) => SinkLogger._(
    LoggerCore(),
    primarySink,
    errorSink,
    errorThreshold,
    serializer ?? const _DefaultJsonRecordSerializer(),
    onError,
    name: name,
  );

  SinkLogger._(
    this._core,
    this._primarySink,
    this._errorSink,
    this._errorThreshold,
    this._serializer,
    this._onError, {
    super.name,
  });

  final LoggerCore _core;
  final StringSink _primarySink;
  final StringSink? _errorSink;
  final Level? _errorThreshold;
  final RecordSerializer _serializer;
  final SinkErrorHandler? _onError;

  /// Validates and snapshots the event, serializes one frame, and writes it to
  /// the sink selected by the configured severity threshold.
  ///
  /// Serialization and write failures are contained and reported through
  /// [SinkErrorHandler] when configured or the portable fallback diagnostic
  /// path otherwise.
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
      target.write(_serializer.encode(record));
    } catch (failure, failureStack) {
      _reportSinkFailure(_onError, failure, failureStack);
    }
  }

  StringSink _targetFor(Record record) {
    final threshold = _errorThreshold;
    if (threshold == null) return _primarySink;
    return record.level >= threshold
        ? (_errorSink ?? _primarySink)
        : _primarySink;
  }

  /// Returns a sink logger carrying additional persistent attrs.
  ///
  /// Sinks, routing threshold, serializer, error handling, and logger name are
  /// preserved.
  @override
  SinkLogger withAttrs(Map<String, Object?> attrs) => SinkLogger._(
    _core.derive(attrs),
    _primarySink,
    _errorSink,
    _errorThreshold,
    _serializer,
    _onError,
    name: name,
  );
}
