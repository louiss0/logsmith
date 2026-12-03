// NOTE: spec spells this `abstract final class`; Dart forbids instantiating
// abstract classes, so `final class` is used — the private constructor
// already prevents external instantiation.
/// A severity level, wrapping an [int] for ordering.
///
/// Values are compatible with Go's `log/slog` (debug -4, info 0,
/// warning 4, error 8) plus [trace] and [fatal]. Lower numeric values are
/// less severe; custom levels participate in the same ordering.
///
/// [success] shares [info]'s severity (int 0) but is a distinct identity —
/// it filters like info yet renders its own badge/glyph.
final class Level implements Comparable<Level> {
  /// Detailed diagnostic tracing, less severe than [debug].
  static const trace = Level._(-8, 'TRACE');

  /// Development-time diagnostic detail, less severe than [info].
  static const debug = Level._(-4, 'DEBUG');

  /// Normal informational progress.
  static const info = Level._(0, 'INFO');

  /// Successful completion of a meaningful operation.
  ///
  /// This level has the same numeric severity as [info] but remains a
  /// distinct identity so renderers can present it differently.
  static const success = Level._(0, 'SUCCESS');

  /// A recoverable condition that deserves attention.
  static const warning = Level._(4, 'WARN');

  /// An operation failure or other error condition.
  static const error = Level._(8, 'ERROR');

  /// The most severe built-in level, intended for unrecoverable failures.
  static const fatal = Level._(12, 'FATAL');

  const Level._(this.value, this.name);

  /// Creates a custom level that routes and filters by numeric [value].
  ///
  /// Use an uppercase, stable [name] when the level may appear in machine
  /// output. Custom levels are equal only when both their values and names
  /// are equal.
  const factory Level.custom(int value, String name) = Level._;

  /// The numeric ordering severity.
  final int value;

  /// The rendered label, e.g. `'WARN'`.
  final String name;

  /// Whether this severity is numerically lower than [other].
  bool operator <(Level other) => value < other.value;

  /// Whether this severity is numerically lower than or equal to [other].
  bool operator <=(Level other) => value <= other.value;

  /// Whether this severity is numerically higher than [other].
  bool operator >(Level other) => value > other.value;

  /// Whether this severity is numerically higher than or equal to [other].
  bool operator >=(Level other) => value >= other.value;

  /// Compares numeric severity for sorting.
  @override
  int compareTo(Level other) => value.compareTo(other.value);

  /// Identity is (value, name): [success] != [info] despite sharing int 0.
  @override
  bool operator ==(Object other) =>
      other is Level && other.value == value && other.name == name;

  /// Hash code consistent with level equality.
  @override
  int get hashCode => Object.hash(value, name);

  /// Returns [name], the stable human- and machine-readable label.
  @override
  String toString() => name;
}
