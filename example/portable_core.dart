import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith/serialization.dart' show JsonRecordSerializer;

/// Demonstrates the portable core import without native destinations.
///
/// Both `logsmith_core.dart` and `serialization.dart` avoid terminal, machine,
/// and file destinations. This example captures immutable records with
/// `CallbackLogger`, composes a silent logger and a bounded asynchronous
/// delivery wrapper, and serializes each captured record with the portable
/// JSON serializer.
Future<void> main() async {
  final records = <Record>[];
  final capture = CallbackLogger(records.add, name: 'portable');

  final log = CompositeLogger([
    SilentLogger(name: 'disabled'),
    AsyncLogger(capture),
  ]).withAttrs({'service': 'billing'});

  log.info('invoice created', attrs: {'invoice_id': 42, 'total': 19.99});
  log.warning(
    'payment delayed',
    attrs: {'invoice_id': 42, 'reason': 'bank timeout'},
  );
  await log.close();

  final serializer = JsonRecordSerializer();
  for (final record in records) {
    print(serializer.encode(record).trimRight());
  }
}
