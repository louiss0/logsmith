import '../level.dart';

/// The shared v2 logging interface.
///
/// Implementations control inheritance by declaring this class `base`:
/// external subclasses must themselves be `base`, `final`, or `sealed`.
abstract base class Logger {
  /// Creates a logger base with an optional name.
  const Logger({this.name});

  /// The logger name stamped onto records produced by implementations.
  final String? name;

  /// Accepts [message] at [level].
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  });

  /// Returns an immutable derived logger carrying additional persistent attrs.
  Logger withAttrs(Map<String, Object?> attrs);
}

/// Level convenience methods for every [Logger].
extension LoggerLevels on Logger {
  /// Logs at [Level.trace].
  void trace(
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    Level.trace,
    message,
    attrs: attrs,
    error: error,
    stackTrace: stackTrace,
  );

  /// Logs at [Level.debug].
  void debug(
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    Level.debug,
    message,
    attrs: attrs,
    error: error,
    stackTrace: stackTrace,
  );

  /// Logs at [Level.info].
  void info(
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    Level.info,
    message,
    attrs: attrs,
    error: error,
    stackTrace: stackTrace,
  );

  /// Logs at [Level.success].
  void success(
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    Level.success,
    message,
    attrs: attrs,
    error: error,
    stackTrace: stackTrace,
  );

  /// Logs at [Level.warning].
  void warning(
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    Level.warning,
    message,
    attrs: attrs,
    error: error,
    stackTrace: stackTrace,
  );

  /// Logs at [Level.error].
  void error(
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    Level.error,
    message,
    attrs: attrs,
    error: error,
    stackTrace: stackTrace,
  );

  /// Logs at [Level.fatal].
  void fatal(
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    Level.fatal,
    message,
    attrs: attrs,
    error: error,
    stackTrace: stackTrace,
  );
}
