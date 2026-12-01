// THROWAWAY PROTOTYPE — not production API.
// Answers: how can Dart constructor shapes distinguish omitted handlers,
// explicit handlers, and deliberate silence?

enum Resolution { defaultOutput, explicitHandlers, silent }

class Handler {
  const Handler(this.label);
  final String label;
}

const defaultHandler = Handler('default-terminal');
const customHandler = Handler('custom');

String describe(Resolution resolution, List<Handler> handlers) {
  final labels = handlers.map((handler) => handler.label).join(',');
  return '$resolution(${labels.isEmpty ? 'none' : labels})';
}

// Candidate A — nullable list: null means omitted/use defaults.
class NullableListLogger {
  factory NullableListLogger.singleLine({List<Handler>? handlers}) {
    if (handlers == null) {
      return NullableListLogger._(Resolution.defaultOutput, const [
        defaultHandler,
      ]);
    }
    return NullableListLogger._(
      handlers.isEmpty ? Resolution.silent : Resolution.explicitHandlers,
      List.unmodifiable(handlers),
    );
  }

  factory NullableListLogger.silent() =>
      NullableListLogger._(Resolution.silent, const []);

  NullableListLogger._(this.resolution, this.handlers);

  final Resolution resolution;
  final List<Handler> handlers;

  @override
  String toString() => describe(resolution, handlers);
}

// Candidate B — constructor separation: the default constructor does not
// expose handlers at all; explicit wiring uses a differently named ctor.
class SeparatedLogger {
  factory SeparatedLogger.singleLine() =>
      SeparatedLogger._(Resolution.defaultOutput, const [defaultHandler]);

  factory SeparatedLogger.withHandlers(List<Handler> handlers) {
    return SeparatedLogger._(
      handlers.isEmpty ? Resolution.silent : Resolution.explicitHandlers,
      List.unmodifiable(handlers),
    );
  }

  factory SeparatedLogger.silent() =>
      SeparatedLogger._(Resolution.silent, const []);

  SeparatedLogger._(this.resolution, this.handlers);

  final Resolution resolution;
  final List<Handler> handlers;

  @override
  String toString() => describe(resolution, handlers);
}

// Candidate C — a type-compatible sentinel list. This compiles in Dart,
// but only because noSuchMethod satisfies the large List interface.
class DefaultHandlersSentinel implements List<Handler> {
  const DefaultHandlersSentinel();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('DefaultHandlersSentinel is not a real list');
}

const defaultHandlersSentinel = DefaultHandlersSentinel();

class SentinelLogger {
  factory SentinelLogger.singleLine({
    List<Handler> handlers = defaultHandlersSentinel,
  }) {
    if (identical(handlers, defaultHandlersSentinel)) {
      return SentinelLogger._(Resolution.defaultOutput, const [defaultHandler]);
    }
    return SentinelLogger._(
      handlers.isEmpty ? Resolution.silent : Resolution.explicitHandlers,
      List.unmodifiable(handlers),
    );
  }

  factory SentinelLogger.silent() =>
      SentinelLogger._(Resolution.silent, const []);

  SentinelLogger._(this.resolution, this.handlers);

  final Resolution resolution;
  final List<Handler> handlers;

  @override
  String toString() => describe(resolution, handlers);
}

// Candidate D — explicit opt-out boolean. The boolean is public because
// private named non-field parameters are rejected by Dart.
class OptOutLogger {
  factory OptOutLogger.singleLine({
    List<Handler> handlers = const [],
    bool useDefaultHandlers = true,
  }) {
    if (useDefaultHandlers && handlers.isEmpty) {
      return OptOutLogger._(Resolution.defaultOutput, const [defaultHandler]);
    }
    return OptOutLogger._(
      handlers.isEmpty ? Resolution.silent : Resolution.explicitHandlers,
      List.unmodifiable(handlers),
    );
  }

  factory OptOutLogger.silent() => OptOutLogger._(Resolution.silent, const []);

  OptOutLogger._(this.resolution, this.handlers);

  final Resolution resolution;
  final List<Handler> handlers;

  @override
  String toString() => describe(resolution, handlers);
}

void main() {
  print('A. nullable list');
  print('  omitted:        ${NullableListLogger.singleLine()}');
  print(
    '  explicit:       ${NullableListLogger.singleLine(handlers: const [customHandler])}',
  );
  print(
    '  empty explicit: ${NullableListLogger.singleLine(handlers: const [])}',
  );
  print('  silent ctor:    ${NullableListLogger.silent()}');

  print('B. constructor separation');
  print('  omitted:        ${SeparatedLogger.singleLine()}');
  print(
    '  explicit:       ${SeparatedLogger.withHandlers(const [customHandler])}',
  );
  print('  empty explicit: ${SeparatedLogger.withHandlers(const [])}');
  print('  silent ctor:    ${SeparatedLogger.silent()}');

  print('C. sentinel list');
  print('  omitted:        ${SentinelLogger.singleLine()}');
  print(
    '  explicit:       ${SentinelLogger.singleLine(handlers: const [customHandler])}',
  );
  print('  empty explicit: ${SentinelLogger.singleLine(handlers: const [])}');
  print('  silent ctor:    ${SentinelLogger.silent()}');

  print('D. opt-out boolean');
  print('  omitted:        ${OptOutLogger.singleLine()}');
  print(
    '  explicit:       ${OptOutLogger.singleLine(handlers: const [customHandler])}',
  );
  print(
    '  empty + optout: ${OptOutLogger.singleLine(useDefaultHandlers: false)}',
  );
  print('  silent ctor:    ${OptOutLogger.silent()}');
}
