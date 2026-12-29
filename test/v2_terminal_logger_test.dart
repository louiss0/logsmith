import 'dart:async';
import 'dart:convert';

import 'package:logsmith/src/color.dart' show stripAnsi, TerminalCapabilities;
import 'package:logsmith/src/v2/terminal_logger.dart';
import 'package:logsmith/logsmith.dart';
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

final class TerminalRecordingSink extends RecordingSink
    implements TerminalCapabilities {
  @override
  bool get isTerminal => true;

  @override
  bool get supportsAnsiEscapes => true;
}

const testDarkTheme = Theme(
  name: 'test-dark',
  variant: ThemeVariant.dark,
  message: Style(fg: Color.ansi(1)),
  emphasized: Style(),
);
const testLightTheme = Theme(
  name: 'test-light',
  variant: ThemeVariant.light,
  message: Style(fg: Color.ansi(2)),
  emphasized: Style(),
);

List<int> osc11(String rgb) {
  final escape = String.fromCharCode(27);
  final backslash = String.fromCharCode(92);
  return utf8.encode('$escape]11;rgb:$rgb$escape$backslash');
}

({RecordingSink stdout, RecordingSink stderr}) captureTerminalOutput(
  void Function() body, {
  bool terminal = false,
  Stream<List<int>>? probeInput,
  Map<String, String>? colorEnvironment,
  void Function(Object error, StackTrace stackTrace)? onSinkError,
}) {
  final stdout = terminal ? TerminalRecordingSink() : RecordingSink();
  final stderr = terminal ? TerminalRecordingSink() : RecordingSink();
  runWithTerminalLoggerSinks(
    stdoutSink: stdout,
    stderrSink: stderr,
    probeInput: probeInput,
    colorEnvironment: colorEnvironment,
    onSinkError: onSinkError,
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

  group('TerminalLogger duration rendering', () {
    String renderDuration(Duration duration) {
      final captured = captureTerminalOutput(() {
        TerminalLogger.singleLine(
          colorMode: TerminalColorMode.never,
          stderrThreshold: null,
        ).info('elapsed', attrs: {'duration': duration});
      });
      return stripAnsi(captured.stdout.text);
    }

    test('renders durations as adaptive compact text across unit ranges', () {
      const cases = <(Duration, String)>[
        (Duration.zero, '0µs'),
        (Duration(microseconds: 1), '1µs'),
        (Duration(microseconds: 842), '842µs'),
        (Duration(microseconds: 999), '999µs'),
        (Duration(milliseconds: 1), '1ms'),
        (Duration(milliseconds: 12), '12ms'),
        (Duration(microseconds: 12500), '12.5ms'),
        (Duration(microseconds: 12345), '12.345ms'),
        (Duration(microseconds: 12346), '12.346ms'),
        (Duration(microseconds: 999999), '999.999ms'),
        (Duration(seconds: 1), '1s'),
        (Duration(microseconds: 1400000), '1.4s'),
        (Duration(microseconds: 1234567), '1.234s'),
        (Duration(microseconds: 59999999), '59.999s'),
        (Duration(seconds: 60), '1m 0s'),
        (Duration(seconds: 123), '2m 3s'),
        (Duration(seconds: 3840), '1h 4m'),
        (Duration(seconds: 3605), '1h 0m'),
        (Duration(hours: 26), '1d 2h'),
        (Duration(microseconds: -12500), '-12.5ms'),
      ];

      for (final (duration, expected) in cases) {
        expect(
          renderDuration(duration),
          endsWith('duration=$expected\n'),
          reason: '$duration should render as $expected',
        );
      }
    });

    test('renders durations nested in maps and iterables compactly', () {
      final captured = captureTerminalOutput(() {
        TerminalLogger.singleLine(
          colorMode: TerminalColorMode.never,
          stderrThreshold: null,
        ).info(
          'nested',
          attrs: {
            'timings': {'parse': const Duration(milliseconds: 12)},
            'samples': [
              const Duration(microseconds: 842),
              const Duration(seconds: 2),
            ],
          },
        );
      });

      final output = stripAnsi(captured.stdout.text);
      expect(output, contains('timings.parse=12ms'));
      expect(output, contains('samples=[842µs, 2s]'));
    });
  });

  group('TerminalLogger theme modes', () {
    setUp(resetTerminalLoggerProbeCacheForTesting);

    test('static mode uses the exact theme and skips active probing', () async {
      final input = StreamController<List<int>>();
      late TerminalLogger logger;
      final captured = captureTerminalOutput(
        () {
          logger = TerminalLogger.singleLine(
            theme: testLightTheme,
            themeMode: TerminalThemeMode.static,
            colorMode: TerminalColorMode.always,
          );
        },
        terminal: true,
        probeInput: input.stream,
        colorEnvironment: const {'COLORFGBG': '15;0'},
      );
      captured.stdout.writes.clear();

      logger.info('exact theme');
      await pumpEventQueue();

      final output = captured.stdout.text;
      expect(output, contains('[32mexact theme[0m'));
      expect(output, isNot(contains(']11;?')));
      unawaited(input.close());
    });

    test('passive mode is the default and skips active probing', () {
      final input = StreamController<List<int>>();
      final captured = captureTerminalOutput(
        () {
          TerminalLogger.singleLine(
            theme: testLightTheme,
            colorMode: TerminalColorMode.always,
          ).info('default passive');
        },
        terminal: true,
        probeInput: input.stream,
        colorEnvironment: const {'COLORFGBG': '0;15'},
      );

      final output = captured.stdout.text;
      expect(output, contains('[32mdefault passive[0m'));
      expect(output, isNot(contains(']11;?')));
      unawaited(input.close());
    });

    test('passive mode follows COLORFGBG without writing an OSC-11 probe', () {
      final input = StreamController<List<int>>();
      final captured = captureTerminalOutput(
        () {
          TerminalLogger.singleLine(
            theme: testLightTheme,
            themeMode: TerminalThemeMode.passive,
            colorMode: TerminalColorMode.always,
          ).info('passive light');
        },
        terminal: true,
        probeInput: input.stream,
        colorEnvironment: const {'COLORFGBG': '0;15'},
      );

      final output = captured.stdout.text;
      expect(output, contains('[32mpassive light[0m'));
      expect(output, isNot(contains(']11;?')));
      unawaited(input.close());
    });

    test(
      'adaptive mode buffers records until OSC-11 selects the light theme',
      () async {
        final input = StreamController<List<int>>();
        late TerminalLogger logger;
        final captured = captureTerminalOutput(
          () {
            logger = TerminalLogger.singleLine(
              theme: testLightTheme,
              themeMode: TerminalThemeMode.adaptive,
              colorMode: TerminalColorMode.always,
            );
          },
          terminal: true,
          probeInput: input.stream,
          colorEnvironment: const {},
        );
        captured.stdout.writes.clear();

        logger.info('first');
        logger.info('second');
        expect(captured.stdout.text, isEmpty);

        input.add(osc11('ffff/ffff/ffff'));
        await pumpEventQueue();

        final output = captured.stdout.text;
        expect(output, contains('[32mfirst[0m'));
        expect(output, contains('[32msecond[0m'));
        expect(output.indexOf('first'), lessThan(output.indexOf('second')));
        unawaited(input.close());
      },
    );

    test(
      'adaptive mode reuses one in-flight and process-lifetime probe result',
      () async {
        final input = StreamController<List<int>>();
        late TerminalLogger firstLogger;
        late TerminalLogger secondLogger;
        final captured = captureTerminalOutput(
          () {
            firstLogger = TerminalLogger.singleLine(
              theme: testLightTheme,
              themeMode: TerminalThemeMode.adaptive,
              colorMode: TerminalColorMode.always,
            );
            secondLogger = TerminalLogger.singleLine(
              theme: testLightTheme,
              themeMode: TerminalThemeMode.adaptive,
              colorMode: TerminalColorMode.always,
            );
          },
          terminal: true,
          probeInput: input.stream,
          colorEnvironment: const {},
        );
        expect(']11;?'.allMatches(captured.stdout.text), hasLength(1));

        firstLogger.info('first logger');
        secondLogger.info('second logger');
        input.add(osc11('ffff/ffff/ffff'));
        await pumpEventQueue();

        late TerminalLogger thirdLogger;
        runWithTerminalLoggerSinks(
          stdoutSink: captured.stdout,
          stderrSink: captured.stderr,
          probeInput: input.stream,
          colorEnvironment: const {},
          body: () {
            thirdLogger = TerminalLogger.singleLine(
              theme: testLightTheme,
              themeMode: TerminalThemeMode.adaptive,
              colorMode: TerminalColorMode.always,
            );
          },
        );
        thirdLogger.info('third logger');

        final output = captured.stdout.text;
        expect(']11;?'.allMatches(output), hasLength(1));
        expect(output, contains('\x1b[32mfirst logger\x1b[0m'));
        expect(output, contains('\x1b[32msecond logger\x1b[0m'));
        expect(output, contains('\x1b[32mthird logger\x1b[0m'));
        expect(
          output.indexOf('first logger'),
          lessThan(output.indexOf('second logger')),
        );
        unawaited(input.close());
      },
    );

    test('adaptive timeout falls back through COLORFGBG', () async {
      final input = StreamController<List<int>>();
      late TerminalLogger logger;
      final captured = captureTerminalOutput(
        () {
          logger = TerminalLogger.singleLine(
            theme: testDarkTheme,
            themeMode: TerminalThemeMode.adaptive,
            colorMode: TerminalColorMode.always,
          );
        },
        terminal: true,
        probeInput: input.stream,
        colorEnvironment: const {'COLORFGBG': '15;0'},
      );
      captured.stdout.writes.clear();

      logger.info('environment fallback');
      await Future<void>.delayed(const Duration(milliseconds: 70));

      expect(
        captured.stdout.text,
        contains('\x1b[31menvironment fallback\x1b[0m'),
      );
      unawaited(input.close());
    });

    test(
      'unpaired themes use the Catppuccin fallback instead of synthesis',
      () async {
        final input = StreamController<List<int>>();
        late TerminalLogger logger;
        final captured = captureTerminalOutput(
          () {
            logger = TerminalLogger.singleLine(
              theme: testDarkTheme,
              themeMode: TerminalThemeMode.adaptive,
              colorMode: TerminalColorMode.always,
            );
          },
          terminal: true,
          probeInput: input.stream,
          colorEnvironment: const {},
        );
        captured.stdout.writes.clear();

        logger.info('not synthesized');
        input.add(osc11('ffff/ffff/ffff'));
        await pumpEventQueue();

        final output = captured.stdout.text;
        expect(output, contains('not synthesized'));
        expect(output, isNot(contains('\x1b[31mnot synthesized\x1b[0m')));
        unawaited(input.close());
      },
    );

    test('adaptive timeout without COLORFGBG falls back to dark', () async {
      final input = StreamController<List<int>>();
      late TerminalLogger logger;
      final captured = captureTerminalOutput(
        () {
          logger = TerminalLogger.singleLine(
            theme: testDarkTheme,
            themeMode: TerminalThemeMode.adaptive,
            colorMode: TerminalColorMode.always,
          );
        },
        terminal: true,
        probeInput: input.stream,
        colorEnvironment: const {},
      );
      captured.stdout.writes.clear();

      logger.info('dark fallback');
      await Future<void>.delayed(const Duration(milliseconds: 70));

      expect(captured.stdout.text, contains('\x1b[31mdark fallback\x1b[0m'));
      unawaited(input.close());
    });

    test('fatal records bypass adaptation after draining buffered records', () {
      final input = StreamController<List<int>>();
      late TerminalLogger logger;
      final captured = captureTerminalOutput(
        () {
          logger = TerminalLogger.singleLine(
            theme: testLightTheme,
            themeMode: TerminalThemeMode.adaptive,
            colorMode: TerminalColorMode.always,
          );
        },
        terminal: true,
        probeInput: input.stream,
        colorEnvironment: const {},
      );
      captured.stdout.writes.clear();

      logger.info('before crash');
      expect(captured.stdout.text, isEmpty);
      logger.fatal('crash');

      final output = captured.stdout.text;
      expect(output, contains('before crash'));
      expect(output, contains('crash'));
      expect(output.indexOf('before crash'), lessThan(output.indexOf('crash')));
      unawaited(input.close());
    });

    test(
      'a full adaptive buffer drops the oldest record and reports it',
      () async {
        final input = StreamController<List<int>>();
        final errors = <Object>[];
        late TerminalLogger logger;
        final captured = captureTerminalOutput(
          () {
            logger = TerminalLogger.singleLine(
              theme: testLightTheme,
              themeMode: TerminalThemeMode.adaptive,
              colorMode: TerminalColorMode.always,
            );
          },
          terminal: true,
          probeInput: input.stream,
          colorEnvironment: const {},
          onSinkError: (error, _) => errors.add(error),
        );
        captured.stdout.writes.clear();

        for (var i = 0; i < 257; i++) {
          logger.info('record-$i');
        }
        expect(errors, hasLength(1));
        expect(errors.single.toString(), contains('dropped oldest record'));

        input.add(osc11('ffff/ffff/ffff'));
        await pumpEventQueue();

        final output = captured.stdout.text;
        expect(output, isNot(contains('record-0')));
        expect(output, contains('record-256'));
        unawaited(input.close());
      },
    );
  });

  group('TerminalLogger color modes', () {
    setUp(resetTerminalLoggerProbeCacheForTesting);

    test('auto disables styling and probing for machine consumers', () {
      final input = StreamController<List<int>>();
      final captured = captureTerminalOutput(
        () {
          TerminalLogger.singleLine(themeMode: TerminalThemeMode.adaptive)
              .info('machine output');
        },
        terminal: true,
        probeInput: input.stream,
        colorEnvironment: const {'AI_AGENT': '1'},
      );

      final output = captured.stdout.text;
      expect(output, contains('machine output'));
      expect(output, isNot(contains('\x1b[')));
      expect(output, isNot(contains(']11;?')));
      unawaited(input.close());
    });

    test('always forces styling without probing machine consumers', () {
      final input = StreamController<List<int>>();
      final captured = captureTerminalOutput(
        () {
          TerminalLogger.singleLine(
            themeMode: TerminalThemeMode.adaptive,
            colorMode: TerminalColorMode.always,
          ).info('forced output');
        },
        terminal: true,
        probeInput: input.stream,
        colorEnvironment: const {'AI_AGENT': '1'},
      );

      final output = captured.stdout.text;
      expect(output, contains('\x1b['));
      expect(output, contains('forced output'));
      expect(output, isNot(contains(']11;?')));
      unawaited(input.close());
    });

    test('never strips only SGR styling and preserves hyperlinks', () {
      final captured = captureTerminalOutput(
        () {
          TerminalLogger.singleLine(
            theme: testLightTheme,
            themeMode: TerminalThemeMode.static,
            colorMode: TerminalColorMode.never,
          ).info(
            'plain output',
            attrs: {'link': Uri.parse('https://example.com')},
          );
        },
        terminal: true,
        colorEnvironment: const {},
      );

      final output = captured.stdout.text;
      expect(output, contains('plain output'));
      final escape = String.fromCharCode(27);
      final backslash = String.fromCharCode(92);
      expect(
        output,
        contains('$escape]8;;https://example.com$escape$backslash'),
      );
      expect(output, isNot(contains('\x1b[32m')));
      expect(output, isNot(contains('\x1b[0m')));
    });
  });

  group('TerminalLogger terminal fallback', () {
    test('TERM=dumb forces ASCII borders over an explicit border theme', () {
      final captured = captureTerminalOutput(
        () {
          TerminalLogger.boxed(
            borderTheme: BorderTheme.double,
            themeMode: TerminalThemeMode.static,
            colorMode: TerminalColorMode.never,
          ).error('dumb terminal');
        },
        terminal: true,
        colorEnvironment: const {'TERM': 'dumb'},
      );

      final output = captured.stderr.text;
      expect(output, contains('+-  ERROR '));
      expect(output, contains('| dumb terminal'));
      expect(output, isNot(contains('╔')));
      expect(output, isNot(contains('║')));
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

    test('flattens deeply merged nested attrs from colliding layers', () {
      final captured = captureTerminalOutput(() {
        TerminalLogger.singleLine(stderrThreshold: null)
            .withAttrs({
              'db': {'host': 'db.internal', 'port': 5432},
            })
            .info(
              'query',
              attrs: {
                'db': {'port': 6000},
              },
            );
      });

      final output = stripAnsi(captured.stdout.text);
      expect(output, contains('db.host=db.internal'));
      expect(output, contains('db.port=6000'));
      expect(output, isNot(contains('db.port=5432')));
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
