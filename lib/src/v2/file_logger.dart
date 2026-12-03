import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../level.dart';
import 'file_text_encoder.dart';
import 'logger.dart';
import 'logger_core.dart';
import 'logfmt_encoder.dart';
import 'record.dart';
import 'serialization.dart';

final _fileClockKey = Object();

/// Runs [body] with file rotation reading time from [clock].
///
/// This is an internal test seam: FileLogger's public contract deliberately
/// does not expose clock or rotation scheduling machinery.
R runWithFileLoggerClock<R>({
  required DateTime Function() clock,
  required R Function() body,
}) => runZoned(body, zoneValues: {_fileClockKey: clock});

DateTime Function() _fileClock() {
  final zoned = Zone.current[_fileClockKey];
  if (zoned is DateTime Function()) return zoned;
  return () => DateTime.now();
}

/// Called when file output fails.
///
/// The callback receives open/write/rotation/flush failures reported through
/// the file logger error path. Throwing from the callback does not make the
/// logging call rethrow; failures remain contained by the logger.
typedef FileErrorHandler = void Function(Object error, StackTrace stackTrace);

/// How time-based file rotation boundaries are chosen.
enum FileTimeRotationMode {
  /// Rotate on UTC epoch-aligned period boundaries.
  aligned,

  /// Rotate one period after the active file is opened or rotated.
  rolling,
}

/// File rotation configuration.
///
/// Size caps are strict whole-event UTF-8 byte caps: an event is never split
/// across files. Time-containing policies use UTC hybrid timestamp/sequence
/// backup names. `maxFiles` counts retained backups, not the active file. All
/// byte counts, periods, and backup counts must be positive.
final class FileRotation {
  /// Creates a strict size-based rotation policy.
  ///
  /// Rotation occurs before writing an event that would exceed [maxBytes] in
  /// the active file. If one complete event cannot fit in an empty file, the
  /// event is rejected through the file logger's error path rather than split.
  factory FileRotation.size({required int maxBytes, int maxFiles = 5}) {
    _validatePositive(maxBytes, 'maxBytes');
    _validatePositive(maxFiles, 'maxFiles');
    return FileRotation._(maxBytes: maxBytes, maxFiles: maxFiles);
  }

  /// Creates a time-based rotation policy.
  ///
  /// [mode] chooses UTC epoch-aligned boundaries or rolling boundaries measured
  /// from file creation. [period] must be positive.
  factory FileRotation.time({
    required Duration period,
    FileTimeRotationMode mode = FileTimeRotationMode.aligned,
    int maxFiles = 5,
  }) {
    _validatePositivePeriod(period);
    _validatePositive(maxFiles, 'maxFiles');
    return FileRotation._(period: period, mode: mode, maxFiles: maxFiles);
  }

  /// Creates a rotation policy limited by both size and time.
  ///
  /// Whichever boundary is reached first rotates the active file. Both
  /// [maxBytes] and [period] must be positive.
  factory FileRotation.sizeAndTime({
    required int maxBytes,
    required Duration period,
    FileTimeRotationMode mode = FileTimeRotationMode.aligned,
    int maxFiles = 5,
  }) {
    _validatePositive(maxBytes, 'maxBytes');
    _validatePositivePeriod(period);
    _validatePositive(maxFiles, 'maxFiles');
    return FileRotation._(
      maxBytes: maxBytes,
      period: period,
      mode: mode,
      maxFiles: maxFiles,
    );
  }

  const FileRotation._({
    this._maxBytes,
    this._period,
    this._mode = FileTimeRotationMode.aligned,
    required this._maxFiles,
  });

  final int? _maxBytes;
  final Duration? _period;
  final FileTimeRotationMode _mode;
  final int _maxFiles;

  static void _validatePositive(int value, String name) {
    if (value < 1) {
      throw ArgumentError.value(value, name, 'must be positive');
    }
  }

  static void _validatePositivePeriod(Duration period) {
    if (period.inMicroseconds < 1) {
      throw ArgumentError.value(period, 'period', 'must be positive');
    }
  }
}

/// Encodes one complete event frame for file output.
typedef _FileEventEncoder = String Function(Record record);

/// A file-artifact logger that writes complete events in a selected format.
///
/// The file is opened eagerly and parent directories are not created. Events
/// are written as complete frames, making artifacts safe to consume frame by
/// frame even when rotation is enabled. Loggers returned by [withAttrs] share
/// the same underlying file resource; closing any one of them closes that
/// shared resource. Logging after close throws [StateError].
///
/// All format constructors accept the same lifecycle and metadata options:
/// `rotation` bounds retained output, `flushOn` chooses a severity that
/// triggers an immediate file flush, `append` selects append versus
/// truncate-on-open, `onError` observes output failures, and
/// `captureCaller`/`captureIsolate` opt into diagnostic metadata. `zoneAttrs`
/// copies selected zone values into each record; its keys are attr names and
/// its values are zone keys.
///
/// ```dart
/// import 'dart:io';
/// import 'package:logsmith/logsmith.dart';
///
/// Future<void> main() async {
///   Directory('logs').createSync(recursive: true);
///   final log = FileLogger(
///     'logs/app.jsonl',
///     rotation: FileRotation.size(maxBytes: 1024 * 1024, maxFiles: 5),
///     flushOn: Level.error,
///   );
///
///   log.info('import started', attrs: {'job_id': 'job-18'});
///   log.error('import failed', attrs: {'row': 27});
///   await log.close();
/// }
/// ```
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
  }) {
    if (jsonIndent != null && jsonIndent < 0) {
      throw ArgumentError.value(
        jsonIndent,
        'jsonIndent',
        'must be nonnegative',
      );
    }
    return FileLogger._(
      LoggerCore(
        captureCaller: captureCaller,
        captureIsolate: captureIsolate,
        zoneAttrs: zoneAttrs,
      ),
      eventEncoder: JsonRecordSerializer(indent: jsonIndent).encode,
      resource: _FileResource.open(
        path,
        rotation,
        append: append,
        onError: onError,
      ),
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
    eventEncoder: TextRecordSerializer(layout: layout).encode,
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
    eventEncoder: LogfmtRecordSerializer(newlineMode: newlineMode).encode,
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
    eventEncoder: const YamlRecordSerializer().encode,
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
    eventEncoder: const TomlRecordSerializer().encode,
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
    eventEncoder: const MaceRecordSerializer().encode,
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

  /// Writes one complete event frame to the active file.
  ///
  /// Rotation is evaluated as part of the write. Severities at or above the
  /// configured `flushOn` threshold trigger an immediate flush. Logging after
  /// close throws [StateError]; ordinary output failures are reported through
  /// the configured error path.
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

  /// Returns a derived file logger sharing the same open file resource.
  ///
  /// Persistent attrs differ between the original and derived logger, but
  /// their output frames, rotation state, flush behavior, and close lifecycle
  /// are shared.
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

final class _TimeBackup {
  const _TimeBackup(
    this.file, {
    required this.timestamp,
    required this.sequence,
  });

  final File file;
  final String timestamp;
  final int sequence;
}

final class _FileResource {
  _FileResource.open(
    this.path,
    this._rotation, {
    required bool append,
    required this.onError,
  }) : _clock = _fileClock() {
    _openActive(append ? FileMode.append : FileMode.write);
    _resetTimeRotationAnchor();
  }

  final String path;
  final FileRotation? _rotation;
  final DateTime Function() _clock;
  RandomAccessFile? _file;
  final FileErrorHandler? onError;
  bool closed = false;
  int _size = 0;
  DateTime? _nextRotationAt;

  void write(String frame) {
    if (closed) return;
    final bytes = utf8.encode(frame).length;
    final rotation = _rotation;
    if (rotation != null && rotation._period != null && _timeRotationDue()) {
      if (!_rotate()) return;
    }
    final maxBytes = rotation?._maxBytes;
    if (rotation != null && maxBytes != null) {
      if (bytes > maxBytes) {
        _report(
          _OversizedFileEventError(byteLength: bytes, maxBytes: maxBytes),
          StackTrace.current,
        );
        return;
      }
      if (_size > 0 && _size + bytes > maxBytes && !_rotate()) {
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

  String _rotated(int index) => _backupPath('$index');

  String _timeRotated(String timestamp, int sequence) =>
      _backupPath('$timestamp.$sequence');

  String _backupPath(String infix) {
    final slash = math.max(path.lastIndexOf('/'), path.lastIndexOf('\\'));
    final prefix = slash >= 0 ? path.substring(0, slash + 1) : '';
    final name = slash >= 0 ? path.substring(slash + 1) : path;
    final dot = name.lastIndexOf('.');
    if (dot >= 0) {
      return '$prefix${name.substring(0, dot)}.$infix${name.substring(dot)}';
    }
    return '$prefix$name.$infix';
  }

  String _timestampForBackup(DateTime time) {
    final utc = time.toUtc();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${utc.year.toString().padLeft(4, '0')}'
        '${two(utc.month)}${two(utc.day)}'
        'T${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
  }

  String _fileName(String filePath) {
    final slash = math.max(
      filePath.lastIndexOf('/'),
      filePath.lastIndexOf('\\'),
    );
    return slash >= 0 ? filePath.substring(slash + 1) : filePath;
  }

  Iterable<_TimeBackup> _timeBackups() sync* {
    final slash = math.max(path.lastIndexOf('/'), path.lastIndexOf('\\'));
    final directoryPath = slash >= 0 ? path.substring(0, slash + 1) : '.';
    final directory = Directory(directoryPath);
    if (!directory.existsSync()) return;

    final name = _fileName(path);
    final dot = name.lastIndexOf('.');
    final stem = dot >= 0 ? name.substring(0, dot) : name;
    final extension = dot >= 0 ? name.substring(dot) : '';
    final pattern = RegExp(
      '^${RegExp.escape('$stem.')}'
      r'(\d{8}T\d{6}Z)\.([0-9]+)'
      '${RegExp.escape(extension)}'
      r'$',
    );

    for (final entity in directory.listSync()) {
      if (entity is! File) continue;
      final match = pattern.firstMatch(_fileName(entity.path));
      if (match == null) continue;
      yield _TimeBackup(
        entity,
        timestamp: match.group(1)!,
        sequence: int.parse(match.group(2)!),
      );
    }
  }

  int _nextTimeBackupSequence(String timestamp) {
    var sequence = 1;
    for (final backup in _timeBackups()) {
      if (backup.timestamp == timestamp && backup.sequence >= sequence) {
        sequence = backup.sequence + 1;
      }
    }
    return sequence;
  }

  void _pruneTimeBackups(int maxFiles) {
    final backups = _timeBackups().toList()
      ..sort((left, right) {
        final timestampOrder = left.timestamp.compareTo(right.timestamp);
        if (timestampOrder != 0) return timestampOrder;
        return left.sequence.compareTo(right.sequence);
      });
    if (backups.length <= maxFiles) return;
    for (final backup in backups.take(backups.length - maxFiles)) {
      if (backup.file.existsSync()) backup.file.deleteSync();
    }
  }

  bool _timeRotationDue() {
    final deadline = _nextRotationAt;
    if (deadline == null) return false;
    return !_clock().toUtc().isBefore(deadline);
  }

  void _resetTimeRotationAnchor() {
    final rotation = _rotation;
    final period = rotation?._period;
    if (rotation == null || period == null) {
      _nextRotationAt = null;
      return;
    }
    final now = _clock().toUtc();
    _nextRotationAt = switch (rotation._mode) {
      FileTimeRotationMode.aligned => _nextAlignedBoundary(now, period),
      FileTimeRotationMode.rolling => now.add(period),
    };
  }

  static DateTime _nextAlignedBoundary(DateTime now, Duration period) {
    final periodMicroseconds = period.inMicroseconds;
    final nowMicroseconds = now.microsecondsSinceEpoch;
    var index = nowMicroseconds ~/ periodMicroseconds;
    if (nowMicroseconds < 0 && nowMicroseconds % periodMicroseconds != 0) {
      index--;
    }
    return DateTime.fromMicrosecondsSinceEpoch(
      (index + 1) * periodMicroseconds,
      isUtc: true,
    );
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
      if (rotation._period == null) {
        final oldest = File(_rotated(rotation._maxFiles));
        if (oldest.existsSync()) oldest.deleteSync();
        for (var index = rotation._maxFiles - 1; index >= 1; index--) {
          final backup = File(_rotated(index));
          if (backup.existsSync()) backup.renameSync(_rotated(index + 1));
        }
        final active = File(path);
        if (active.existsSync()) active.renameSync(_rotated(1));
      } else {
        final timestamp = _timestampForBackup(_clock());
        final backupPath = _timeRotated(
          timestamp,
          _nextTimeBackupSequence(timestamp),
        );
        final active = File(path);
        if (active.existsSync()) active.renameSync(backupPath);
        _pruneTimeBackups(rotation._maxFiles);
      }
    } catch (error, stackTrace) {
      _report(error, stackTrace);
      _openActive(FileMode.append);
      return false;
    }

    _size = 0;
    _openActive(FileMode.append);
    if (_file != null) _resetTimeRotationAnchor();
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
