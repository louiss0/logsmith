import 'dart:async';

import 'attr.dart';
import 'level.dart';
import 'logger_kind.dart';

/// An immutable log event: produced by a logger, consumed by handlers.
final class Record {
  Record({
    required this.time,
    required this.level,
    required this.message,
    Map<String, Object?> attrs = const {},
    this.name,
    this.error,
    this.stackTrace,
    required this.kind,
    this.caller,
    Zone? zone,
  }) : attrs = Map.unmodifiable(normalizeAttrs(attrs)),
       zone = zone ?? Zone.current;

  /// When the record was produced.
  final DateTime time;

  /// Severity; routes and filters by [Level.value].
  final Level level;

  /// The human-readable message.
  final String message;

  /// Normalized closed-set attribute values (unmodifiable).
  final Map<String, Object?> attrs;

  /// Logger name, e.g. `'my.service'`.
  final String? name;

  /// Associated error object, if any.
  final Object? error;

  /// Associated stack trace, if any.
  final StackTrace? stackTrace;

  /// The producing logger's rendering kind.
  final LoggerKind kind;

  /// Populated only when caller capture is enabled (opt-in, off by default).
  final String? caller;

  /// The caller's `Zone.current` at record creation.
  final Zone zone;

  /// Returns a record identical to this one except for the given fields.
  /// Attrs are normalized like the constructor's.
  Record copyWith({
    DateTime? time,
    Level? level,
    String? message,
    Map<String, Object?>? attrs,
    String? name,
    Object? error,
    StackTrace? stackTrace,
    LoggerKind? kind,
    String? caller,
    Zone? zone,
  }) => Record(
    time: time ?? this.time,
    level: level ?? this.level,
    message: message ?? this.message,
    attrs: attrs ?? this.attrs,
    name: name ?? this.name,
    error: error ?? this.error,
    stackTrace: stackTrace ?? this.stackTrace,
    kind: kind ?? this.kind,
    caller: caller ?? this.caller,
    zone: zone ?? this.zone,
  );
}
