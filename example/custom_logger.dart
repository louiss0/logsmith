import 'package:logsmith/logsmith.dart';

final class MinLevelLogger extends Logger {
  MinLevelLogger(Logger inner, {required Level minLevel, String? name})
    : this._(inner, minLevel, name: name ?? inner.name);

  MinLevelLogger._(this._inner, this._minLevel, {super.name});

  final Logger _inner;
  final Level _minLevel;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (level < _minLevel) return;
    _inner.log(
      level,
      message,
      attrs: attrs,
      error: error,
      stackTrace: stackTrace,
    );
  }

  @override
  MinLevelLogger withAttrs(Map<String, Object?> attrs) =>
      MinLevelLogger._(_inner.withAttrs(attrs), _minLevel, name: name);
}

void main() {
  final log = MinLevelLogger(
    TerminalLogger.singleLine(
      name: 'background-worker',
      themeMode: TerminalThemeMode.passive,
    ),
    minLevel: Level.warning,
  );

  log.info('this message is filtered out');
  log.warning(
    'cache is close to capacity',
    attrs: {'used_percent': 87, 'policy': 'drop-oldest'},
  );
  log.error(
    'cache refresh failed',
    attrs: {'retry_in': const Duration(seconds: 30)},
    error: StateError('origin timeout'),
  );
}
