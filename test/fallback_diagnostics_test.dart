import 'dart:async';
import 'dart:io';

import 'package:logsmith/src/v2/fallback_diagnostics.dart';
import 'package:logsmith/src/v2/fallback_diagnostics_print.dart';
import 'package:test/test.dart';

final class _RecordingSink implements StringSink {
  final writes = <String>[];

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

final class _ThrowingSink implements StringSink {
  @override
  void write(Object? object) => throw StateError('sink write failed');

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      throw StateError('sink writeAll failed');

  @override
  void writeCharCode(int charCode) =>
      throw StateError('sink writeCharCode failed');

  @override
  void writeln([Object? object = '']) =>
      throw StateError('sink writeln failed');
}

void main() {
  group('portable fallback diagnostics leaf', () {
    test('writes through portable print when no native stderr exists', () {
      final lines = <String>[];

      runZoned(
        () => writePlatformDiagnostic('logsmith: portable probe'),
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => lines.add(line),
        ),
      );

      expect(lines, ['logsmith: portable probe']);
    });
  });

  group('fallback diagnostic routing', () {
    test('a zone diagnostic sink takes precedence over platform output', () {
      final sink = _RecordingSink();

      runWithAdapterDiagnosticSink(
        diagnosticSink: sink,
        body: () => writeFallbackDiagnostic('logsmith: sink probe'),
      );

      expect(sink.writes, ['logsmith: sink probe\n']);
    });

    test('contains diagnostic sink output failures', () {
      runWithAdapterDiagnosticSink(
        diagnosticSink: _ThrowingSink(),
        body: () {
          expect(
            () => writeFallbackDiagnostic('logsmith: contained probe'),
            returnsNormally,
          );
        },
      );
    });
  });

  group('native fallback diagnostics', () {
    test('writes adapter fallback diagnostics to native stderr', () async {
      final dir = Directory('.fallback_diagnostics_probe_$pid')..createSync();
      try {
        final probe = File('${dir.path}${Platform.pathSeparator}probe.dart');
        probe.writeAsStringSync(r'''
import 'package:logsmith/src/v2/fallback_diagnostics.dart';

void main() {
  writeFallbackDiagnostic('logsmith: native stderr probe');
}
''');

        final result = await Process.run('dart', [
          'run',
          probe.path,
        ], workingDirectory: Directory.current.path);

        expect(
          result.exitCode,
          0,
          reason: 'probe failed:\n${result.stdout}\n${result.stderr}',
        );
        expect(result.stderr, contains('logsmith: native stderr probe'));
        expect(result.stdout, isNot(contains('logsmith: native stderr probe')));
      } finally {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      }
    });
  });
}
