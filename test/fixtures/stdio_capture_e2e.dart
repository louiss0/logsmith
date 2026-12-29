import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:logsmith/logsmith.dart';

/// Subprocess fixture for environment-capture end-to-end tests.
///
/// Each mode drains real process stdout and stderr so the test suite can verify
/// print/direct-stdio separation, raw stream behavior, and isolate locality.
Future<void> main(List<String> args) async {
  final mode = args.isEmpty ? 'redirect' : args.first;
  switch (mode) {
    case 'redirect':
      await _redirect();
    case 'tee':
      await _tee();
    case 'environment':
      await _environment();
    case 'async':
      await _async();
    case 'isolate':
      await _isolate();
    default:
      stderr.writeln('unknown mode: $mode');
      exitCode = 64;
  }
}

void _writeRecord(Stdout realOut, Stdout realErr, Record record) {
  final source =
      ((record.attrs['logsmith']! as Map)['capture']! as Map)['source'];
  final line = 'RECORD|$source|${record.level.name}|${record.message}';
  if (source == 'stderr') {
    realErr.writeln(line);
  } else {
    realOut.writeln(line);
  }
}

Future<void> _redirect() async {
  final realOut = stdout;
  final realErr = stderr;
  final log = CallbackLogger(
    (record) => _writeRecord(realOut, realErr, record),
    name: 'capture',
  );

  StdioCapture.run(log, () {
    // `print` is a separate plane and is not captured by stdio capture.
    print('PRINT_LEAK');
    stdout.writeln('RAW_STDOUT');
    stderr.writeln('RAW_STDERR');
    stdout.write('CHUNK1');
    stdout.write('CHUNK2');
  });

  realOut.writeln('DONE');
}

Future<void> _tee() async {
  final realOut = stdout;
  final realErr = stderr;
  final log = CallbackLogger(
    (record) => _writeRecord(realOut, realErr, record),
  );

  StdioCapture.run(log, () {
    stdout.writeln('TEE_STDOUT');
    stderr.writeln('TEE_STDERR');
  }, tee: true);
}

Future<void> _environment() async {
  final realOut = stdout;
  final realErr = stderr;
  final log = CallbackLogger(
    (record) => _writeRecord(realOut, realErr, record),
  );

  EnvironmentCapture.run(log, () {
    print('ENV_PRINT');
    stdout.writeln('ENV_STDOUT');
    stderr.writeln('ENV_STDERR');
  });
}

Future<void> _async() async {
  final realOut = stdout;
  final realErr = stderr;
  final log = CallbackLogger(
    (record) => _writeRecord(realOut, realErr, record),
  );

  final result = await EnvironmentCapture.run(log, () async {
    print('ASYNC_PRINT_BEFORE');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    stdout.writeln('ASYNC_STDOUT_AFTER');
    scheduleMicrotask(() => print('ASYNC_PRINT_MICROTASK'));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return 'async-done';
  });
  realOut.writeln('RESULT:$result');
}

Future<void> _isolate() async {
  final realOut = stdout;
  final realErr = stderr;
  final log = CallbackLogger(
    (record) => _writeRecord(realOut, realErr, record),
  );

  await StdioCapture.run(log, () async {
    stdout.writeln('MAIN_CAPTURED');
    final unbridged = await Isolate.run(_unbridgedIsolateEntry);
    realOut.writeln('UNBRIDGED:$unbridged');
    final bridged = await Isolate.run(_bridgedIsolateEntry);
    realOut.writeln('BRIDGED:$bridged');
  });
  realErr.writeln('MAIN_DONE');
}

/// Runs in a fresh isolate with no capture installed.
///
/// New isolate entry points start in `Zone.root`, so these writes reach the
/// real process streams and are not captured by the main isolate's scope.
String _unbridgedIsolateEntry() {
  print('ISO_PRINT_RAW');
  stdout.writeln('ISO_STDOUT_RAW');
  return 'unbridged-ok';
}

/// Installs its own capture inside the isolate entry point.
String _bridgedIsolateEntry() {
  final realOut = stdout;
  final log = CallbackLogger((record) {
    final source =
        ((record.attrs['logsmith']! as Map)['capture']! as Map)['source'];
    realOut.writeln('ISO_RECORD|$source|${record.message}');
  });
  StdioCapture.run(log, () {
    stdout.writeln('ISO_CAPTURED');
  });
  return 'bridged-ok';
}
