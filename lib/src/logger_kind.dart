/// How a logger's records render: one line, an indented block, or a
/// full border frame.
enum LoggerKind {
  /// Embedded newlines in messages/values are escaped to literal `\n`;
  /// one line per entry.
  singleLine,

  /// Newlines render with `  │ ` continuation indent.
  multiline,

  /// The entry is wrapped in a border frame whose top rule carries a
  /// heading (level badge + logger name + timestamp). Honored by the
  /// text and logfmt formatters; structured formats treat it like
  /// [multiline].
  boxed,
}

/// Shared [LoggerKind] constants.
abstract final class LoggerKinds {
  /// Every declared kind — the default `supportedKinds`/`kinds` set for
  /// encoders and handlers. Kept in sync with [LoggerKind.values]; one
  /// shared constant so encoder `supportedKinds` literals can't drift.
  static const all = <LoggerKind>{
    LoggerKind.singleLine,
    LoggerKind.multiline,
    LoggerKind.boxed,
  };
}
