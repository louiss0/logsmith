import 'dart:async';

import 'package:logsmith/logsmith_core.dart';

/// Records every write separately so tests can assert frame completeness.
final class RecordingSink implements StringSink {
  final writes = <String>[];

  String get text => writes.join();

  @override
  void write(Object? object) => writes.add('$object');

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {
    writes.add(objects.map((object) => '$object').join(separator));
  }

  @override
  void writeCharCode(int charCode) => writes.add(String.fromCharCode(charCode));

  @override
  void writeln([Object? object = '']) => writes.add('$object\n');
}

final class ThrowingSink implements StringSink {
  @override
  void write(Object? object) => throw StateError('sink write failed');

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      throw StateError('sink write failed');

  @override
  void writeCharCode(int charCode) => throw StateError('sink write failed');

  @override
  void writeln([Object? object = '']) => throw StateError('sink write failed');
}

final class LineSerializer implements RecordSerializer {
  const LineSerializer();

  @override
  String encode(Record record) => '${record.level.name} ${record.message}\n';
}

final class ThrowingSerializer implements RecordSerializer {
  const ThrowingSerializer();

  @override
  String encode(Record record) => throw StateError('serializer failed');
}

final class ThrowingLogger extends Logger {
  ThrowingLogger(this.failure, {super.name});

  final Object failure;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    throw failure;
  }

  @override
  Logger withAttrs(Map<String, Object?> attrs) => this;
}

Map<String, Object?> logsmithAttrs(Record record) =>
    (record.attrs['logsmith']! as Map).cast<String, Object?>();

Map<String, Object?> timerFacts(Record record) =>
    (logsmithAttrs(record)['timer']! as Map).cast<String, Object?>();

Map<String, Object?> scopeFacts(Record record) =>
    (logsmithAttrs(record)['scope']! as Map).cast<String, Object?>();

Map<String, Object?> repeatFacts(Record record) =>
    (logsmithAttrs(record)['repeat']! as Map).cast<String, Object?>();

/// Runs [body] inside an outer zone that records what reaches the parent
/// print delegate, standing in for the browser's original `print` path.
List<String> captureParentPrint(void Function() body) {
  final lines = <String>[];
  runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      print: (_, _, _, line) => lines.add(line),
    ),
  );
  return lines;
}
