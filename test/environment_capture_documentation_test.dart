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
        'logsmith.capture.source',
        'Redirect and tee',
        'innermost-wins',
        'recursion-protected',
        'CaptureErrorHandler',
        'browser console',
        'dart:io',
        'does not flush or close the destination logger',
      ]) {
        expect(text, contains(phrase), reason: 'guide must document $phrase');
      }

      final readme = File('README.md').readAsStringSync();
      expect(readme, contains('docs/use-cases/environment-capture.md'));
      final platform = File('docs/use-cases/platform.md').readAsStringSync();
      expect(platform, contains('PrintCapture'));
      final exampleReadme = File('example/README.md').readAsStringSync();
      expect(exampleReadme, contains('environment_capture.dart'));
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
  });
}
