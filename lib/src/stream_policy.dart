// The private constructor bridges public-facing parameter names to
// private fields, so initializing formals cannot be used.
// ignore_for_file: prefer_initializing_formals
import 'dart:io';

import 'level.dart';
import 'record.dart';

/// Resolves the sink a [Record] should be routed to by a `Handler`.
///
/// Spec §4 — the stdout/stderr rule. The categorical default is level
/// routing: records at or above [threshold] go to the error stream
/// (stderr by default), everything below goes to the handler's primary
/// sink (stdout by default).
final class StreamPolicy {
  const StreamPolicy._({
    this.threshold = Level.warning,
    this.errorSink,
    Map<Level, StringSink>? byLevel,
    StringSink? always,
    StringSink? Function(Record record)? custom,
  }) : _byLevel = byLevel,
       _always = always,
       _custom = custom;

  /// Level routing: records with `level >= threshold` go to [errorSink]
  /// (stderr when null); the rest go to the handler's primary sink.
  const StreamPolicy.level({
    Level threshold = Level.warning,
    StringSink? errorSink,
  }) : this._(threshold: threshold, errorSink: errorSink);

  /// Routes every record to [sink], ignoring level.
  StreamPolicy.always(StringSink sink) : this._(always: sink);

  /// Arbitrary per-level routing. Unmapped levels fall back to the
  /// threshold rule ([threshold] / [errorSink]); custom [Level]s
  /// compare by [Level.value].
  StreamPolicy.byLevel(
    Map<Level, StringSink> sinks, {
    Level threshold = Level.warning,
    StringSink? errorSink,
  }) : this._(
         threshold: threshold,
         errorSink: errorSink,
         byLevel: Map.unmodifiable(sinks),
       );

  /// Escape hatch: [resolve] picks the sink per record. Returning null
  /// falls back to the threshold rule.
  const StreamPolicy.custom(
    StringSink? Function(Record record) resolve, {
    Level threshold = Level.warning,
    StringSink? errorSink,
  }) : this._(threshold: threshold, errorSink: errorSink, custom: resolve);

  /// Threshold for the level-routing fallback rule.
  final Level threshold;

  /// Stream for records at or above [threshold]; [stderr] when null.
  final StringSink? errorSink;

  final Map<Level, StringSink>? _byLevel;
  final StringSink? _always;
  final StringSink? Function(Record record)? _custom;

  /// Every sink explicitly declared by this policy ([errorSink],
  /// `always`, `byLevel` values) — not the default stderr/primary
  /// fallbacks and not custom-resolved sinks. Lets `AsyncHandler.close`
  /// find sinks worth flushing (spec §5).
  Iterable<StringSink> get declaredSinks => {
    ?errorSink,
    ?_always,
    ...?_byLevel?.values,
  };

  /// Resolves the sink for [record]. [primary] is the handler's
  /// configured sink (stdout by default).
  StringSink resolve(Record record, {required StringSink primary}) {
    final error = errorSink ?? stderr;
    StringSink thresholdRule() => record.level >= threshold ? error : primary;

    if (_always != null) return _always;
    if (_byLevel != null) return _byLevel[record.level] ?? thresholdRule();
    if (_custom != null) return _custom(record) ?? thresholdRule();
    return thresholdRule();
  }
}
