import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'color.dart';
import 'handler.dart';
import 'level.dart';
import 'record.dart';
import 'record_aware_sink.dart';
import 'stream_policy.dart';

/// Flushes and closes a sink owned by a [Handler] at shutdown (spec §5).
///
/// `stdout`/`stderr` are process-shared streams — they are flushed,
/// never closed. [FileSink]/[RotatingFileSink]/[IOSink] are flushed and
/// closed; [AnsiSink] forwards close to its wrapped sink; other
/// [StringSink]s (e.g. test fakes) have no async buffer to drain and are
/// left alone. Errors are reported through [onSinkError], never thrown.
Future<void> closeSink(StringSink sink, {SinkErrorHandler? onSinkError}) async {
  try {
    if (sink case final AnsiSink ansi) {
      await closeSink(ansi.sink, onSinkError: onSinkError);
    } else if (sink case final FileSink file) {
      await file.close();
    } else if (sink case final RotatingFileSink rotating) {
      rotating.close();
    } else if (identical(sink, stdout) || identical(sink, stderr)) {
      await (sink as Stdout).flush();
    } else if (sink case final IOSink io) {
      await io.flush();
      await io.close();
    }
  } catch (e, st) {
    reportSinkError(onSinkError, e, st);
  }
}

/// An `IOSink`-backed buffered file sink (spec §5).
///
/// Writes are buffered; the buffer is flushed when a record at or above
/// [flushOn] is written (via the [RecordAwareSink] seam) and on
/// [close]. Sink errors never throw into app code — they are reported
/// through [onSinkError] or a stderr fallback line.
final class FileSink implements RecordAwareSink {
  /// Opens [path] for buffered writing. [append] (default true) chooses
  /// `FileMode.append` vs `FileMode.write` (truncate).
  FileSink(
    String path, {
    bool append = true,
    this.flushOn = Level.error,
    this.onSinkError,
  }) {
    try {
      _sink = File(path)
          .openWrite(mode: append ? FileMode.append : FileMode.write);
    } catch (e, st) {
      reportSinkError(onSinkError, e, st);
      _sink = null;
    }
  }

  IOSink? _sink;

  /// Serializes flushes — `IOSink` forbids concurrent flush/close.
  Future<void>? _io;

  /// Records at or above this level flush the buffer after writing.
  final Level flushOn;

  /// Observes sink failures; see [SinkErrorHandler].
  final SinkErrorHandler? onSinkError;

  @override
  void write(Object? obj) {
    try {
      _sink?.write(obj);
    } catch (e, st) {
      reportSinkError(onSinkError, e, st);
    }
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {
    try {
      _sink?.writeAll(objects, separator);
    } catch (e, st) {
      reportSinkError(onSinkError, e, st);
    }
  }

  @override
  void writeCharCode(int charCode) {
    try {
      _sink?.writeCharCode(charCode);
    } catch (e, st) {
      reportSinkError(onSinkError, e, st);
    }
  }

  @override
  void writeln([Object? obj = '']) {
    try {
      _sink?.writeln(obj);
    } catch (e, st) {
      reportSinkError(onSinkError, e, st);
    }
  }

  @override
  void afterWrite(Record record) {
    if (record.level >= flushOn) unawaited(flush());
  }

  /// Flushes buffered output to disk. Errors are reported, not thrown.
  Future<void> flush() {
    final task = (_io ?? Future<void>.value()).then((_) async {
      try {
        await _sink?.flush();
      } catch (e, st) {
        reportSinkError(onSinkError, e, st);
      }
    });
    return _io = task;
  }

  /// Flushes and closes the file. Errors are reported, not thrown.
  Future<void> close() {
    final sink = _sink;
    _sink = null;
    final task = (_io ?? Future<void>.value()).then((_) async {
      try {
        await sink?.flush();
        await sink?.close();
      } catch (e, st) {
        reportSinkError(onSinkError, e, st);
      }
    });
    return _io = task;
  }
}

/// A size-based rotating file sink (spec §5): `app.log` → `app.1.log`,
/// `app.1.log` → `app.2.log`, … retaining [maxFiles] rotated backups
/// plus the active file.
///
/// Rotation happens before a write when the incoming line would push
/// the active file past [maxBytes]. Uses synchronous `RandomAccessFile`
/// I/O so renames are ordered (an open file cannot be renamed on
/// Windows). Errors never throw into app code.
final class RotatingFileSink implements RecordAwareSink {
  /// Opens [path] for appending with size-based rotation.
  ///
  /// [maxBytes] is the soft per-file size cap; [maxFiles] is the number
  /// of rotated backups retained (`app.1.log` … `app.N.log`).
  RotatingFileSink(
    String path, {
    required int maxBytes,
    int maxFiles = 5,
    this.flushOn = Level.error,
    this.onSinkError,
  }) : _path = path,
       _maxBytes = maxBytes,
       _maxFiles = maxFiles {
    if (maxBytes < 1) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'must be >= 1');
    }
    if (maxFiles < 1) {
      throw ArgumentError.value(maxFiles, 'maxFiles', 'must be >= 1');
    }
    _open();
  }

  final String _path;
  final int _maxBytes;
  final int _maxFiles;

  /// Records at or above this level flush the file after writing.
  final Level flushOn;

  /// Observes sink failures; see [SinkErrorHandler].
  final SinkErrorHandler? onSinkError;

  RandomAccessFile? _file;
  int _size = 0;

  String _rotated(int index) {
    final dot = _path.lastIndexOf('.');
    final slash = math.max(_path.lastIndexOf('/'), _path.lastIndexOf('\\'));
    if (dot > slash) {
      return '${_path.substring(0, dot)}.$index${_path.substring(dot)}';
    }
    return '$_path.$index';
  }

  void _open() {
    try {
      final file = File(_path);
      _size = file.existsSync() ? file.lengthSync() : 0;
      _file = file.openSync(mode: FileMode.append);
    } catch (e, st) {
      _file = null;
      reportSinkError(onSinkError, e, st);
    }
  }

  void _rotate() {
    try {
      _file?.closeSync();
      _file = null;
      final oldest = File(_rotated(_maxFiles));
      if (oldest.existsSync()) oldest.deleteSync();
      for (var i = _maxFiles - 1; i >= 1; i--) {
        final src = File(_rotated(i));
        if (src.existsSync()) src.renameSync(_rotated(i + 1));
      }
      final active = File(_path);
      if (active.existsSync()) active.renameSync(_rotated(1));
      _size = 0;
    } catch (e, st) {
      reportSinkError(onSinkError, e, st);
    } finally {
      _open();
    }
  }

  void _writeText(String text) {
    if (text.isEmpty) return;
    try {
      final bytes = utf8.encode(text).length;
      if (_size > 0 && _size + bytes > _maxBytes) _rotate();
      _file?.writeStringSync(text);
      _size += bytes;
    } catch (e, st) {
      reportSinkError(onSinkError, e, st);
    }
  }

  @override
  void write(Object? obj) => _writeText('$obj');

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {
    _writeText(objects.map((o) => '$o').join(separator));
  }

  @override
  void writeCharCode(int charCode) => _writeText(String.fromCharCode(charCode));

  @override
  void writeln([Object? obj = '']) => _writeText('$obj\n');

  @override
  void afterWrite(Record record) {
    if (record.level >= flushOn) flush();
  }

  /// Flushes buffered output to disk. Errors are reported, not thrown.
  void flush() {
    try {
      _file?.flushSync();
    } catch (e, st) {
      reportSinkError(onSinkError, e, st);
    }
  }

  /// Flushes and closes the active file. Errors are reported, not thrown.
  void close() {
    final file = _file;
    _file = null;
    try {
      file?.flushSync();
      file?.closeSync();
    } catch (e, st) {
      reportSinkError(onSinkError, e, st);
    }
  }
}

/// A bounded-queue wrapper around an inner [Handler] (spec §5).
///
/// Records are enqueued from the call path and drained off it via a
/// scheduled microtask — no isolate spawn. When the queue is full the
/// **oldest** record is dropped and the drop is reported through
/// [onSinkError] (default: stderr fallback). A `Level.fatal` (or
/// higher) record drains the queue synchronously before returning, so
/// pre-exit output is not lost; [close] drains what remains and should
/// be awaited before process exit.
///
/// [AsyncHandler] is not itself a [Handler] ([Handler] is `final`);
/// use [handler] where a `Handler` is required, e.g.:
///
/// ```dart
/// final async = AsyncHandler(inner, capacity: 256);
/// final log = Logger.singleLine(handlers: [async.handler]);
/// ```
final class AsyncHandler {
  /// Wraps the inner handler with a bounded queue of [capacity] records.
  AsyncHandler(
    this._inner, {
    int capacity = 1024,
    SinkErrorHandler? onSinkError,
  }) : _capacity = capacity,
       _onSinkError = onSinkError {
    if (capacity < 1) {
      throw ArgumentError.value(capacity, 'capacity', 'must be >= 1');
    }
    _front = Handler(
      format: (record) {
        _enqueue(record);
        return '';
      },
      kinds: _inner.kinds,
      policy: StreamPolicy.always(const _NullSink()),
      onSinkError: onSinkError,
    );
  }

  final Handler _inner;
  final int _capacity;
  final SinkErrorHandler? _onSinkError;
  final Queue<Record> _queue = Queue();
  late final Handler _front;
  bool _drainScheduled = false;
  bool _closed = false;

  /// A [Handler] view of this async wrapper — records routed through it
  /// are enqueued for off-path delivery to the inner handler.
  Handler get handler => _front;

  /// Enqueues [record] for delivery to the inner handler.
  void handle(Record record) => _front.handle(record);

  void _enqueue(Record record) {
    try {
      if (_closed) {
        reportSinkError(
          _onSinkError,
          StateError('logsmith: record dropped — async handler is closed'),
          StackTrace.current,
        );
        return;
      }
      if (_queue.length >= _capacity) {
        _queue.removeFirst();
        reportSinkError(
          _onSinkError,
          StateError('logsmith: queue full — dropped oldest record'),
          StackTrace.current,
        );
      }
      _queue.addLast(record);
      if (record.level >= Level.fatal) {
        _drainSync();
      } else {
        _scheduleDrain();
      }
    } catch (e, st) {
      reportSinkError(_onSinkError, e, st);
    }
  }

  void _scheduleDrain() {
    if (_drainScheduled) return;
    _drainScheduled = true;
    scheduleMicrotask(() {
      _drainScheduled = false;
      _drainSync();
    });
  }

  void _drainSync() {
    while (_queue.isNotEmpty) {
      final record = _queue.removeFirst();
      try {
        _inner.handle(record);
      } catch (e, st) {
        reportSinkError(_onSinkError, e, st);
      }
    }
  }

  /// Drains all queued records to the inner handler. Awaiting this
  /// guarantees every record enqueued so far has been delivered.
  Future<void> flush() async => _drainSync();

  /// Drains the queue and stops accepting records, then flushes and
  /// closes every sink the inner handler can route to (spec §5 — a
  /// buffered `FileSink` must not lose error-triggered flushes on
  /// shutdown). `stdout`/`stderr` are flushed but never closed.
  /// Enqueues after close are dropped and reported through
  /// [onSinkError]. Sink errors are reported, not thrown.
  Future<void> close() async {
    _drainSync();
    _closed = true;
    for (final sink in _inner.sinks) {
      await closeSink(sink, onSinkError: _onSinkError);
    }
  }
}

/// A [StringSink] that discards everything written to it.
final class _NullSink implements StringSink {
  const _NullSink();

  @override
  void write(Object? obj) {}

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {}

  @override
  void writeCharCode(int charCode) {}

  @override
  void writeln([Object? obj = '']) {}
}
