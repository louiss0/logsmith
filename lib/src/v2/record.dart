import '../attr.dart';
import '../isolate_identity.dart';
import '../level.dart';

const _unset = Object();

/// An immutable structured v2 log event.
///
/// A record is the complete data model passed through loggers, serializers,
/// and callback output. Zone attrs are resolved before construction; the
/// originating `Zone` is transient logging context and is not retained as
/// event data.
final class Record {
  /// Creates an immutable structured log event.
  ///
  /// [attrs] are validated, recursively normalized, and snapshotted. Values
  /// outside the closed serializable set cause [ArgumentError]. Explicit nulls
  /// are retained as structured values.
  Record({
    required this.time,
    required this.level,
    required this.message,
    Map<String, Object?> attrs = const {},
    this.name,
    this.error,
    this.stackTrace,
    this.caller,
    this.isolate,
  }) : attrs = Map.unmodifiable(normalizeAttrs(attrs));

  /// When the record was produced.
  final DateTime time;

  /// Severity; routes and filters by [Level.value].
  final Level level;

  /// The human-readable message.
  final String message;

  /// Normalized closed-set attribute values as an unmodifiable map.
  ///
  /// Nested maps and iterables are recursively snapshotted. Explicit nulls are
  /// retained as structured data and are distinct from absent keys.
  final Map<String, Object?> attrs;

  /// Logger name, e.g. `'billing'`.
  final String? name;

  /// Associated error object, if any.
  final Object? error;

  /// Associated stack trace, if any.
  final StackTrace? stackTrace;

  /// Populated only when caller capture is enabled.
  final String? caller;

  /// Producing isolate identity, populated only when isolate capture is enabled.
  final IsolateIdentity? isolate;

  /// Returns a record identical to this one except for the given fields.
  ///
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
    Object? caller = _unset,
    Object? isolate = _unset,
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
    caller: identical(caller, _unset) ? this.caller : caller as String?,
    isolate: identical(isolate, _unset)
        ? this.isolate
        : isolate as IsolateIdentity?,
  );
}
