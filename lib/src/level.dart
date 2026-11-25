/// A severity level, wrapping an [int] for ordering.
///
/// Values are compatible with Go's `log/slog` (debug -4, info 0,
/// warning 4, error 8) plus [trace] and [fatal].
///
/// [success] shares [info]'s severity (int 0) but is a distinct identity —
/// it filters like info yet renders its own badge/glyph.
// NOTE: spec spells this `abstract final class`; Dart forbids instantiating
// abstract classes, so `final class` is used — the private constructor
// already prevents external instantiation.
final class Level implements Comparable<Level> {
  static const trace = Level._(-8, 'TRACE');
  static const debug = Level._(-4, 'DEBUG');
  static const info = Level._(0, 'INFO');
  static const success = Level._(0, 'SUCCESS');
  static const warning = Level._(4, 'WARN');
  static const error = Level._(8, 'ERROR');
  static const fatal = Level._(12, 'FATAL');

  const Level._(this.value, this.name);

  /// A custom level. Routes and filters by [value] comparison.
  const factory Level.custom(int value, String name) = Level._;

  /// The ordering severity.
  final int value;

  /// The rendered label, e.g. `'WARN'`.
  final String name;

  bool operator <(Level other) => value < other.value;
  bool operator <=(Level other) => value <= other.value;
  bool operator >(Level other) => value > other.value;
  bool operator >=(Level other) => value >= other.value;

  @override
  int compareTo(Level other) => value.compareTo(other.value);

  /// Identity is (value, name): [success] != [info] despite sharing int 0.
  @override
  bool operator ==(Object other) =>
      other is Level && other.value == value && other.name == name;

  @override
  int get hashCode => Object.hash(value, name);

  @override
  String toString() => name;
}
