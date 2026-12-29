import 'dart:io';

import 'package:logsmith/logsmith.dart';

/// Replaces application-local print/stdio interception helpers with scoped
/// environment capture.
///
/// In v2, applications that wanted to route legacy `print` or `stdout`/`stderr`
/// output into logsmith wrote their own `runZoned` print override or
/// `IOOverrides` wrapper. In v3, use the scoped environment bridge:
///
/// - `PrintCapture` is portable and covers Dart `print` only;
/// - `StdioCapture` is native-only and covers `dart:io` `stdout`/`stderr`;
/// - `EnvironmentCapture` is native-only and composes both in one region.
///
/// Redirection is the default. `tee: true` forwards raw output after
/// conversion. Capture is per-isolate, nested scopes are lexical
/// innermost-wins, and capture-emission output is recursion-protected.
void main() {
  final records = <Record>[];
  // Construct the real-stream destination logger before entering stdio capture
  // so it keeps the real process streams.
  final log = CallbackLogger(records.add, name: 'legacy');

  // Portable print capture: the raw print is redirected into a record.
  PrintCapture.run(log, () {
    print('captured print line');
  });

  // Native stdio capture: stdout and stderr writes are redirected.
  StdioCapture.run(log, () {
    stdout.writeln('captured stdout line');
    stderr.writeln('captured stderr line');
  });

  // Combined native capture with tee: converted first, then raw output is
  // forwarded to the original print and stream paths.
  EnvironmentCapture.run(log, () {
    print('teed print line');
    stdout.writeln('teed stdout line');
  }, tee: true);

  // Output outside capture scopes keeps its original behavior.
  print('captured ${records.length} records:');
  for (final record in records) {
    final source =
        ((record.attrs['logsmith']! as Map)['capture']! as Map)['source'];
    print('${record.level.name} source=$source message=${record.message}');
  }

  if (records.length != 5) {
    throw StateError('expected 5 captured records, got ${records.length}');
  }
  final sources = [
    for (final record in records)
      ((record.attrs['logsmith']! as Map)['capture']! as Map)['source'],
  ];
  if (sources.join('|') != 'print|stdout|stderr|print|stdout') {
    throw StateError('unexpected capture sources: $sources');
  }
}
