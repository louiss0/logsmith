import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

void main() {
  group('environment capture documentation', () {
    test('guide, README, platform guide, and example are wired', () async {
      final guide = File('docs/use-cases/environment-capture.md');
      expect(guide.existsSync(), isTrue);
      final text = guide.readAsStringSync();
      for (final phrase in [
        'PrintCapture.run',
        'StdioCapture.run',
        'EnvironmentCapture.run',
        'logsmith.capture.source',
        'Redirect and tee',
        'innermost-wins',
        'recursion-protected',
        'CaptureErrorHandler',
        'browser console',
        'dart:io',
        'does not flush or close the destination logger',
        'logsmith_core.dart',
        'logsmith.dart',
        'incremental per-stream decoding',
        'normal replacement behavior',
        'lineTerminator',
        'nonBlocking',
        'Split construction',
        'per-isolate',
        'flush`, `close`, and `done` are local',
        'write/chunk-oriented',
      ]) {
        expect(text, contains(phrase), reason: 'guide must document $phrase');
      }

      final readme = File('README.md').readAsStringSync();
      expect(readme, contains('docs/use-cases/environment-capture.md'));
      expect(readme, contains('StdioCapture'));
      expect(readme, contains('EnvironmentCapture'));
      final platform = File('docs/use-cases/platform.md').readAsStringSync();
      expect(platform, contains('PrintCapture'));
      expect(platform, contains('StdioCapture'));
      expect(platform, contains('EnvironmentCapture'));
      final exampleReadme = File('example/README.md').readAsStringSync();
      expect(exampleReadme, contains('environment_capture.dart'));
      expect(exampleReadme, contains('StdioCapture'));
      expect(exampleReadme, contains('EnvironmentCapture'));
      expect(File('example/environment_capture.dart').existsSync(), isTrue);

      final analyze = await Process.run('dart', [
        'analyze',
        'example/environment_capture.dart',
      ]);
      expect(
        analyze.exitCode,
        0,
        reason: 'example must analyze:\n${analyze.stdout}\n${analyze.stderr}',
      );
    });

    test('example runs and demonstrates redirect and tee capture', () async {
      final process = await Process.start(Platform.resolvedExecutable, [
        'example/environment_capture.dart',
      ]);
      final outFuture = process.stdout.transform(utf8.decoder).join();
      final errFuture = process.stderr.transform(utf8.decoder).join();
      final exitCode = await process.exitCode;
      final stdoutText = (await outFuture).replaceAll('\r\n', '\n');
      final stderrText = (await errFuture).replaceAll('\r\n', '\n');

      expect(exitCode, 0, reason: stderrText);
      final stdoutLines = stdoutText.split('\n');
      final stderrLines = stderrText.split('\n');
      // Tee forwarded raw print, stdout, and stderr output.
      expect(stdoutLines, contains('teed legacy print line'));
      expect(stdoutLines, contains('teed print line'));
      expect(stdoutLines, contains('teed stdout line'));
      expect(stdoutLines, contains('late async chunk'));
      expect(stderrLines, contains('teed stderr line'));
      // Redirected output never reached the raw process streams.
      expect(stdoutLines, isNot(contains('legacy print line')));
      expect(stdoutLines, isNot(contains('second legacy line')));
      expect(stdoutLines, isNot(contains('legacy stdout line')));
      expect(stderrLines, isNot(contains('legacy stderr line')));
      // Summary printed outside the capture scopes.
      expect(stdoutText, contains('captured 10 records:'));
      expect(
        stdoutText,
        contains('"logsmith":{"capture":{"source":"stdout"}}'),
      );
      expect(
        stdoutText,
        contains('"logsmith":{"capture":{"source":"stderr"}}'),
      );
    });
  });
}
