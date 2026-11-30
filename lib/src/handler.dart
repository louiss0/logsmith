import 'dart:io';

import 'color.dart';
import 'logger_kind.dart';
import 'record.dart';
import 'stream_policy.dart';

/// Called when a sink write fails.
///
/// The default writes a fallback line to stderr; sink errors never
/// throw into app code (spec §5 failure model).
typedef SinkErrorHandler = void Function(Object error, StackTrace stackTrace);

/// The single sink-error reporting path shared by [Handler] and the
/// sinks in `sinks.dart` (spec §5 failure model: sink errors never
/// throw into app code). Reports through [onSinkError] when given,
/// else writes a fallback line to stderr.
///
/// Internal to the package — not part of the stable API surface.
void reportSinkError(
  SinkErrorHandler? onSinkError,
  Object error,
  StackTrace stackTrace,
) {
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
  /// `String Function(Record)` works (e.g. `emitter.json`). A tear-off
  /// erases the originating encoder's identity, so a handler cannot
  /// introspect which kinds the bound formatter supports — the
  /// authoritative kind/format check is therefore the `Logger`
  /// constructor's validation of [kinds] against the logger's kind
  /// (spec §3 "kind/format mismatch fails fast at wiring").
  ///
  /// [kinds] declares the logger kinds this handler supports; it must
  /// be non-empty (default: all [LoggerKind] values). A record whose
  /// [Record.kind] is not declared fails fast with an [ArgumentError].
  ///
  /// [zoneAttrs] maps attr names to zone keys (spec §2 opt-in zone
  /// reading): before formatting, [handle] reads each key from
  /// `record.zone` (the zone captured at record creation, following
  /// the `LogRecord.zone` precedent) and merges the resolved values
  /// into the record's attrs at the lowest precedence — record attrs
  /// win over zone-sourced attrs. Absent zone keys contribute nothing.
  /// This is the handler-side counterpart of `Logger.zoneAttrs`, which
  /// stamps zone attrs at record creation; both may be used together.
  ///
  /// [policy] resolves the stream per record (default:
  /// `const StreamPolicy.level()` — warning+ → stderr). [sink] is the
  /// primary stream, defaulting to [stdout]. [onSinkError] observes
  /// sink failures; the default writes a fallback line to stderr.
  Handler({
    required this.format,
    Set<LoggerKind> kinds = LoggerKinds.all,
    this.policy = const StreamPolicy.level(),
    StringSink? sink,
    this.onSinkError,
    Map<String, Object?> zoneAttrs = const {},
    this.colorPolicy,
    Map<String, String>? colorEnvironment,
    Iterable<String> machineConsumerEnvironmentKeys = const [],
  }) : sink = sink ?? stdout,
       kinds = Set.unmodifiable(kinds),
       colorEnvironment = colorEnvironment == null
           ? null
           : Map.unmodifiable(colorEnvironment),
       machineConsumerEnvironmentKeys = List.unmodifiable(
         machineConsumerEnvironmentKeys,
       ),
       _zoneAttrs = Map.unmodifiable(zoneAttrs) {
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

  /// Explicit color policy overriding target detection for every sink.
  final ColorPolicy? colorPolicy;

  /// Environment used when detecting [ColorPolicy] for a target.
  final Map<String, String>? colorEnvironment;

  /// Additional environment variables treated as machine-consumer markers.
  final List<String> machineConsumerEnvironmentKeys;

  /// Observes sink write failures; see [SinkErrorHandler].
  final SinkErrorHandler? onSinkError;

  /// Attr name → zone key, read from `record.zone` before formatting.
  final Map<String, Object?> _zoneAttrs;

  /// Whether [kind] is among the declared [kinds].
  bool supports(LoggerKind kind) => kinds.contains(kind);

  /// Every sink this handler may route to: the primary [sink] plus any
  /// sinks declared by [policy]. Used by `AsyncHandler.close` to flush
  /// and close inner sinks on shutdown (spec §5).
  Set<StringSink> get sinks => {sink, ...policy.declaredSinks};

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
    final effective = _mergeZoneAttrs(record);
    final target = policy.resolve(effective, primary: sink);
    try {
      final sinkColorPolicy = target is AnsiSink ? target.policy : null;
      final effectiveColorPolicy =
          ColorPolicy.zoneOverride ??
          colorPolicy ??
          sinkColorPolicy ??
          ColorPolicy.detectForSink(
            target,
            environment: colorEnvironment,
            machineConsumerEnvironmentKeys: machineConsumerEnvironmentKeys,
          );
      final formatted = ColorPolicy.run(
        effectiveColorPolicy,
        () => format(effective),
      );
      target
        ..write(
          effectiveColorPolicy.enabled
              ? formatted
              : stripAnsiStyling(formatted),
        )
        ..write('\n');
      if (target is RecordAwareSink) target.afterWrite(effective);
    } catch (e, st) {
      reportSinkError(onSinkError, e, st);
    }
  }

  /// Merges [zoneAttrs]-mapped values from `record.zone` into the
  /// record's attrs, at the lowest precedence (record attrs win).
  Record _mergeZoneAttrs(Record record) {
    if (_zoneAttrs.isEmpty) return record;
    final zone = record.zone;
    final merged = <String, Object?>{
      for (final MapEntry(:key, :value) in _zoneAttrs.entries)
        if (zone[value] != null) key: zone[value],
      ...record.attrs,
    };
    return merged.length == record.attrs.length
        ? record
        : record.copyWith(attrs: merged);
  }
}
