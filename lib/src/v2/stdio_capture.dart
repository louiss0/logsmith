import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../level.dart';
import 'capture_support.dart';
import 'logger.dart';

/// Converts native `dart:io` `stdout` and `stderr` writes inside a scoped
/// dynamic region into ordinary structured records.
///
/// Stdio capture is explicit composition for native VM applications: [run]
/// installs zoned `IOOverrides` for [body] and its zone-compatible asynchronous
/// work. Nothing is patched globally, and code running outside the installed
/// dynamic region keeps writing to the real process streams. Capture applies
/// only in the isolate where it is installed; isolate entry points must install
/// it separately, and cross-isolate aggregation is out of scope.
///
/// Each string write (`write`, `writeln`, `writeAll`, `writeCharCode`) and each
/// byte chunk added with `add` or `addStream` becomes one record delivered
/// synchronously at the write boundary to [destination]. Capture is
/// write/chunk-oriented: there is no logical line buffering, so a logical line
/// written in several chunks becomes several records. Records use
/// [stdoutSeverity] (default [Level.info]) or [stderrSeverity] (default
/// [Level.warning]) and carry the source identity at `logsmith.capture.source`
/// set to `stdout` or `stderr`, nested under the reserved `logsmith` map as
/// `{'logsmith': {'capture': {'source': 'stdout'}}}`.
///
/// Byte content is decoded incrementally per stream with the current stream
/// encoding, so multibyte characters split across chunks are reconstructed.
/// Malformed or incomplete sequences decode with normal replacement behavior,
/// and an encoding change resets the incremental decoder state. Only line
/// terminators supplied by `writeln` are removed from the message; embedded
/// newlines, whitespace, ANSI sequences, and control characters are preserved
/// without sanitizing or normalization. Zero-length raw writes are no-ops,
/// while a blank `writeln()` still produces an empty message.
///
/// Redirection is the default: captured output is not forwarded to the parent
/// stream. Pass `tee: true` to convert the output and then forward the original
/// bytes to the parent stream, which supports debugging and gradual adoption.
/// The fake streams delegate capability getters (`hasTerminal`, terminal
/// dimensions, `supportsAnsiEscapes`) to the parent streams, keep encoding and
/// line-terminator state like real `Stdout`, expose an equivalent capture view
/// through `nonBlocking`, and keep `flush`, `close`, and `done` local so the
/// real process streams are never closed or mutated.
///
/// Nested capture scopes are lexical innermost-wins. An inner scope owns
/// capture inside its dynamic region, and the outer scope sees that output only
/// when the inner scope tees into it. Output produced while emitting a captured
/// record is recursion-protected: it bypasses capture and is forwarded to the
/// parent stream, and the guard is shared across nested print and stdio capture
/// scopes.
///
/// Conversion and destination failures never propagate back through foreign
/// `stdout` or `stderr` writes. They are reported to [onError] when supplied,
/// or through guarded fallback diagnostics otherwise.
///
/// Split construction is canonical: construct a destination logger that should
/// write the real process streams before entering [run], and construct foreign
/// objects whose `stdout`/`stderr` reads should be captured inside it. The
/// `stdout` and `stderr` getters are read when they are accessed, so objects
/// that capture the stream once at construction time keep the stream they saw
/// at construction time.
///
/// ```dart
/// import 'dart:io';
///
/// import 'package:logsmith/logsmith.dart';
///
/// void main() {
///   // Construct the real-stream destination before entering capture.
///   final log = TerminalLogger.singleLine(name: 'legacy');
///
///   StdioCapture.run(log, () {
///     stdout.writeln('legacy stdout');
///     stderr.writeln('legacy stderr');
///   });
/// }
/// ```
abstract final class StdioCapture {
  /// Runs [body] with native `stdout` and `stderr` writes captured into
  /// [destination].
  ///
  /// [stdoutSeverity] defaults to [Level.info] and [stderrSeverity] defaults to
  /// [Level.warning]. With `tee: false` (the default), captured output is
  /// redirected: it is converted to a record and suppressed from the parent
  /// stream. With `tee: true`, output is converted first and then forwarded to
  /// the parent stream, preserving conversion-then-output ordering.
  ///
  /// [onError] observes conversion and destination failures, which are never
  /// rethrown through foreign writes.
  ///
  /// Returns the value returned by [body], including a [Future] for
  /// asynchronous bodies. The helper does not flush or close [destination] and
  /// never closes or mutates the real process streams; the caller retains
  /// logger lifecycle ownership.
  static T run<T>(
    Logger destination,
    T Function() body, {
    Level stdoutSeverity = Level.info,
    Level stderrSeverity = Level.warning,
    bool tee = false,
    CaptureErrorHandler? onError,
  }) {
    final guard = captureGuardFor(Zone.current);
    final parentStdout = stdout;
    final parentStderr = stderr;
    final capturedStdout = _CaptureStdout(
      parent: parentStdout,
      destination: destination,
      severity: stdoutSeverity,
      source: 'stdout',
      tee: tee,
      onError: onError,
      guard: guard,
    );
    final capturedStderr = _CaptureStdout(
      parent: parentStderr,
      destination: destination,
      severity: stderrSeverity,
      source: 'stderr',
      tee: tee,
      onError: onError,
      guard: guard,
    );
    return _runWithCapture(
      guard: guard,
      stdoutStream: capturedStdout,
      stderrStream: capturedStderr,
      body: body,
    );
  }
}

/// Converts native `stdout`/`stderr` writes and Dart `print` output inside one
/// scoped dynamic region into ordinary structured records.
///
/// Environment capture is the native combined convenience over [PrintCapture]
/// and [StdioCapture]: it installs a zone print hook and zoned `IOOverrides`
/// for `stdout` and `stderr` in one dynamic region, sharing one recursion
/// guard. Nothing is patched globally, and capture applies only in the isolate
/// where it is installed. `stdin`, files, sockets, process exit, and other
/// `IOOverrides` planes are not intercepted.
///
/// `print` output becomes one record per print call with [printSeverity]
/// (default [Level.info]) and source `print`. Stdio writes become write/chunk
/// records with [stdoutSeverity] (default [Level.info]) or [stderrSeverity]
/// (default [Level.warning]) and source `stdout` or `stderr`. All captured
/// records carry the source identity at `logsmith.capture.source`, nested
/// under the reserved `logsmith` map, and are ordinary records for the
/// destination pipeline.
///
/// Conversion and delivery ordering, chunk conversion, incremental decoding,
/// fake-stream behavior, redirect versus explicit tee forwarding, innermost-wins
/// nesting, shared recursion protection, failure containment, and split
/// construction follow [PrintCapture] and [StdioCapture]. Construct a
/// destination logger that should write the real process streams before
/// entering [run], and construct foreign objects whose `stdout`/`stderr` reads
/// should be captured inside it.
///
/// ```dart
/// import 'dart:io';
///
/// import 'package:logsmith/logsmith.dart';
///
/// void main() {
///   final log = TerminalLogger.singleLine(name: 'legacy');
///
///   EnvironmentCapture.run(log, () {
///     print('legacy print');
///     stdout.writeln('legacy stdout');
///     stderr.writeln('legacy stderr');
///   });
/// }
/// ```
abstract final class EnvironmentCapture {
  /// Runs [body] with Dart `print` output and native `stdout`/`stderr` writes
  /// captured into [destination].
  ///
  /// [printSeverity] and [stdoutSeverity] default to [Level.info];
  /// [stderrSeverity] defaults to [Level.warning]. With `tee: false` (the
  /// default), captured output is redirected and suppressed from the parent
  /// print delegate and parent streams. With `tee: true`, output is converted
  /// first and then forwarded to the parent print delegate or parent stream.
  ///
  /// [onError] observes conversion and destination failures, which are never
  /// rethrown through foreign writes. Returns the value returned by [body],
  /// including a [Future] for asynchronous bodies. The helper does not flush or
  /// close [destination] and never closes or mutates the real process streams.
  static T run<T>(
    Logger destination,
    T Function() body, {
    Level printSeverity = Level.info,
    Level stdoutSeverity = Level.info,
    Level stderrSeverity = Level.warning,
    bool tee = false,
    CaptureErrorHandler? onError,
  }) {
    final guard = captureGuardFor(Zone.current);
    final parentStdout = stdout;
    final parentStderr = stderr;
    final capturedStdout = _CaptureStdout(
      parent: parentStdout,
      destination: destination,
      severity: stdoutSeverity,
      source: 'stdout',
      tee: tee,
      onError: onError,
      guard: guard,
    );
    final capturedStderr = _CaptureStdout(
      parent: parentStderr,
      destination: destination,
      severity: stderrSeverity,
      source: 'stderr',
      tee: tee,
      onError: onError,
      guard: guard,
    );
    return _runWithCapture(
      guard: guard,
      stdoutStream: capturedStdout,
      stderrStream: capturedStderr,
      body: body,
      printZoneSpecification: printCaptureZoneSpecification(
        destination: destination,
        severity: printSeverity,
        tee: tee,
        onError: onError,
        guard: guard,
      ),
    );
  }
}

/// Runs [body] with zoned stdio capture and an optional zone print hook.
///
/// The recursion guard lives in the enclosing zone so nested print and stdio
/// capture scopes reuse the same guard instance. `IOOverrides.runZoned` is used
/// instead of a custom [IOOverrides] subclass so other `dart:io` planes keep
/// any outer overrides.
T _runWithCapture<T>({
  required CaptureRecursionGuard guard,
  required Stdout stdoutStream,
  required Stdout stderrStream,
  required T Function() body,
  ZoneSpecification? printZoneSpecification,
}) {
  return runZoned(
    () => IOOverrides.runZoned(
      () => printZoneSpecification == null
          ? body()
          : runZoned(body, zoneSpecification: printZoneSpecification),
      stdout: () => stdoutStream,
      stderr: () => stderrStream,
    ),
    zoneValues: {captureRecursionGuardKey: guard},
  );
}

/// Per-stream capture state shared by the blocking fake stream and its
/// non-blocking capture view.
///
/// Conversion happens synchronously at the foreign write boundary. Decoding is
/// incremental per stream, and every capture emission and forwarding step is
/// contained so failures never propagate back through foreign writes.
final class _CaptureStreamCore {
  _CaptureStreamCore({
    required this.destination,
    required this.severity,
    required this.source,
    required this.tee,
    required this.onError,
    required this.guard,
    required this.parent,
  });

  final Logger destination;
  final Level severity;
  final String source;
  final bool tee;
  final CaptureErrorHandler? onError;
  final CaptureRecursionGuard guard;
  final Stdout parent;

  final _DecodedTextCollector _collector = _DecodedTextCollector();
  Encoding? _decoderEncoding;
  Sink<List<int>>? _chunkedDecoder;
  Converter<List<int>, String>? _plainDecoder;

  /// Discards incremental decoder state, including any pending partial
  /// multibyte sequence, without emitting replacement output.
  void resetDecoder() {
    _chunkedDecoder = null;
    _plainDecoder = null;
    _decoderEncoding = null;
    _collector.clear();
  }

  /// Converts one non-empty byte chunk into captured content.
  ///
  /// [writelnTerminator] identifies the line terminator supplied by a
  /// `writeln`-like call so only that terminator is removed from the message.
  void handleChunk(
    List<int> bytes,
    Encoding encoding, {
    String? writelnTerminator,
  }) {
    if (bytes.isEmpty) return;
    if (guard.isActive) {
      // Recursion-protected output bypasses capture and is forwarded onward.
      _forward(bytes);
      return;
    }
    String? text;
    try {
      text = _decode(bytes, encoding);
    } catch (error, stackTrace) {
      _reportFailure(error, stackTrace);
    }
    if (text != null) {
      final isWriteln = writelnTerminator != null;
      var message = text;
      if (writelnTerminator != null && message.endsWith(writelnTerminator)) {
        message = message.substring(
          0,
          message.length - writelnTerminator.length,
        );
      }
      if (isWriteln || message.isNotEmpty) {
        _emit(message);
      }
    }
    if (tee) {
      _forward(bytes);
    }
  }

  /// Finalizes incremental decoder state at the fake stream close boundary.
  ///
  /// An incomplete trailing sequence uses normal replacement behavior and is
  /// captured when it produces content.
  void flushDecoder() {
    final chunked = _chunkedDecoder;
    _chunkedDecoder = null;
    _plainDecoder = null;
    _decoderEncoding = null;
    if (chunked == null) {
      _collector.clear();
      return;
    }
    try {
      chunked.close();
    } catch (error, stackTrace) {
      _collector.clear();
      _reportFailure(error, stackTrace);
      return;
    }
    final tail = _collector.take();
    if (tail.isEmpty || guard.isActive) return;
    _emit(tail);
  }

  String _decode(List<int> bytes, Encoding encoding) {
    if (!identical(encoding, _decoderEncoding)) {
      resetDecoder();
      _decoderEncoding = encoding;
      final decoder = _replacementDecoder(encoding);
      try {
        _chunkedDecoder = decoder.startChunkedConversion(_collector);
      } on UnsupportedError {
        _chunkedDecoder = null;
        _plainDecoder = decoder;
      }
    }
    final chunked = _chunkedDecoder;
    if (chunked != null) {
      chunked.add(bytes);
      return _collector.take();
    }
    return _plainDecoder!.convert(bytes);
  }

  /// Selects a decoder that uses normal replacement behavior for malformed
  /// input where the encoding supports it.
  Converter<List<int>, String> _replacementDecoder(Encoding encoding) {
    if (encoding is Utf8Codec) {
      return const Utf8Decoder(allowMalformed: true);
    }
    if (encoding is AsciiCodec) {
      return const AsciiDecoder(allowInvalid: true);
    }
    if (encoding is SystemEncoding) {
      return Platform.isWindows
          ? encoding.decoder
          : const Utf8Decoder(allowMalformed: true);
    }
    return encoding.decoder;
  }

  void _emit(String message) {
    guard.guard(() {
      try {
        destination.log(severity, message, attrs: captureSourceAttrs(source));
      } catch (error, stackTrace) {
        reportCaptureFailure(onError, error, stackTrace);
      }
    });
  }

  void _forward(List<int> bytes) {
    try {
      parent.add(bytes);
    } catch (error, stackTrace) {
      _reportFailure(error, stackTrace);
    }
  }

  void _reportFailure(Object error, StackTrace stackTrace) {
    // While the guard is already active, reporting a forwarding failure through
    // the capture path could recurse into the same failing write. Contain it.
    if (guard.isActive) return;
    guard.guard(() => reportCaptureFailure(onError, error, stackTrace));
  }
}

final class _DecodedTextCollector implements Sink<String> {
  final StringBuffer _buffer = StringBuffer();

  @override
  void add(String data) {
    if (data.isNotEmpty) _buffer.write(data);
  }

  @override
  void close() {}

  String take() {
    final text = _buffer.toString();
    _buffer.clear();
    return text;
  }

  void clear() => _buffer.clear();
}

/// Shared fake-sink state for the blocking stdout/stderr wrapper and its
/// non-blocking capture view.
///
/// `flush`, `close`, and `done` are local to the fake wrapper: they never
/// close, flush, or mutate the real process streams.
abstract base class _CaptureSinkBase implements IOSink {
  _CaptureSinkBase({required this.core});

  final _CaptureStreamCore core;
  Encoding _encoding = utf8;
  bool _closed = false;
  bool _bound = false;
  bool _hasError = false;
  final Completer<void> _doneCompleter = Completer<void>();

  @override
  Encoding get encoding => _encoding;

  @override
  set encoding(Encoding encoding) {
    _encoding = encoding;
    core.resetDecoder();
  }

  /// Checks the local sink lifecycle, matching the `IOSink` contract.
  ///
  /// Returns `false` when a previous error made the sink discard writes.
  bool _checkWritable() {
    if (_bound) throw StateError('StreamSink is bound to a stream');
    if (_closed) throw StateError('StreamSink is closed');
    return !_hasError;
  }

  /// Encodes [string] with the current encoding and captures the resulting
  /// bytes. Encoding failures behave like a real `IOSink` write.
  void _writeString(String string, {String? writelnTerminator}) {
    final bytes = _encoding.encode(string);
    if (!_checkWritable()) return;
    if (bytes.isEmpty) return;
    core.handleChunk(bytes, _encoding, writelnTerminator: writelnTerminator);
  }

  @override
  void add(List<int> data) {
    if (!_checkWritable()) return;
    if (data.isEmpty) return;
    core.handleChunk(data, _encoding);
  }

  @override
  void write(Object? object) {
    final string = '$object';
    if (string.isEmpty) return;
    _writeString(string);
  }

  @override
  void writeln([Object? object = '']) {
    _writeString('$object\n', writelnTerminator: '\n');
  }

  @override
  void writeAll(Iterable objects, [String separator = '']) {
    final iterator = objects.iterator;
    if (!iterator.moveNext()) return;
    final buffer = StringBuffer()..write(iterator.current);
    while (iterator.moveNext()) {
      buffer.write(separator);
      buffer.write(iterator.current);
    }
    final string = buffer.toString();
    if (string.isEmpty) return;
    _writeString(string);
  }

  @override
  void writeCharCode(int charCode) {
    write(String.fromCharCode(charCode));
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {
    if (!_checkWritable()) return;
    _hasError = true;
    if (!_doneCompleter.isCompleted) {
      _doneCompleter.completeError(error, stackTrace);
    }
  }

  @override
  Future addStream(Stream<List<int>> stream) {
    if (_bound) throw StateError('StreamSink is already bound to a stream');
    if (_hasError) return done;
    if (_closed) throw StateError('StreamSink is closed');
    _bound = true;
    final completer = Completer<void>();
    try {
      stream.listen(
        (data) {
          core.handleChunk(data, _encoding);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
        },
        onDone: () {
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
        cancelOnError: true,
      );
    } catch (_) {
      _bound = false;
      rethrow;
    }
    return completer.future.whenComplete(() {
      _bound = false;
    });
  }

  @override
  Future flush() {
    if (_bound) throw StateError('StreamSink is bound to a stream');
    return Future<void>.value();
  }

  @override
  Future close() {
    if (_bound) throw StateError('StreamSink is bound to a stream');
    if (!_closed) {
      _closed = true;
      core.flushDecoder();
      if (!_doneCompleter.isCompleted) {
        _doneCompleter.complete();
      }
    }
    return done;
  }

  @override
  Future<void> get done => _doneCompleter.future;
}

/// Fake `Stdout` that captures writes for one standard stream.
///
/// Capability getters delegate to [parent]. Encoding and line-terminator state
/// behave like the real `Stdout`, and line-terminator translation mirrors the
/// standard sink implementation.
final class _CaptureStdout extends _CaptureSinkBase implements Stdout {
  _CaptureStdout({
    required this.parent,
    required Logger destination,
    required Level severity,
    required String source,
    required bool tee,
    required CaptureErrorHandler? onError,
    required CaptureRecursionGuard guard,
  }) : super(
         core: _CaptureStreamCore(
           destination: destination,
           severity: severity,
           source: source,
           tee: tee,
           onError: onError,
           guard: guard,
           parent: parent,
         ),
       );

  static final RegExp _newLineDetector = RegExp(r'(?<!\r)\n');
  static final RegExp _newLineDetectorAfterCR = RegExp(r'(?<=[^\r])\n');

  final Stdout parent;
  bool _windowsLineTerminator = false;
  bool _lastWrittenCharIsCR = false;
  IOSink? _nonBlocking;

  @override
  bool get hasTerminal => parent.hasTerminal;

  @override
  int get terminalColumns => parent.terminalColumns;

  @override
  int get terminalLines => parent.terminalLines;

  @override
  bool get supportsAnsiEscapes => parent.supportsAnsiEscapes;

  @override
  IOSink get nonBlocking =>
      _nonBlocking ??= _CaptureNonBlockingSink(core: core);

  @override
  String get lineTerminator => _windowsLineTerminator ? '\r\n' : '\n';

  @override
  set lineTerminator(String lineTerminator) {
    if (lineTerminator == '\r\n') {
      assert(!_lastWrittenCharIsCR || _windowsLineTerminator);
      _windowsLineTerminator = true;
    } else if (lineTerminator == '\n') {
      _windowsLineTerminator = false;
      _lastWrittenCharIsCR = false;
    } else {
      throw ArgumentError.value(
        lineTerminator,
        'lineTerminator',
        r'invalid line terminator, must be one of "\n" or "\r\n"',
      );
    }
  }

  @override
  void add(List<int> data) {
    _lastWrittenCharIsCR = false;
    super.add(data);
  }

  @override
  Future addStream(Stream<List<int>> stream) {
    _lastWrittenCharIsCR = false;
    return super.addStream(stream);
  }

  @override
  void write(Object? object) {
    final string = '$object';
    if (string.isEmpty) return;
    if (!_windowsLineTerminator) {
      _writeString(string);
      return;
    }
    _writeString(_convertToWindowsLineTerminators(string));
  }

  @override
  void writeln([Object? object = '']) {
    if (!_windowsLineTerminator) {
      _writeString('$object\n', writelnTerminator: '\n');
      return;
    }
    final full = _convertToWindowsLineTerminators('$object\r\n');
    _writeString(full, writelnTerminator: '\r\n');
  }

  @override
  void writeAll(Iterable objects, [String separator = '']) {
    final iterator = objects.iterator;
    if (!iterator.moveNext()) return;
    final buffer = StringBuffer()..write(iterator.current);
    while (iterator.moveNext()) {
      buffer.write(separator);
      buffer.write(iterator.current);
    }
    final string = buffer.toString();
    if (string.isEmpty) return;
    if (!_windowsLineTerminator) {
      _writeString(string);
      return;
    }
    _writeString(_convertToWindowsLineTerminators(string));
  }

  String _convertToWindowsLineTerminators(String string) {
    assert(string.isNotEmpty);
    final pattern = _lastWrittenCharIsCR
        ? _newLineDetectorAfterCR
        : _newLineDetector;
    final result = string.replaceAll(pattern, '\r\n');
    _lastWrittenCharIsCR = result.endsWith('\r');
    return result;
  }
}

/// Non-blocking capture view over the same fake standard stream.
///
/// Like the real `Stdout.nonBlocking`, it is an [IOSink] initialized with
/// UTF-8 and does not perform line-ending conversion. Capture emission, tee
/// forwarding, and decoder state are shared with the blocking wrapper.
final class _CaptureNonBlockingSink extends _CaptureSinkBase {
  _CaptureNonBlockingSink({required super.core});
}
