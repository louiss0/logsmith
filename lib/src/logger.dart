import 'dart:async';

import 'attr.dart';
import 'handler.dart';
import 'emitter.dart';
import 'isolate_identity.dart';
import 'stream_policy.dart';
import 'level.dart';
import 'logger_kind.dart';
import 'record.dart';

/// The call-site object that creates [Record]s and dispatches them to
/// [Handler]s. The rendering kind is chosen at construction via the named
/// constructors [Logger.singleLine], [Logger.multiline], and [Logger.boxed].
final class Logger {
  /// A logger whose records render on exactly one line (newlines escaped).
  Logger.singleLine({
    String? name,
    List<Handler> handlers = const [],
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  }) : this._(
         LoggerKind.singleLine,
         name,
         handlers,
         captureCaller,
         captureIsolate,
         zoneAttrs,
         const {},
       );

  /// A logger whose records render as `  │ `-indented blocks.
  Logger.multiline({
    String? name,
    List<Handler> handlers = const [],
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  }) : this._(
         LoggerKind.multiline,
         name,
         handlers,
         captureCaller,
         captureIsolate,
         zoneAttrs,
         const {},
       );

  /// A logger whose records render inside a border frame with a heading
  /// (level badge + logger name + timestamp).
  Logger.boxed({
    String? name,
    List<Handler> handlers = const [],
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  }) : this._(
         LoggerKind.boxed,
         name,
         handlers,
         captureCaller,
         captureIsolate,
         zoneAttrs,
         const {},
       );

  Logger._(
    this._kind,
    this.name,
    List<Handler> handlers,
    this.captureCaller,
    this.captureIsolate,
    Map<String, Object?> zoneAttrs,
    this._attrs,
  ) : _handlers = List.unmodifiable(handlers),
      _zoneAttrs = Map.unmodifiable(zoneAttrs) {
    // Spec §3 — a kind/format mismatch fails fast at wiring, not on the
    // first emitted record.
    for (final handler in _handlers) {
      if (!handler.supports(_kind)) {
        throw ArgumentError.value(
          _kind,
          'handlers',
          'handler does not support this logger kind '
              '(declared: ${handler.kinds.join(', ')})',
        );
      }
    }
  }

  /// The rendering kind chosen at construction.
  LoggerKind get kind => _kind;

  /// Logger name stamped onto each record, e.g. `'billing'`.
  final String? name;

  /// Whether call-site frames are captured into [Record.caller].
  /// Opt-in; off by default.
  final bool captureCaller;

  /// Whether producing isolate identity is captured into [Record.isolate].
  /// Opt-in; off by default.
  final bool captureIsolate;

  /// The handlers each record fans out to.
  List<Handler> get handlers => _handlers;

  final LoggerKind _kind;
  final List<Handler> _handlers;

  /// Attr name → zone key. Populated attrs are read lazily from
  /// `Zone.current` at record creation (opt-in zone reading).
  final Map<String, Object?> _zoneAttrs;

  /// Persistent attrs carried by this logger (see [withAttrs]).
  final Map<String, Object?> _attrs;

  /// Returns a Logger that merges [attrs] into every record it produces.
  /// Call-site attrs and later [withAttrs] calls take precedence.
  Logger withAttrs(Map<String, Object?> attrs) => Logger._(
    _kind,
    name,
    _handlers,
    captureCaller,
    captureIsolate,
    _zoneAttrs,
    {..._attrs, ...normalizeAttrs(attrs)},
  );

  /// Records [message] at [level] and fans out to every handler.
  ///
  /// Attr precedence (low → high): zone attrs, persistent [withAttrs],
  /// call-site [attrs].
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    final zone = Zone.current;
    final record = Record(
      time: DateTime.now(),
      level: level,
      message: message,
      attrs: {..._readZoneAttrs(zone), ..._attrs, ...attrs},
      name: name,
      error: error,
      stackTrace: stackTrace,
      kind: _kind,
      caller: captureCaller ? _captureCaller() : null,
      isolate: captureIsolate ? IsolateIdentity.capture() : null,
      zone: zone,
    );
    for (final handler in _handlers) {
      handler.handle(record);
    }
  }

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

  Map<String, Object?> _readZoneAttrs(Zone zone) => {
    for (final MapEntry(:key, :value) in _zoneAttrs.entries)
      if (zone[value] != null) key: zone[value],
  };

  /// Walks the current stack to the first frame outside logsmith itself.
  /// Called only when [captureCaller] is enabled.
  static String? _captureCaller() {
    // First `uri:line:col` in each VM frame; `[\w:./\\-]` excludes the
    // wrapping paren. `package:logsmith/src/` is this library's internals —
    // note it also matches `test/` inside this package, which is why only
    // `src/` is filtered.
    final frame = RegExp(r'([\w:.\/\\-]+):(\d+):(\d+)');
    for (final line in StackTrace.current.toString().split('\n')) {
      final match = frame.firstMatch(line);
      if (match == null) continue;
      final uri = match.group(1)!;
      if (uri.contains('package:logsmith/src/')) continue;
      if (uri.contains('dart:')) continue;
      return '$uri:${match.group(2)}:${match.group(3)}';
    }
    return null;
  }
}

/// Default themed terminal format, shared with the public emitter facade.
String _defaultFormat(Record record) => const Emitter().text(record);

/// The logger behind the top-level [info]/[warning]/… convenience functions.
/// Swappable — assign your own configured [Logger].
Logger defaultLogger = Logger.singleLine(
  handlers: [
    Handler(format: _defaultFormat, policy: const StreamPolicy.level()),
  ],
);

/// Logs at [Level.trace] through [defaultLogger].
void trace(
  String message, {
  Map<String, Object?> attrs = const {},
  Object? error,
  StackTrace? stackTrace,
}) => defaultLogger.trace(
  message,
  attrs: attrs,
  error: error,
  stackTrace: stackTrace,
);

/// Logs at [Level.debug] through [defaultLogger].
void debug(
  String message, {
  Map<String, Object?> attrs = const {},
  Object? error,
  StackTrace? stackTrace,
}) => defaultLogger.debug(
  message,
  attrs: attrs,
  error: error,
  stackTrace: stackTrace,
);

/// Logs at [Level.info] through [defaultLogger].
void info(
  String message, {
  Map<String, Object?> attrs = const {},
  Object? error,
  StackTrace? stackTrace,
}) => defaultLogger.info(
  message,
  attrs: attrs,
  error: error,
  stackTrace: stackTrace,
);

/// Logs at [Level.success] through [defaultLogger].
void success(
  String message, {
  Map<String, Object?> attrs = const {},
  Object? error,
  StackTrace? stackTrace,
}) => defaultLogger.success(
  message,
  attrs: attrs,
  error: error,
  stackTrace: stackTrace,
);

/// Logs at [Level.warning] through [defaultLogger].
void warning(
  String message, {
  Map<String, Object?> attrs = const {},
  Object? error,
  StackTrace? stackTrace,
}) => defaultLogger.warning(
  message,
  attrs: attrs,
  error: error,
  stackTrace: stackTrace,
);

/// Logs at [Level.error] through [defaultLogger].
void error(
  String message, {
  Map<String, Object?> attrs = const {},
  Object? error,
  StackTrace? stackTrace,
}) => defaultLogger.error(
  message,
  attrs: attrs,
  error: error,
  stackTrace: stackTrace,
);

/// Logs at [Level.fatal] through [defaultLogger].
void fatal(
  String message, {
  Map<String, Object?> attrs = const {},
  Object? error,
  StackTrace? stackTrace,
}) => defaultLogger.fatal(
  message,
  attrs: attrs,
  error: error,
  stackTrace: stackTrace,
);
