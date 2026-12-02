import 'package:logsmith/logsmith.dart';
import 'package:logsmith/serialization.dart' as serialization;

void sendSomewhere(Record record, List<Record> received) {
  received.add(record);
}

final class MemoryLogger extends Logger {
  MemoryLogger({super.name})
    : _persistentAttrs = const {},
      records = <Record>[];

  MemoryLogger._(this._persistentAttrs, this.records, {super.name});

  final Map<String, Object?> _persistentAttrs;
  final List<Record> records;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    records.add(
      Record(
        time: DateTime.now(),
        level: level,
        message: message,
        attrs: {..._persistentAttrs, ...attrs},
        name: name,
        error: error,
        stackTrace: error != null && stackTrace == null
            ? StackTrace.current
            : stackTrace,
      ),
    );
  }

  @override
  MemoryLogger withAttrs(Map<String, Object?> attrs) => MemoryLogger._(
    Map.unmodifiable({..._persistentAttrs, ...attrs}),
    records,
    name: name,
  );
}

Future<void> main() async {
  final memory = MemoryLogger(name: 'memory');
  final received = <Record>[];
  final callback = CallbackLogger((record) {
    sendSomewhere(record, received);
  });
  final silent = SilentLogger();

  final composite = CompositeLogger([memory, callback, silent]);
  composite.withAttrs({'request_id': 'req-42'}).info('charge confirmed');
  await composite.close();

  if (memory.records.length != 1 || received.length != 1) {
    throw StateError('composite fan-out did not reach both record consumers');
  }

  final jsonFrame = serialization.JsonRecordSerializer(indent: 2)
      .encode(memory.records.single);
  final logfmtFrame = serialization.LogfmtRecordSerializer(
    newlineMode: LogfmtNewlineMode.escaped,
  ).encode(memory.records.single);

  if (!jsonFrame.contains('levelValue') || !logfmtFrame.endsWith('\n')) {
    throw StateError('serializer frames did not use the v2 schema contract');
  }
}
