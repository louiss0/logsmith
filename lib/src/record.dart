import 'dart:async';

import 'attr.dart';
import 'isolate_identity.dart';
import 'level.dart';
import 'logger_kind.dart';

const _unset = Object();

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
    this.isolate,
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

  /// Producing isolate identity, populated only when isolate capture is
  /// enabled (opt-in, off by default).
  final IsolateIdentity? isolate;

  /// The caller's `Zone.current` at record creation.
  final Zone zone;

  /// Returns a record identical to this one except for the given fields.
  /// Attrs are normalized like the constructor's. Nullable metadata uses a
  /// sentinel internally, so passing `null` explicitly clears that field.
  Record copyWith({
    DateTime? time,
    Level? level,
    String? message,
    Map<String, Object?>? attrs,
    Object? name = _unset,
    Object? error = _unset,
    Object? stackTrace = _unset,
    LoggerKind? kind,
    Object? caller = _unset,
    Object? isolate = _unset,
    Zone? zone,
  }) => Record(
    time: time ?? this.time,
    level: level ?? this.level,
    message: message ?? this.message,
    attrs: attrs ?? this.attrs,
    name: identical(name, _unset) ? this.name : name as String?,
    error: identical(error, _unset) ? this.error : error,
    stackTrace: identical(stackTrace, _unset)
        ? this.stackTrace
        : stackTrace as StackTrace?,
    kind: kind ?? this.kind,
    caller: identical(caller, _unset) ? this.caller : caller as String?,
    isolate: identical(isolate, _unset)
        ? this.isolate
        : isolate as IsolateIdentity?,
    zone: zone ?? this.zone,
  );
}
