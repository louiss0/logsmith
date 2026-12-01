// THROWAWAY PROTOTYPE — not production API.
// Shared call-site machinery for comparing use-case logger constructor shapes.

import 'package:logsmith/logsmith.dart' show Level;

abstract interface class Logger {
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs,
    Object? error,
    StackTrace? stackTrace,
  });

  void trace(
    String message, {
    Map<String, Object?> attrs,
    Object? error,
    StackTrace? stackTrace,
  });

  void debug(
    String message, {
    Map<String, Object?> attrs,
    Object? error,
    StackTrace? stackTrace,
  });

  void info(
    String message, {
    Map<String, Object?> attrs,
    Object? error,
    StackTrace? stackTrace,
  });

  void success(
    String message, {
    Map<String, Object?> attrs,
    Object? error,
    StackTrace? stackTrace,
  });

  void warning(
    String message, {
    Map<String, Object?> attrs,
    Object? error,
    StackTrace? stackTrace,
  });

  void error(
    String message, {
    Map<String, Object?> attrs,
    Object? error,
    StackTrace? stackTrace,
  });

  void fatal(
    String message, {
    Map<String, Object?> attrs,
    Object? error,
    StackTrace? stackTrace,
  });

  Logger withAttrs(Map<String, Object?> attrs);
}

base class LoggerCore implements Logger {
  LoggerCore(this.surface, {this.name, Map<String, Object?> attrs = const {}})
    : _attrs = Map.unmodifiable(attrs);

  final String surface;
  final String? name;
  final Map<String, Object?> _attrs;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    final merged = {..._attrs, ...attrs};
    final loggerName = name == null ? '-' : name!;
    print(
      '$surface name=$loggerName level=${level.name} message="$message" '
      'attrs=$merged error=$error stackTrace=${stackTrace != null}',
    );
  }

  @override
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

  @override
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

  @override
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

  @override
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

  @override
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

  @override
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

  @override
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

  @override
  LoggerCore withAttrs(Map<String, Object?> attrs) =>
      LoggerCore(surface, name: name, attrs: {..._attrs, ...attrs});
}

void exerciseSharedInterface(Iterable<Logger> loggers) {
  for (final logger in loggers) {
    logger.info('shared-interface call', attrs: {'shape': 'Logger'});
  }
}
