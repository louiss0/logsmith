import 'dart:convert';
import 'dart:io';

import '../level.dart';
import 'logger.dart';
import 'logger_core.dart';
import 'document_encoders.dart';
import 'machine_logger.dart' show machineRecordToValueTree;
import 'mace_file_encoder.dart';
import 'record.dart';

/// Called when file output fails.
typedef FileErrorHandler = void Function(Object error, StackTrace stackTrace);

/// Encodes one complete event frame for file output.
typedef _FileEventEncoder = String Function(Record record);

/// A file-artifact logger that writes structured events.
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
  }) => FileLogger._(
    LoggerCore(
      captureCaller: captureCaller,
      captureIsolate: captureIsolate,
      zoneAttrs: zoneAttrs,
    ),
    eventEncoder: _jsonEventEncoder(_jsonEncoderFor(jsonIndent)),
    resource: _FileResource.open(path, append: append, onError: onError),
    flushOn: flushOn,
    name: name,
  );

  /// Creates a YAML file logger opened eagerly at [path].
  ///
  /// Every event is a document beginning with `---`, producing a valid
  /// multi-document YAML stream.
  factory FileLogger.yaml(
    String path, {
    String? name,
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
    eventEncoder: encodeYamlFileEvent,
    resource: _FileResource.open(path, append: append, onError: onError),
    flushOn: flushOn,
    name: name,
  );

  /// Creates a TOML file logger opened eagerly at [path].
  ///
  /// Every event is appended as a `[[event]]` array-of-tables entry, keeping
  /// the artifact one valid TOML document.
  factory FileLogger.toml(
    String path, {
    String? name,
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
    eventEncoder: encodeTomlFileEvent,
    resource: _FileResource.open(path, append: append, onError: onError),
    flushOn: flushOn,
    name: name,
  );

  /// Creates a Mace file logger opened eagerly at [path].
  ///
  /// Every event is a canonical multiline Mace document. Documents are
  /// concatenated as a balanced-document sequence; consumers split complete
  /// documents rather than lines or blank lines.
  factory FileLogger.mace(
    String path, {
    String? name,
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
    eventEncoder: encodeMaceFileEvent,
    resource: _FileResource.open(path, append: append, onError: onError),
    flushOn: flushOn,
    name: name,
  );

  FileLogger._(
    this._core, {
    required this._eventEncoder,
    required this._resource,
    required this._flushOn,
    super.name,
  });

  final LoggerCore _core;
  final _FileEventEncoder _eventEncoder;
  final _FileResource _resource;
  final Level? _flushOn;

  static JsonEncoder _jsonEncoderFor(int? indent) {
    if (indent != null && indent < 0) {
      throw ArgumentError.value(indent, 'jsonIndent', 'must be nonnegative');
    }
    return JsonEncoder.withIndent(indent == null ? null : ' ' * indent);
  }

  static _FileEventEncoder _jsonEventEncoder(JsonEncoder encoder) =>
      (record) => '${encoder.convert(machineRecordToValueTree(record))}\n';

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
      frame = _eventEncoder(record);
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
    eventEncoder: _eventEncoder,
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
