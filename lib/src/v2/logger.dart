import '../level.dart';

/// The shared logging interface for application code.
///
/// A logger accepts structured events and owns how those events are rendered,
/// routed, and delivered. Application code should normally depend on this
/// interface rather than on a concrete destination, then choose a
/// `TerminalLogger`, `MachineLogger`, `FileLogger`, or adapter at composition
/// time.
///
/// Built-in implementations validate attrs at the call boundary. Values may
/// be strings, numbers, booleans, dates, durations, URIs, null, or nested maps
/// and iterables of those values. Attrs are snapshotted before delivery, so
/// later mutation of the original map does not change the event.
///
/// ```dart
/// import 'package:logsmith/logsmith.dart';
///
/// void main() {
///   final log = TerminalLogger.singleLine(name: 'checkout');
///   log.info('request started', attrs: {'request_id': 'req-42'});
///
///   final request = log.withAttrs({'request_id': 'req-42'});
///   request.success(
///     'order accepted',
///     attrs: {'order_id': 'ord-7341', 'total': 42.50},
///   );
/// }
/// ```
///
/// Implementations control inheritance by declaring this class `base`:
/// external subclasses must themselves be `base`, `final`, or `sealed`.
abstract base class Logger {
  /// Creates a logger base with an optional name.
  const Logger({this.name});

  /// The logger name stamped onto records produced by implementations.
  ///
  /// Names are optional grouping metadata such as `'billing'` or
  /// `'checkout'`; they are not hierarchical configuration paths.
  final String? name;

  /// Accepts [message] at [level].
  ///
  /// Call-site [attrs] take precedence over persistent attrs with the same
  /// key. When both sides of a collision are maps they merge recursively;
  /// scalar values, explicit nulls, and mixed map/non-map collisions replace
  /// the earlier value. Explicit null remains distinct from absence. When an
  /// [error] is supplied without a [stackTrace], built-in implementations
  /// capture the current stack trace. Output implementations are expected to
  /// contain ordinary output failures rather than throwing them back into
  /// application code unless the API explicitly documents otherwise.
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  });

  /// Returns an immutable derived logger carrying additional persistent attrs.
  ///
  /// The original logger is not mutated. Values in [attrs] take precedence
  /// over earlier persistent attrs with the same key, and later call-site
  /// attrs take precedence over both. Colliding maps merge recursively while
  /// scalars, explicit nulls, and mixed map/non-map collisions replace the
  /// earlier value. Implementations return their own runtime type where
  /// practical.
  Logger withAttrs(Map<String, Object?> attrs);
}

/// Level convenience methods for every [Logger].
///
/// These methods only choose the level and forward to [Logger.log]; they do
/// not add filtering, buffering, or delivery behavior.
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
