import 'dart:async';
import 'dart:convert';

import 'package:logsmith/src/v2/machine_logger.dart';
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

final class ThrowingSink implements StringSink {
  @override
  void write(Object? obj) => throw StateError('write failed');

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      throw StateError('write failed');

  @override
  void writeCharCode(int charCode) => throw StateError('write failed');

  @override
  void writeln([Object? obj = '']) => throw StateError('write failed');
}

void main() {
  group('MachineLogger JSON output', () {
    test('writes compact JSON Lines to stdout in one sink write', () {
      final stdout = RecordingSink();
      final stderr = RecordingSink();

      runWithMachineLoggerSinks(
        stdoutSink: stdout,
        stderrSink: stderr,
        body: () {
          MachineLogger(name: 'billing')
              .info('invoice charged', attrs: {'amount': 19.99});
        },
      );

      expect(stderr.writes, isEmpty);
      expect(stdout.writes, hasLength(1));
      final frame = stdout.writes.single;
      expect(frame, endsWith('\n'));
      final line = frame.substring(0, frame.length - 1);
      expect(line, isNot(contains('\n')));

      final decoded = jsonDecode(line) as Map<String, Object?>;
      expect(decoded['level'], 'INFO');
      expect(decoded['levelValue'], 0);
      expect(decoded['time'], isA<String>());
      expect(decoded['message'], 'invoice charged');
      expect(decoded['name'], 'billing');
      expect(decoded['attrs'], {'amount': 19.99});
      expect(decoded.containsKey('error'), isFalse);
      expect(decoded.containsKey('stackTrace'), isFalse);
      expect(decoded.containsKey('caller'), isFalse);
      expect(decoded.containsKey('isolate'), isFalse);
    });

    test(
      'routes warning and above to stderr while preserving per-stream order',
      () {
        final stdout = RecordingSink();
        final stderr = RecordingSink();

        runWithMachineLoggerSinks(
          stdoutSink: stdout,
          stderrSink: stderr,
          body: () {
            final logger = MachineLogger();
            logger.info('first stdout');
            logger.warning('first stderr');
            logger.error('second stderr');
            logger.debug('second stdout');
          },
        );

        expect(stdout.writes, hasLength(2));
        expect(stderr.writes, hasLength(2));
        expect(
          (jsonDecode(stdout.writes[0]) as Map<String, Object?>)['message'],
          'first stdout',
        );
        expect(
          (jsonDecode(stdout.writes[1]) as Map<String, Object?>)['message'],
          'second stdout',
        );
        expect(
          (jsonDecode(stderr.writes[0]) as Map<String, Object?>)['message'],
          'first stderr',
        );
        expect(
          (jsonDecode(stderr.writes[1]) as Map<String, Object?>)['message'],
          'second stderr',
        );
        for (final write in [...stdout.writes, ...stderr.writes]) {
          expect(write, endsWith('\n'));
          expect(write.substring(0, write.length - 1), isNot(contains('\n')));
        }
      },
    );

    test(
      'supports a null stderr threshold and numeric custom-level routing',
      () {
        final stdout = RecordingSink();
        final stderr = RecordingSink();

        runWithMachineLoggerSinks(
          stdoutSink: stdout,
          stderrSink: stderr,
          body: () {
            final allStdout = MachineLogger(stderrThreshold: null);
            allStdout.fatal('fatal stays on stdout');

            final routed = MachineLogger(stderrThreshold: Level.warning);
            routed.log(const Level.custom(3, 'NOTICE'), 'below warning');
            routed.log(const Level.custom(4, 'WARNISH'), 'at warning');
          },
        );

        final stdoutMessages = stdout.writes
            .map(
              (write) => (jsonDecode(write) as Map<String, Object?>)['message'],
            )
            .toList();
        final stderrMessages = stderr.writes
            .map(
              (write) => (jsonDecode(write) as Map<String, Object?>)['message'],
            )
            .toList();
        expect(stdoutMessages, ['fatal stays on stdout', 'below warning']);
        expect(stderrMessages, ['at warning']);
      },
    );

    test(
      'validates jsonIndent and emits explicit multiline JSON when non-null',
      () {
        expect(
          () => MachineLogger(jsonIndent: -1),
          throwsA(
            isA<ArgumentError>().having(
              (error) => error.name,
              'name',
              'jsonIndent',
            ),
          ),
        );

        final stdout = RecordingSink();
        final stderr = RecordingSink();
        runWithMachineLoggerSinks(
          stdoutSink: stdout,
          stderrSink: stderr,
          body: () {
            MachineLogger(jsonIndent: 2).info('pretty', attrs: {'id': 7});
            MachineLogger(jsonIndent: 0).info('zero indent');
          },
        );

        expect(stdout.writes, hasLength(2));
        final pretty = stdout.writes[0];
        expect(pretty, endsWith('\n'));
        expect(pretty.substring(0, pretty.length - 1), contains('\n'));
        expect(pretty, contains('\n  "level"'));
        expect(jsonDecode(pretty), isA<Map<String, Object?>>());

        final zeroIndent = stdout.writes[1];
        expect(zeroIndent.substring(0, zeroIndent.length - 1), contains('\n'));
        expect(
          (jsonDecode(zeroIndent) as Map<String, Object?>)['message'],
          'zero indent',
        );
      },
    );

    test(
      'emits the stable schema with optional diagnostic and capture metadata',
      () {
        final stdout = RecordingSink();
        final stderr = RecordingSink();

        runWithMachineLoggerSinks(
          stdoutSink: stdout,
          stderrSink: stderr,
          body: () {
            MachineLogger(
              name: 'worker',
              captureCaller: true,
              captureIsolate: true,
            ).error('failed', error: const FormatException('bad input'));
          },
        );

        final decoded =
            jsonDecode(stderr.writes.single) as Map<String, Object?>;
        expect(
          decoded.keys,
          containsAll([
            'level',
            'levelValue',
            'time',
            'message',
            'name',
            'attrs',
            'error',
            'stackTrace',
            'caller',
            'isolate',
          ]),
        );
        expect(decoded['level'], 'ERROR');
        expect(decoded['levelValue'], 8);
        expect(decoded['time'], isA<String>());
        expect(DateTime.parse(decoded['time']! as String).isUtc, isTrue);
        expect(decoded['message'], 'failed');
        expect(decoded['name'], 'worker');
        expect(decoded['attrs'], isEmpty);
        expect(decoded['error'], contains('bad input'));
        expect(decoded['stackTrace'], isA<String>());
        expect(
          decoded['caller'],
          matches(RegExp(r'v2_machine_logger_test\.dart:\d+:\d+')),
        );

        final isolate = decoded['isolate']! as Map<String, Object?>;
        expect(isolate['id'], isA<int>());
        expect(isolate.keys, everyElement(isIn(['id', 'vmId', 'name'])));
      },
    );

    test('normalizes the structured closed value set', () {
      final stdout = RecordingSink();
      final stderr = RecordingSink();
      final date = DateTime.utc(2026, 1, 2, 3, 4, 5, 6, 7);
      final uri = Uri.parse('https://example.test/path?q=1');

      runWithMachineLoggerSinks(
        stdoutSink: stdout,
        stderrSink: stderr,
        body: () {
          MachineLogger().info(
            'normalized',
            attrs: {
              'nullValue': null,
              'date': date,
              'duration': const Duration(microseconds: 123456),
              'uri': uri,
              'nan': double.nan,
              'infinity': double.infinity,
              'negativeInfinity': double.negativeInfinity,
              'nested': {
                'values': [1, null, true, date],
              },
            },
          );
        },
      );

      final decoded = jsonDecode(stdout.writes.single) as Map<String, Object?>;
      expect(decoded['attrs'], {
        'nullValue': null,
        'date': '2026-01-02T03:04:05.006007Z',
        'duration': 123456,
        'uri': 'https://example.test/path?q=1',
        'nan': 'NaN',
        'infinity': 'Infinity',
        'negativeInfinity': '-Infinity',
        'nested': {
          'values': [1, null, true, '2026-01-02T03:04:05.006007Z'],
        },
      });
    });

    test('keeps compact output plain and physically one line even for control text', () {
      final stdout = RecordingSink();
      final stderr = RecordingSink();

      runWithMachineLoggerSinks(
        stdoutSink: stdout,
        stderrSink: stderr,
        body: () {
          MachineLogger().info(
            'first\nsecond \x1b[31mred\x1b[0m \x1b]8;;https://example.test\x07link\x1b]8;;\x07',
            attrs: {'newline': 'a\nb', 'ansi': '\x1b[32mgreen'},
          );
        },
      );

      expect(stdout.writes, hasLength(1));
      final frame = stdout.writes.single;
      expect(frame, endsWith('\n'));
      final line = frame.substring(0, frame.length - 1);
      expect(line, isNot(contains('\n')));
      expect(line, isNot(contains('\x1b')));
      expect(line, isNot(contains('\x07')));

      final decoded = jsonDecode(line) as Map<String, Object?>;
      expect(decoded['message'], contains('first\nsecond'));
      expect((decoded['attrs']! as Map<String, Object?>)['newline'], 'a\nb');
    });

    test('withAttrs preserves output configuration and applies shared attr precedence', () {
      final stdout = RecordingSink();
      final stderr = RecordingSink();

      runWithMachineLoggerSinks(
        stdoutSink: stdout,
        stderrSink: stderr,
        body: () {
          final base = MachineLogger(
            jsonIndent: 2,
            stderrThreshold: null,
            zoneAttrs: {'request_id': #requestId},
          );
          final derived = base.withAttrs({
            'service': 'billing',
            'shared': 'persistent',
          });

          runZoned(() {
            base.info('base');
            derived.warning('derived', attrs: {'shared': 'call-site'});
          }, zoneValues: {#requestId: 'r-1'});
        },
      );

      expect(stderr.writes, isEmpty);
      expect(stdout.writes, hasLength(2));
      expect(stdout.writes[1], contains('\n  "level"'));

      final baseDecoded = jsonDecode(stdout.writes[0]) as Map<String, Object?>;
      final derivedDecoded =
          jsonDecode(stdout.writes[1]) as Map<String, Object?>;
      expect(baseDecoded['attrs'], {'request_id': 'r-1'});
      expect(derivedDecoded['level'], 'WARN');
      expect(derivedDecoded['attrs'], {
        'request_id': 'r-1',
        'service': 'billing',
        'shared': 'call-site',
      });
    });

    test('deeply merges colliding nested maps in emitted JSON attrs', () {
      final stdout = RecordingSink();
      final stderr = RecordingSink();

      runWithMachineLoggerSinks(
        stdoutSink: stdout,
        stderrSink: stderr,
        body: () {
          MachineLogger(stderrThreshold: null)
              .withAttrs({
                'db': {
                  'host': 'db.internal',
                  'pool': {'min': 1, 'max': 8},
                },
              })
              .info(
                'query',
                attrs: {
                  'db': {
                    'pool': {'max': 16},
                  },
                },
              );
        },
      );

      expect(stderr.writes, isEmpty);
      final decoded = jsonDecode(stdout.writes.single) as Map<String, Object?>;
      expect(decoded['attrs'], {
        'db': {
          'host': 'db.internal',
          'pool': {'min': 1, 'max': 16},
        },
      });
    });

    test(
      'contains output failures and reports a fallback diagnostic to stderr',
      () {
        final stderr = RecordingSink();

        runWithMachineLoggerSinks(
          stdoutSink: ThrowingSink(),
          stderrSink: stderr,
          body: () {
            expect(() => MachineLogger().info('dropped'), returnsNormally);
          },
        );

        expect(stderr.text, contains('logsmith: machine output failed'));
      },
    );

    test('invalid attrs remain programmer errors and produce no output', () {
      final stdout = RecordingSink();
      final stderr = RecordingSink();

      runWithMachineLoggerSinks(
        stdoutSink: stdout,
        stderrSink: stderr,
        body: () {
          expect(
            () => MachineLogger().info('bad', attrs: {'bad': Object()}),
            throwsArgumentError,
          );
        },
      );

      expect(stdout.writes, isEmpty);
      expect(stderr.writes, isEmpty);
    });
  });

  group('MachineLogger logfmt output', () {
    test('writes a plain logfmt event to stdout in one sink write', () {
      final stdout = RecordingSink();
      final stderr = RecordingSink();

      runWithMachineLoggerSinks(
        stdoutSink: stdout,
        stderrSink: stderr,
        body: () {
          MachineLogger.logfmt(name: 'billing')
              .info('invoice charged', attrs: {'amount': 19.99});
        },
      );

      expect(stderr.writes, isEmpty);
      expect(stdout.writes, hasLength(1));
      final frame = stdout.writes.single;
      expect(frame, endsWith('\n'));
      final line = frame.substring(0, frame.length - 1);
      expect(line, isNot(contains('\n')));
      expect(
        line,
        matches(
          RegExp(
            r'^level=INFO levelValue=0 time=\S+ '
            r'message="invoice charged" name=billing attrs\.amount=19\.99$',
          ),
        ),
      );
    });

    test('uses visual continuations for newline-containing strings only', () {
      final stdout = RecordingSink();
      final stderr = RecordingSink();
      final newline = String.fromCharCode(10);
      final backslash = String.fromCharCode(92);

      runWithMachineLoggerSinks(
        stdoutSink: stdout,
        stderrSink: stderr,
        body: () {
          MachineLogger.logfmt().info(
            'first${newline}second',
            attrs: {
              'newline': 'a${newline}b',
              'literalBackslashN': 'literal${backslash}nvalue',
            },
          );
        },
      );

      final frame = stdout.writes.single;
      expect(frame, endsWith('\n'));
      expect(frame, contains('message="first$newline  │ second"'));
      expect(frame, contains('attrs.newline="a$newline  │ b"'));
      expect(
        frame,
        contains(
          'attrs.literalBackslashN="literal$backslash$backslash'
          'nvalue"',
        ),
      );
    });

    test('flattens attrs and preserves null, list, empty-map, and quoting behavior', () {
      final stdout = RecordingSink();
      final stderr = RecordingSink();
      final tab = String.fromCharCode(9);
      final backslash = String.fromCharCode(92);

      runWithMachineLoggerSinks(
        stdoutSink: stdout,
        stderrSink: stderr,
        body: () {
          final logger = MachineLogger.logfmt();
          logger.info(
            'structured',
            attrs: {
              'nested': {
                'count': 2,
                'ok': true,
                'empty': <String, Object?>{},
                'nothing': null,
              },
              'items': [
                null,
                'a b',
                {'x': 1},
              ],
              'nothing': null,
              'emptyMap': <String, Object?>{},
              'emptyList': <Object?>[],
              'tab': 'a${tab}b',
              'path': 'C:${backslash}tmp',
            },
          );
          logger.debug('no attrs');
        },
      );

      expect(stdout.writes, hasLength(2));
      final structured = stdout.writes[0];
      for (final fragment in [
        'attrs.nested.count=2',
        'attrs.nested.ok=true',
        'attrs.nested.empty={}',
        'attrs.nested.nothing=null',
        r'attrs.items="[null,\"a b\",{\"x\":1}]"',
        'attrs.nothing=null',
        'attrs.emptyMap={}',
        'attrs.emptyList=[]',
        r'attrs.tab="a\tb"',
        r'attrs.path="C:\\tmp"',
      ]) {
        expect(structured, contains(fragment));
      }

      final withoutAttrs = stdout.writes[1];
      expect(withoutAttrs, contains('message="no attrs"'));
      expect(withoutAttrs, isNot(contains('attrs=')));
      expect(withoutAttrs, isNot(contains(' attrs.')));
    });

    test('emits custom level names and values with numeric stderr routing', () {
      final stdout = RecordingSink();
      final stderr = RecordingSink();

      runWithMachineLoggerSinks(
        stdoutSink: stdout,
        stderrSink: stderr,
        body: () {
          final logger = MachineLogger.logfmt(stderrThreshold: Level.warning);
          logger.log(const Level.custom(3, 'NOTICE'), 'below warning');
          logger.log(const Level.custom(4, 'WARNISH'), 'at warning');
          MachineLogger.logfmt(stderrThreshold: null).fatal('all stdout');
        },
      );

      expect(stdout.writes, hasLength(2));
      expect(stderr.writes, hasLength(1));
      expect(stdout.writes[0], contains('level=NOTICE levelValue=3'));
      expect(stderr.writes[0], contains('level=WARNISH levelValue=4'));
      expect(stdout.writes[1], contains('level=FATAL levelValue=12'));
      for (final write in [...stdout.writes, ...stderr.writes]) {
        expect(write, endsWith('\n'));
      }
    });

    test(
      'includes capture metadata, zone attrs, and derived persistent attrs',
      () {
        final stdout = RecordingSink();
        final stderr = RecordingSink();
        final newline = String.fromCharCode(10);

        runWithMachineLoggerSinks(
          stdoutSink: stdout,
          stderrSink: stderr,
          body: () {
            final logger = MachineLogger.logfmt(
              name: 'worker',
              captureCaller: true,
              captureIsolate: true,
              zoneAttrs: {'request_id': #requestId},
            );
            final derived = logger.withAttrs({
              'service': 'billing',
              'shared': 'persistent',
            });

            runZoned(() {
              derived.error(
                'failed',
                error: const FormatException('bad input'),
                attrs: {'shared': 'call-site'},
              );
            }, zoneValues: {#requestId: 'r-1'});
          },
        );

        expect(stdout.writes, isEmpty);
        expect(stderr.writes, hasLength(1));
        final frame = stderr.writes.single;
        for (final fragment in [
          'level=ERROR levelValue=8',
          'message=failed',
          'name=worker',
          'attrs.request_id=r-1',
          'attrs.service=billing',
          'attrs.shared=call-site',
          'error="FormatException: bad input"',
          'stackTrace="',
          'caller=',
          'isolate.id=',
        ]) {
          expect(frame, contains(fragment));
        }
        expect(frame, contains('$newline  │ '));
      },
    );

    test(
      'uses shared structured normalization and escapes terminal controls',
      () {
        final stdout = RecordingSink();
        final stderr = RecordingSink();
        final escape = String.fromCharCode(27);
        final bell = String.fromCharCode(7);
        final date = DateTime.utc(2026, 1, 2, 3, 4, 5, 6, 7);

        runWithMachineLoggerSinks(
          stdoutSink: stdout,
          stderrSink: stderr,
          body: () {
            MachineLogger.logfmt().info(
              'plain $escape[31mred$escape[0m',
              attrs: {
                'date': date,
                'duration': const Duration(microseconds: 123456),
                'uri': Uri.parse('https://example.test/path?q=1'),
                'nan': double.nan,
                'infinity': double.infinity,
                'negativeInfinity': double.negativeInfinity,
                'osc': '$escape]8;;https://example.test${bell}link',
              },
            );
          },
        );

        final frame = stdout.writes.single;
        for (final fragment in [
          'attrs.date=2026-01-02T03:04:05.006007Z',
          'attrs.duration=123456',
          'attrs.uri="https://example.test/path?q=1"',
          'attrs.nan=NaN',
          'attrs.infinity=Infinity',
          'attrs.negativeInfinity=-Infinity',
        ]) {
          expect(frame, contains(fragment));
        }
        expect(frame, isNot(contains(escape)));
        expect(frame, isNot(contains(bell)));
      },
    );

    test(
      'contains logfmt output failures with a stderr fallback diagnostic',
      () {
        final stderr = RecordingSink();

        runWithMachineLoggerSinks(
          stdoutSink: ThrowingSink(),
          stderrSink: stderr,
          body: () {
            expect(
              () => MachineLogger.logfmt().info('dropped'),
              returnsNormally,
            );
          },
        );

        expect(stderr.text, contains('logsmith: machine output failed'));
      },
    );
  });
}
