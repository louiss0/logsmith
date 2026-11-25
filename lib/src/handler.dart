import 'dart:io';

import 'logger_kind.dart';
import 'record.dart';
import 'stream_policy.dart';

/// Called when a sink write fails.
///
/// The default writes a fallback line to stderr; sink errors never
/// throw into app code (spec §5 failure model).
typedef SinkErrorHandler = void Function(
  Object error,
  StackTrace stackTrace,
);

/// A [StringSink] that wants the [Record] context around each write —
/// e.g. `FileSink` flushes when `record.level >= flushOn` (spec §5).
///
/// [Handler.handle] calls [afterWrite] once per record, immediately
/// after the line has been written. Errors thrown by [afterWrite] are
/// reported through the same sink-error path — they never propagate.
abstract interface class RecordAwareSink implements StringSink {
  /// Called after the formatted line for [record] has been written.
  void afterWrite(Record record);
}

/// The pluggable pipeline stage: formats a [Record] and routes it to
/// exactly one sink (spec §3). Fan-out = multiple handlers.
final class Handler {
  /// Creates a handler.
  ///
  /// [format] is the formatter seam — anything with the shape
  /// `String Function(Record)` works (e.g. `emitter.json`).
  ///
  /// [kinds] declares the logger kinds this handler supports; it must
  /// be non-empty (default: all [LoggerKind] values). A record whose
  /// [Record.kind] is not declared fails fast with an [ArgumentError].
  ///
  /// [policy] resolves the stream per record (default:
  /// `const StreamPolicy.level()` — warning+ → stderr). [sink] is the
  /// primary stream, defaulting to [stdout]. [onSinkError] observes
  /// sink failures; the default writes a fallback line to stderr.
  Handler({
    required this.format,
    Set<LoggerKind> kinds = const {
      LoggerKind.singleLine,
      LoggerKind.multiline,
      LoggerKind.boxed,
    },
    this.policy = const StreamPolicy.level(),
    StringSink? sink,
    this.onSinkError,
  })  : sink = sink ?? stdout,
        kinds = Set.unmodifiable(kinds) {
    if (this.kinds.isEmpty) {
      throw ArgumentError.value(kinds, 'kinds', 'must not be empty');
    }
  }

  /// Serializes a record to a single output string.
  final String Function(Record record) format;

  /// The logger kinds this handler accepts (unmodifiable).
  final Set<LoggerKind> kinds;

  /// The routing rule deciding which stream each record takes.
  final StreamPolicy policy;

  /// The primary stream — stdout unless configured otherwise.
  final StringSink sink;

  /// Observes sink write failures; see [SinkErrorHandler].
  final SinkErrorHandler? onSinkError;

  /// Whether [kind] is among the declared [kinds].
  bool supports(LoggerKind kind) => kinds.contains(kind);

  /// Formats [record] and writes it plus a newline to the resolved
  /// sink. Throws [ArgumentError] when [Record.kind] is not supported.
  /// Sink errors never propagate.
  void handle(Record record) {
    if (!kinds.contains(record.kind)) {
      throw ArgumentError.value(
        record.kind,
        'record.kind',
        'handler does not support this logger kind '
            '(declared: ${kinds.join(', ')})',
      );
    }
    final target = policy.resolve(record, primary: sink);
    try {
      target
        ..write(format(record))
        ..write('\n');
      if (target is RecordAwareSink) target.afterWrite(record);
    } catch (e, st) {
      _reportSinkError(e, st);
    }
  }

  void _reportSinkError(Object error, StackTrace stackTrace) {
    final hook = onSinkError;
    if (hook != null) {
      hook(error, stackTrace);
      return;
    }
    try {
      stderr.writeln('logsmith: sink write failed: $error');
    } catch (_) {
      // Nothing left to do — sink errors never throw.
    }
  }
}
