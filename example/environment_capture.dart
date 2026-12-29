import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith/serialization.dart' show JsonRecordSerializer;

/// Demonstrates portable environment capture with `PrintCapture`.
///
/// `PrintCapture.run` converts Dart `print` output inside its scoped dynamic
/// region into ordinary structured records. Redirection is the default; pass
/// `tee: true` to forward the raw line to the original print path as well.
Future<void> main() async {
  final records = <Record>[];
  final log = CallbackLogger(records.add, name: 'legacy');
  final serializer = JsonRecordSerializer();

  // Redirect (default): each print becomes one record and is suppressed from
  // the original print path.
  PrintCapture.run(log, () {
    print('legacy diagnostic');
    print('second legacy line');
  }, severity: Level.info);

  // Tee: the record is converted first, then the raw line is forwarded to the
  // parent print path, so the raw line appears before the summary below.
  PrintCapture.run(log, () {
    print('teed legacy line');
  }, tee: true);

  // Prints outside the capture scope keep their original behavior.
  print('captured ${records.length} print records:');
  for (final record in records) {
    print(serializer.encode(record).trimRight());
  }
}
