import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../level.dart';
import 'document_encoders.dart';
import 'file_text_encoder.dart';
import 'logger.dart';
import 'logger_core.dart';
import 'logfmt_encoder.dart';
import 'mace_file_encoder.dart';
import 'machine_schema.dart';
import 'record.dart';

/// Called when file output fails.
typedef FileErrorHandler = void Function(Object error, StackTrace stackTrace);

/// File rotation configuration.
///
/// Only strict size-based rotation is currently implemented. [maxBytes] is a
/// whole-event UTF-8 byte cap and [maxFiles] counts retained backups, not the
/// active file.
final class FileRotation {
  /// Creates a strict size-based rotation policy.
  factory FileRotation.size({required int maxBytes, int maxFiles = 5}) {
    if (maxBytes < 1) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'must be positive');
    }
    if (maxFiles < 1) {
      throw ArgumentError.value(maxFiles, 'maxFiles', 'must be positive');
    }
    return FileRotation._size(maxBytes: maxBytes, maxFiles: maxFiles);
  }

  const FileRotation._size({required this._maxBytes, required this._maxFiles});

  final int _maxBytes;
  final int _maxFiles;
}

/// Encodes one complete event frame for file output.
typedef _FileEventEncoder = String Function(Record record);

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
    FileRotation? rotation,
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
    resource: _FileResource.open(
      path,
      rotation,
      append: append,
      onError: onError,
    ),
    flushOn: flushOn,
    name: name,
  );

  /// Creates a fully plain text file logger opened eagerly at [path].
  ///
  /// [layout] controls whether embedded newlines are escaped or rendered with
  /// visual continuations. Parent directories are not created.
  factory FileLogger.text(
    String path, {
    String? name,
    FileTextLayout layout = FileTextLayout.singleLine,
    FileRotation? rotation,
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
    eventEncoder: (record) => '${encodeFileTextRecord(record, layout)}\n',
    resource: _FileResource.open(
      path,
      rotation,
      append: append,
      onError: onError,
    ),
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
    FileRotation? rotation,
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
    eventEncoder: (record) =>
        '${encodeLogfmtRecord(record, newlineMode: newlineMode)}\n',
    resource: _FileResource.open(
      path,
      rotation,
      append: append,
      onError: onError,
    ),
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
    FileRotation? rotation,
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
    resource: _FileResource.open(
      path,
      rotation,
      append: append,
      onError: onError,
    ),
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
    FileRotation? rotation,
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
    resource: _FileResource.open(
      path,
      rotation,
      append: append,
      onError: onError,
    ),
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
    FileRotation? rotation,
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
    resource: _FileResource.open(
      path,
      rotation,
      append: append,
      onError: onError,
    ),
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

final class _OversizedFileEventError implements Exception {
  const _OversizedFileEventError({
    required this.byteLength,
    required this.maxBytes,
  });

  final int byteLength;
  final int maxBytes;

  @override
  String toString() =>
      'File log event requires $byteLength UTF-8 bytes, exceeding the '
      '$maxBytes-byte empty-file rotation cap';
}

final class _FileResource {
  _FileResource.open(
    this.path,
    this._rotation, {
    required bool append,
    required this.onError,
  }) {
    _openActive(append ? FileMode.append : FileMode.write);
  }

  final String path;
  final FileRotation? _rotation;
  RandomAccessFile? _file;
  final FileErrorHandler? onError;
  bool closed = false;
  int _size = 0;

  void write(String frame) {
    if (closed) return;
    final bytes = utf8.encode(frame).length;
    final rotation = _rotation;
    if (rotation != null) {
      if (bytes > rotation._maxBytes) {
        _report(
          _OversizedFileEventError(
            byteLength: bytes,
            maxBytes: rotation._maxBytes,
          ),
          StackTrace.current,
        );
        return;
      }
      if (_size > 0 && _size + bytes > rotation._maxBytes && !_rotate()) {
        return;
      }
    }
    try {
      final file = _file;
      if (file != null) {
        file.writeStringSync(frame);
        _size += bytes;
      }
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

  void _openActive(FileMode mode) {
    try {
      final active = File(path);
      _size = mode == FileMode.append && active.existsSync()
          ? active.lengthSync()
          : 0;
      _file = active.openSync(mode: mode);
    } catch (error, stackTrace) {
      _file = null;
      _report(error, stackTrace);
    }
  }

  String _rotated(int index) {
    final dot = path.lastIndexOf('.');
    final slash = math.max(path.lastIndexOf('/'), path.lastIndexOf('\\'));
    if (dot > slash) {
      return '${path.substring(0, dot)}.$index${path.substring(dot)}';
    }
    return '$path.$index';
  }

  bool _rotate() {
    final rotation = _rotation;
    if (rotation == null) return true;
    final file = _file;
    if (file != null) {
      try {
        file.closeSync();
        _file = null;
      } catch (error, stackTrace) {
        _report(error, stackTrace);
        return false;
      }
    }

    try {
      final oldest = File(_rotated(rotation._maxFiles));
      if (oldest.existsSync()) oldest.deleteSync();
      for (var index = rotation._maxFiles - 1; index >= 1; index--) {
        final backup = File(_rotated(index));
        if (backup.existsSync()) backup.renameSync(_rotated(index + 1));
      }
      final active = File(path);
      if (active.existsSync()) active.renameSync(_rotated(1));
    } catch (error, stackTrace) {
      _report(error, stackTrace);
      _openActive(FileMode.append);
      return false;
    }

    _size = 0;
    _openActive(FileMode.append);
    return _file != null;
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
