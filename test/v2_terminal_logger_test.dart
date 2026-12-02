import 'dart:async';

import 'package:logsmith/logsmith.dart' show stripAnsi;
import 'package:logsmith/src/v2/terminal_logger.dart';
import 'package:logsmith/v2.dart';
import 'package:test/test.dart';

final class RecordingSink implements StringSink {
  final writes = <String>[];

  String get text => writes.join();

  @override
  void write(Object? obj) => writes.add('$obj');

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {
    writes.add(objects.map((object) => '$object').join(separator));
  }

  @override
  void writeCharCode(int charCode) => writes.add(String.fromCharCode(charCode));

  @override
  void writeln([Object? obj = '']) => writes.add('$obj\n');
}

({RecordingSink stdout, RecordingSink stderr}) captureTerminalOutput(
  void Function() body,
) {
  final stdout = RecordingSink();
  final stderr = RecordingSink();
  runWithTerminalLoggerSinks(
    stdoutSink: stdout,
    stderrSink: stderr,
    body: body,
  );
  return (stdout: stdout, stderr: stderr);
}

void main() {
  group('TerminalLogger rendering kinds', () {
    test('singleLine emits human-oriented text to stdout', () {
      final captured = captureTerminalOutput(() {
        TerminalLogger.singleLine(name: 'billing')
            .info('invoice charged', attrs: {'amount': 19.99});
      });

      expect(captured.stderr.text, isEmpty);
      expect(
        stripAnsi(captured.stdout.text),
        matches(
          r'^ INFO  in billing \S+ invoice charged with amount=19\.99\n$',
        ),
      );
    });

    test('singleLine escapes embedded newlines into one physical line', () {
      final captured = captureTerminalOutput(() {
        TerminalLogger.singleLine().info(
          'hello\nworld',
          attrs: {'value': 'a\nb'},
        );
      });

      final output = stripAnsi(captured.stdout.text);
      expect(output.trimRight().split('\n'), hasLength(1));
      expect(output, contains(r'hello\nworld'));
      expect(output, contains(r'value=a\nb'));
    });

    test('multiline preserves newlines with continuation indent', () {
      final captured = captureTerminalOutput(() {
        TerminalLogger.multiline(name: 'svc').warning(
          'hello\nworld',
          attrs: {
            'nested': {'value': 'a\nb'},
          },
        );
      });

      final lines = stripAnsi(captured.stderr.text).trimRight().split('\n');
      expect(lines.first, matches(r'^ WARN  in svc \S+ hello$'));
      expect(lines.sublist(1), [
        '  │ world',
        '  │ with',
        '  │ nested.value=a',
        '  │ b',
      ]);
    });

    test('boxed renders a heading frame and honors explicit border glyphs', () {
      final captured = captureTerminalOutput(() {
        TerminalLogger.boxed(
          name: 'svc',
          borderTheme: BorderTheme.ascii,
        ).error('hello');
      });

      final lines = stripAnsi(captured.stderr.text).trimRight().split('\n');
      expect(lines.first, startsWith('+-  ERROR  in svc '));
      expect(lines.any((line) => line.startsWith('| hello')), isTrue);
      expect(lines.last, startsWith('+'));
      expect(lines.last, endsWith('+'));
      expect(lines.map((line) => line.length).toSet(), hasLength(1));
    });
  });

  group('TerminalLogger widths', () {
    test(
      'singleLine truncates messages and scalar attrs to 120 cells by default',
      () {
        final message = 'm' * 121;
        final value = 'v' * 121;
        final captured = captureTerminalOutput(() {
          TerminalLogger.singleLine().info(message, attrs: {'long': value});
        });

        final output = stripAnsi(captured.stdout.text);
        expect(output, contains('${'m' * 119}…'));
        expect(output, contains('long=${'v' * 119}…'));
        expect(output, isNot(contains('m' * 120)));
        expect(output, isNot(contains('v' * 120)));
      },
    );

    test('singleLine null widths are unlimited', () {
      final message = 'm' * 150;
      final value = 'v' * 150;
      final captured = captureTerminalOutput(() {
        TerminalLogger.singleLine(
          maxMessageWidth: null,
          maxValueWidth: null,
        ).info(message, attrs: {'long': value});
      });

      final output = stripAnsi(captured.stdout.text);
      expect(output, contains(message));
      expect(output, contains('long=$value'));
      expect(output, isNot(contains('…')));
    });

    test('multiline and boxed default widths are unlimited', () {
      final message = 'm' * 150;
      final value = 'v' * 150;
      final captured = captureTerminalOutput(() {
        TerminalLogger.multiline().info(message, attrs: {'long': value});
        TerminalLogger.boxed().info(message, attrs: {'long': value});
      });

      final output = stripAnsi(captured.stdout.text);
      expect(output, contains(message));
      expect(output, contains('long=$value'));
      expect(output, isNot(contains('…')));
    });

    test('configured widths reject nonpositive values', () {
      expect(
        () => TerminalLogger.singleLine(maxMessageWidth: 0),
        throwsArgumentError,
      );
      expect(
        () => TerminalLogger.singleLine(maxValueWidth: 0),
        throwsArgumentError,
      );
      expect(
        () => TerminalLogger.multiline(maxMessageWidth: -1),
        throwsArgumentError,
      );
      expect(
        () => TerminalLogger.boxed(maxValueWidth: -1),
        throwsArgumentError,
      );
    });

    test('widths do not truncate error text or stack traces', () {
      final errorText = 'e' * 150;
      final stackText = 's' * 150;
      final captured = captureTerminalOutput(() {
        TerminalLogger.singleLine(maxMessageWidth: 10, maxValueWidth: 10).info(
          'failed',
          error: StateError(errorText),
          stackTrace: StackTrace.fromString(stackText),
        );
      });

      final output = stripAnsi(captured.stdout.text);
      expect(output, contains(errorText));
      expect(output, contains(stackText));
    });
  });

  group('TerminalLogger stream routing', () {
    test('routes warning and above to stderr by default', () {
      final captured = captureTerminalOutput(() {
        final logger = TerminalLogger.singleLine();
        logger.info('stdout info');
        logger.warning('stderr warning');
        logger.error('stderr error');
      });

      expect(stripAnsi(captured.stdout.text), contains('stdout info'));
      expect(stripAnsi(captured.stdout.text), isNot(contains('stderr')));
      expect(stripAnsi(captured.stderr.text), contains('stderr warning'));
      expect(stripAnsi(captured.stderr.text), contains('stderr error'));
      expect(stripAnsi(captured.stderr.text), isNot(contains('stdout info')));
    });

    test('null stderrThreshold keeps every record on stdout', () {
      final captured = captureTerminalOutput(() {
        TerminalLogger.singleLine(stderrThreshold: null).fatal('fatal output');
      });

      expect(stripAnsi(captured.stdout.text), contains('fatal output'));
      expect(captured.stderr.text, isEmpty);
    });

    test('custom thresholds route levels numerically', () {
      final captured = captureTerminalOutput(() {
        final logger = TerminalLogger.singleLine(
          stderrThreshold: const Level.custom(5, 'CUTOFF'),
        );
        logger.log(const Level.custom(4, 'BELOW'), 'below cutoff');
        logger.log(const Level.custom(5, 'AT'), 'at cutoff');
        logger.log(const Level.custom(6, 'ABOVE'), 'above cutoff');
      });

      expect(stripAnsi(captured.stdout.text), contains('below cutoff'));
      expect(stripAnsi(captured.stdout.text), isNot(contains('at cutoff')));
      expect(stripAnsi(captured.stderr.text), contains('at cutoff'));
      expect(stripAnsi(captured.stderr.text), contains('above cutoff'));
      expect(stripAnsi(captured.stderr.text), isNot(contains('below cutoff')));
    });
  });

  group('TerminalLogger metadata and immutable derivation', () {
    test(
      'captureCaller and captureIsolate metadata appear in terminal text',
      () {
        final captured = captureTerminalOutput(() {
          TerminalLogger.singleLine(
            captureCaller: true,
            captureIsolate: true,
          ).info('captured');
        });

        final output = stripAnsi(captured.stdout.text);
        expect(output, contains('v2_terminal_logger_test.dart'));
        expect(RegExp(r'on \S*#\d+').hasMatch(output), isTrue);
      },
    );

    test('zone, earlier persistent, later persistent, and call-site attrs follow precedence', () {
      final captured = captureTerminalOutput(() {
        final logger =
            TerminalLogger.singleLine(
                  zoneAttrs: {'shared': #shared, 'zone_only': #zoneOnly},
                )
                .withAttrs({'shared': 'early', 'chain': 'early'})
                .withAttrs({'shared': 'later', 'chain': 'later'});

        runZoned(
          () => logger.info('zoned', attrs: {'shared': 'call'}),
          zoneValues: {#shared: 'zone', #zoneOnly: 'zone-value'},
        );
      });

      final output = stripAnsi(captured.stdout.text);
      expect(output, contains('shared=call'));
      expect(output, contains('chain=later'));
      expect(output, contains('zone_only=zone-value'));
      expect(output, isNot(contains('shared=zone')));
      expect(output, isNot(contains('shared=early')));
      expect(output, isNot(contains('chain=early')));
    });

    test(
      'withAttrs preserves rendering kind and constructor configuration',
      () {
        final captured = captureTerminalOutput(() {
          final parent = TerminalLogger.boxed(
            name: 'worker',
            borderTheme: BorderTheme.ascii,
            stderrThreshold: null,
            maxMessageWidth: 12,
            maxValueWidth: 12,
          );
          final child = parent.withAttrs({'request_id': 'r-1'});

          child.fatal('derived message');
          parent.fatal('parent message');
        });

        final output = stripAnsi(captured.stdout.text);
        expect(captured.stderr.text, isEmpty);
        expect(output, contains('request_id=r-1'));
        expect(output, contains('derived mes…'));
        expect(output, contains('parent mess…'));
        final frames = output.trimRight().split('\n');
        expect(frames.first, startsWith('+-  FATAL  in worker '));
        expect(output, isNot(contains('╭')));
      },
    );

    test('withAttrs does not mutate the parent logger attrs', () {
      final captured = captureTerminalOutput(() {
        final parent = TerminalLogger.singleLine();
        parent.withAttrs({'derived': true}).info('child');
        parent.info('parent');
      });

      final output = stripAnsi(captured.stdout.text);
      expect(output, contains('child with derived=true'));
      expect(output, contains('parent\n'));
      expect(output, isNot(contains('parent with derived=true')));
    });
  });
}
