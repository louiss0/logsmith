import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

final class _ProcessOutput {
  _ProcessOutput({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });

  final int exitCode;
  final String stdout;
  final String stderr;

  List<String> get stdoutLines => _lines(stdout);
  List<String> get stderrLines => _lines(stderr);

  static List<String> _lines(String text) {
    final trimmed = text.trimRight();
    return trimmed.isEmpty ? const [] : trimmed.split('\n');
  }
}

/// Spawns the fixture in a subprocess and drains both pipes concurrently so
/// the child can never block on a full stdout or stderr pipe.
Future<_ProcessOutput> _runFixture(String mode) async {
  final process = await Process.start(Platform.resolvedExecutable, [
    'test/fixtures/stdio_capture_e2e.dart',
    mode,
  ]);
  final outFuture = process.stdout.transform(utf8.decoder).join();
  final errFuture = process.stderr.transform(utf8.decoder).join();
  final exitCode = await process.exitCode;
  final stdoutText = await outFuture;
  final stderrText = await errFuture;
  return _ProcessOutput(
    exitCode: exitCode,
    stdout: stdoutText.replaceAll('\r\n', '\n'),
    stderr: stderrText.replaceAll('\r\n', '\n'),
  );
}

void main() {
  group(
    'environment capture subprocess',
    () {
      test(
        'redirect separates stdout/stderr and leaves print untouched',
        () async {
          final result = await _runFixture('redirect');

          expect(result.exitCode, 0, reason: result.stderr);
          expect(result.stdoutLines, [
            'PRINT_LEAK',
            'RECORD|stdout|INFO|RAW_STDOUT',
            'RECORD|stdout|INFO|CHUNK1',
            'RECORD|stdout|INFO|CHUNK2',
            'DONE',
          ]);
          expect(result.stderrLines, ['RECORD|stderr|WARN|RAW_STDERR']);
        },
      );

      test(
        'tee writes converted records before forwarding raw output',
        () async {
          final result = await _runFixture('tee');

          expect(result.exitCode, 0, reason: result.stderr);
          expect(result.stdoutLines, [
            'RECORD|stdout|INFO|TEE_STDOUT',
            'TEE_STDOUT',
          ]);
          expect(result.stderrLines, [
            'RECORD|stderr|WARN|TEE_STDERR',
            'TEE_STDERR',
          ]);
        },
      );

      test('combined capture redirects print and stdio by source', () async {
        final result = await _runFixture('environment');

        expect(result.exitCode, 0, reason: result.stderr);
        expect(result.stdoutLines, [
          'RECORD|print|INFO|ENV_PRINT',
          'RECORD|stdout|INFO|ENV_STDOUT',
        ]);
        expect(result.stderrLines, ['RECORD|stderr|WARN|ENV_STDERR']);
      });

      test(
        'async bodies retain capture across awaits and microtasks',
        () async {
          final result = await _runFixture('async');

          expect(result.exitCode, 0, reason: result.stderr);
          expect(result.stdoutLines, [
            'RECORD|print|INFO|ASYNC_PRINT_BEFORE',
            'RECORD|stdout|INFO|ASYNC_STDOUT_AFTER',
            'RECORD|print|INFO|ASYNC_PRINT_MICROTASK',
            'RESULT:async-done',
          ]);
          expect(result.stderrLines, isEmpty);
        },
      );

      test(
        'capture is per-isolate and isolate entry points install it',
        () async {
          final result = await _runFixture('isolate');

          expect(result.exitCode, 0, reason: result.stderr);
          final stdoutLines = result.stdoutLines;
          expect(stdoutLines, contains('RECORD|stdout|INFO|MAIN_CAPTURED'));
          expect(stdoutLines, isNot(contains('MAIN_CAPTURED')));
          // The unbridged isolate writes directly to the real process streams.
          expect(stdoutLines, contains('ISO_PRINT_RAW'));
          expect(stdoutLines, contains('ISO_STDOUT_RAW'));
          expect(stdoutLines, isNot(contains('ISO_CAPTURED')));
          expect(stdoutLines, contains('ISO_RECORD|stdout|ISO_CAPTURED'));
          expect(stdoutLines, contains('UNBRIDGED:unbridged-ok'));
          expect(stdoutLines, contains('BRIDGED:bridged-ok'));
          expect(
            stdoutLines.where(
              (line) =>
                  line.startsWith('RECORD|') || line.startsWith('ISO_RECORD|'),
            ),
            unorderedEquals([
              'RECORD|stdout|INFO|MAIN_CAPTURED',
              'ISO_RECORD|stdout|ISO_CAPTURED',
            ]),
          );
          expect(result.stderrLines, ['MAIN_DONE']);
        },
      );
    },
    // Subprocess startup and compilation can exceed the default test timeout
    // under load, so give each fixture run explicit headroom.
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
