import 'dart:convert';
import 'dart:io';

import '../level.dart';
import 'file_text_encoder.dart';
import 'logger.dart';
import 'logger_core.dart';
import 'logfmt_encoder.dart';
import 'machine_schema.dart';
import 'record.dart';

/// Called when file output fails.
typedef FileErrorHandler = void Function(Object error, StackTrace stackTrace);

/// A file-artifact logger that writes complete events in a selected format.
final class FileLogger extends Logger {
  /// Creates a JSON file logger opened eagerly at [path].
  ///
  /// Null [jsonIndent] emits compact JSON Lines; a non-null indent emits a
  /// sequence of complete pretty JSON values. Parent directories are not
  /// created.
  factory FileLogger(
    String path, {
    String? name,
    int? jsonIndent,
    Level? flushOn = Level.error,
    bool append = true,
    FileErrorHandler? onError,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  }) {
    final jsonEncoder = _jsonEncoderFor(jsonIndent);
    return FileLogger._(
      LoggerCore(
        captureCaller: captureCaller,
        captureIsolate: captureIsolate,
        zoneAttrs: zoneAttrs,
      ),
      encodeRecord: (record) =>
          jsonEncoder.convert(machineRecordToValueTree(record)),
      resource: _FileResource.open(path, append: append, onError: onError),
      flushOn: flushOn,
      name: name,
    );
  }

  /// Creates a fully plain text file logger opened eagerly at [path].
  ///
  /// [layout] controls whether embedded newlines are escaped or rendered with
  /// visual continuations. Parent directories are not created.
  factory FileLogger.text(
    String path, {
    String? name,
    FileTextLayout layout = FileTextLayout.singleLine,
    Level? flushOn = Level.error,
    bool append = true,
    FileErrorHandler? onError,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  }) => FileLogger._(
    LoggerCore(
      captureCaller: captureCaller,
      captureIsolate: captureIsolate,
      zoneAttrs: zoneAttrs,
    ),
    encodeRecord: (record) => encodeFileTextRecord(record, layout),
    resource: _FileResource.open(path, append: append, onError: onError),
    flushOn: flushOn,
    name: name,
  );

  /// Creates a dot-flattened logfmt file logger opened eagerly at [path].
  ///
  /// [newlineMode] controls how newline-containing strings are represented;
  /// the default visual mode matches machine logfmt output. Parent directories
  /// are not created.
  factory FileLogger.logfmt(
    String path, {
    String? name,
    LogfmtNewlineMode newlineMode = LogfmtNewlineMode.visual,
    Level? flushOn = Level.error,
    bool append = true,
    FileErrorHandler? onError,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  }) => FileLogger._(
    LoggerCore(
      captureCaller: captureCaller,
      captureIsolate: captureIsolate,
      zoneAttrs: zoneAttrs,
    ),
    encodeRecord: (record) =>
        encodeLogfmtRecord(record, newlineMode: newlineMode),
    resource: _FileResource.open(path, append: append, onError: onError),
    flushOn: flushOn,
    name: name,
  );

  FileLogger._(
    this._core, {
    required this._encodeRecord,
    required this._resource,
    required this._flushOn,
    super.name,
  });

  final LoggerCore _core;
  final String Function(Record record) _encodeRecord;
  final _FileResource _resource;
  final Level? _flushOn;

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
    if (_resource.closed) {
      throw StateError('Cannot log with a closed FileLogger.');
    }
    final record = _core.buildRecord(
      name: name,
      level: level,
      message: message,
      attrs: attrs,
      error: error,
      stackTrace: stackTrace,
    );
    final String frame;
    try {
      frame = '${_encodeRecord(record)}\n';
    } catch (outputError, outputStackTrace) {
      _resource._report(outputError, outputStackTrace);
      return;
    }
    _resource.write(frame);
    final flushOn = _flushOn;
    if (flushOn != null && level >= flushOn) {
      _resource.flushNow();
    }
  }

  /// Flushes pending output using the strongest available file flush.
  ///
  /// Errors are reported through the configured error path rather than
  /// completing the returned future with an error.
  Future<void> flush() {
    _resource.flushNow();
    return Future<void>.value();
  }

  /// Flushes and closes the shared file resource. Safe to call more than once.
  Future<void> close() {
    _resource.close();
    return Future<void>.value();
  }

  @override
  FileLogger withAttrs(Map<String, Object?> attrs) => FileLogger._(
    _core.derive(attrs),
    encodeRecord: _encodeRecord,
    resource: _resource,
    flushOn: _flushOn,
    name: name,
  );
}

final class _FileResource {
  _FileResource.open(
    String path, {
    required bool append,
    required this.onError,
  }) {
    try {
      _file = File(path)
          .openSync(mode: append ? FileMode.append : FileMode.write);
    } catch (error, stackTrace) {
      _file = null;
      _report(error, stackTrace);
    }
  }

  RandomAccessFile? _file;
  final FileErrorHandler? onError;
  bool closed = false;

  void write(String frame) {
    if (closed) return;
    try {
      _file?.writeStringSync(frame);
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
  }

  void flushNow() {
    if (closed) return;
    try {
      _file?.flushSync();
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
  }

  void close() {
    if (closed) return;
    closed = true;
    final file = _file;
    _file = null;
    if (file == null) return;
    try {
      file.flushSync();
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
    try {
      file.closeSync();
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
  }

  void _report(Object error, StackTrace stackTrace) {
    final errorText = Error.safeToString(error);
    final errorHandler = onError;
    if (errorHandler != null) {
      try {
        errorHandler(error, stackTrace);
      } catch (hookError) {
        _fallback(
          'logsmith: file output failed: $errorText; '
          'onError hook failed: ${Error.safeToString(hookError)}',
        );
      }
      return;
    }
    _fallback('logsmith: file output failed: $errorText');
  }

  void _fallback(String message) {
    try {
      stderr.writeln(message);
    } catch (_) {
      // Output failures never escape the logging call.
    }
  }
}
