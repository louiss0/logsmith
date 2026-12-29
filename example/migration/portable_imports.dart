import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith/serialization.dart' show JsonRecordSerializer;

/// Shows the portable imports for applications that do not need native
/// destinations.
///
/// Native applications can keep importing `package:logsmith/logsmith.dart`.
/// Code that only needs the event model, composition, runtime control,
/// grouping, scopes, timers, portable sink output, or print capture imports
/// `package:logsmith/logsmith_core.dart` instead. Concrete serializers stay in
/// the portable `package:logsmith/serialization.dart` import; the core exports
/// only the abstract `RecordSerializer` seam.
Future<void> main() async {
  final records = <Record>[];
  final sink = StringBuffer();
  final capture = CallbackLogger(records.add, name: 'portable');

  final log = CompositeLogger([
    SilentLogger(name: 'disabled'),
    AsyncLogger(capture),
    SinkLogger(sink, errorThreshold: null, name: 'sink'),
  ]).withAttrs({'service': 'billing'});

  // PrintCapture is part of the portable core; it converts Dart print calls in
  // the scoped region without native destinations or browser console claims.
  PrintCapture.run(log, () {
    print('legacy print becomes an ordinary record');
  }, severity: Level.info);

  log.info('invoice created', attrs: {'invoice_id': 42});
  await log.close();

  final serializer = JsonRecordSerializer();
  final frames = records
      .map((record) => serializer.encode(record).trimRight())
      .toList();

  if (records.length != 2 || frames.length != 2) {
    throw StateError('expected two captured records, got ${records.length}');
  }
  if (((records.first.attrs['logsmith']! as Map)['capture']!
          as Map)['source'] !=
      'print') {
    throw StateError(
      'print capture source attr missing: ${records.first.attrs}',
    );
  }
  if (sink.toString().trimRight().split('\n').length != 2) {
    throw StateError('expected two sink frames');
  }
  if (!frames.last.contains('"message":"invoice created"')) {
    throw StateError('unexpected JSON frame: ${frames.last}');
  }

  print('captured ${records.length} portable records:');
  for (final frame in frames) {
    print(frame);
  }
  print(
    'sink frames written: ${sink.toString().trimRight().split('\n').length}',
  );
}
