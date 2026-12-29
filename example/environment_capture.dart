import 'dart:io';

import 'package:logsmith/logsmith.dart';
import 'package:logsmith/serialization.dart' show JsonRecordSerializer;

/// Demonstrates environment bridging with `PrintCapture`, `StdioCapture`, and
/// the combined native `EnvironmentCapture`.
///
/// Capture is explicit scoped composition: each helper converts foreign output
/// inside its dynamic region into ordinary records for the destination logger.
/// Redirection is the default; pass `tee: true` to forward the raw output to
/// the original print or stdio path as well.
Future<void> main() async {
  final records = <Record>[];
  final log = CallbackLogger(records.add, name: 'legacy');
  final serializer = JsonRecordSerializer();

  // Portable print capture (redirect default): each print becomes one record
  // and is suppressed from the original print path.
  PrintCapture.run(log, () {
    print('legacy print line');
    print('second legacy line');
  }, severity: Level.info);

  // Print tee: the record is converted first, then the raw line is forwarded
  // to the parent print path, so the raw line appears before the summary below.
  PrintCapture.run(log, () {
    print('teed legacy print line');
  }, tee: true);

  // Native stdio capture: redirect is the default, so the raw stdout/stderr
  // lines are suppressed and only records reach the destination. Construct the
  // destination logger before entering the scope so it keeps the real streams.
  StdioCapture.run(log, () {
    stdout.writeln('legacy stdout line');
    stderr.writeln('legacy stderr line');
  });

  // Combined native capture with tee: print, stdout, and stderr are converted
  // first and then forwarded to their original paths. Zone-compatible async
  // work started inside the body keeps capture after awaits.
  await EnvironmentCapture.run(log, () async {
    print('teed print line');
    stdout.writeln('teed stdout line');
    stderr.writeln('teed stderr line');
    await Future<void>.delayed(Duration.zero);
    stdout.write('late ');
    stdout.writeln('async chunk');
  }, tee: true);

  // Prints outside the capture scopes keep their original behavior.
  print('captured ${records.length} records:');
  for (final record in records) {
    print(serializer.encode(record).trimRight());
  }
}
