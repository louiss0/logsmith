import 'dart:io';

import 'level.dart';
import 'logger_kind.dart';
import 'record.dart';

/// The stdout/stderr routing rule held by a [Handler].
///
/// **Shim note (ticket 02):** only the categorical default [StreamPolicy.level]
/// is implemented. `always`, `byLevel`, and `custom` are ticket 03's job; this
/// type is intentionally not `sealed` so they can be added. Reconcile with
/// ticket 03's `StreamPolicy` at merge.
abstract final class StreamPolicy {
  /// Warning-and-above records route to [stderr]; below to [stdout].
  /// Unmapped/custom levels compare by [Level.value].
  const factory StreamPolicy.level({Level threshold}) = _LevelStreamPolicy;

  /// Resolves [record] to exactly one sink.
  StringSink resolve(Record record);
}

final class _LevelStreamPolicy implements StreamPolicy {
  const _LevelStreamPolicy({this.threshold = Level.warning});

  final Level threshold;

  @override
  StringSink resolve(Record record) =>
      record.level >= threshold ? stderr : stdout;
}

/// The pluggable pipeline stage: formats a [Record] and routes it to a sink.
///
/// **Shim note (ticket 02):** minimal seam matching spec §3's shape —
/// `format` is `String Function(Record)`, `kinds` declares supported logger
/// kinds, `policy` resolves the stream (defaults to the categorical
/// [StreamPolicy.level]), `sink` is the fallback target when no policy is
/// given. Failure-model hooks (`onSinkError`) and the remaining policies are
/// ticket 03's job; reconcile at merge.
final class Handler {
  Handler({
    required this.format,
    Set<LoggerKind>? kinds,
    this.policy,
    StringSink? sink,
  }) : kinds =
           kinds ??
           const {
             LoggerKind.singleLine,
             LoggerKind.multiline,
             LoggerKind.boxed,
           },
       sink = sink ?? stdout;

  /// The formatter seam — any `String Function(Record)` works.
  final String Function(Record) format;

  /// Declared supported logger kinds (default: all).
  final Set<LoggerKind> kinds;

  /// The stream-routing rule; when null, [sink] is used.
  final StreamPolicy? policy;

  /// The fallback stream when [policy] is null.
  final StringSink sink;

  /// Formats [record] and writes one line to the resolved stream.
  void handle(Record record) {
    final target = policy?.resolve(record) ?? sink;
    target.writeln(format(record));
  }
}
