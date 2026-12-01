// Throwaway language evidence for the v2 Logger interface decision.

import 'logger_base.dart';

final class MemoryLogger extends Logger {
  MemoryLogger([this.attrs = const {}]) : super(name: 'memory');

  final Map<String, Object?> attrs;
  final entries = <String>[];

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
  }) {
    entries.add('${level.name}:$message:$attrs');
  }

  // Dart permits a covariant return type here: the base signature says
  // Logger, while this implementation narrows the result to MemoryLogger.
  @override
  MemoryLogger withAttrs(Map<String, Object?> attrs) {
    return MemoryLogger({...this.attrs, ...attrs});
  }
}

void main() {
  final memory = MemoryLogger();
  final Logger logger = memory;
  logger.info('through extension');

  final MemoryLogger child = memory.withAttrs({'request_id': 'req-42'});
  child.info('through narrowed type');

  print(
    'memory=${memory.entries.length} child=${child.entries.length} name=${memory.name}',
  );
}
