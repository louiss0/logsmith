class Handler {
  const Handler();
}

class DefaultHandlersSentinel implements List<Handler> {
  const DefaultHandlersSentinel();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('sentinel');
}

class Logger {
  Logger({List<Handler> handlers = const DefaultHandlersSentinel()}) {
    print(identical(handlers, const DefaultHandlersSentinel()));
  }
}

void main() {
  Logger();
  Logger(handlers: const []);
}
