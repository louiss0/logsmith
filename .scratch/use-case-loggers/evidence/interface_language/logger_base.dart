// Throwaway language evidence for the v2 Logger interface decision.

enum Level { info, error }

abstract base class Logger {
  Logger({this.name});

  final String? name;

  void log(Level level, String message, {Map<String, Object?> attrs});

  Logger withAttrs(Map<String, Object?> attrs);
}

extension LoggerLevelMethods on Logger {
  void info(String message, {Map<String, Object?> attrs = const {}}) {
    log(Level.info, message, attrs: attrs);
  }
}
