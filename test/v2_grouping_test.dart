import 'dart:convert';

import 'package:logsmith/logsmith.dart';
import 'package:logsmith/src/v2/machine_logger.dart'
    show runWithMachineLoggerSinks;
import 'package:logsmith/src/v2/terminal_logger.dart'
    show runWithTerminalLoggerSinks;
import 'package:test/test.dart';

void main() {
  group('namespace-context grouping', () {
    test('withGroup nests future call-site attrs under its path', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add, name: 'app');
      final grouped = log.withGroup('db');

      expect(grouped, isA<GroupedLogger>());
      expect(grouped.name, 'app');

      grouped.info('query complete', attrs: {'rows': 3});

      expect(records.single.name, 'app');
      expect(records.single.attrs, {
        'db': {'rows': 3},
      });
    });

    test('withGroup nests future persistent attrs under its path', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add, name: 'app');
      final grouped = log.withGroup('db').withAttrs({
        'host': 'db.internal',
        'port': 5432,
      });

      expect(grouped, isA<GroupedLogger>());
      grouped.info('query complete', attrs: {'rows': 3});

      expect(records.single.attrs, {
        'db': {'host': 'db.internal', 'port': 5432, 'rows': 3},
      });
    });

    test('nested group contexts compose deeper paths in order', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add, name: 'app');
      final nested = log.withGroup('db').withGroup('replica');

      expect(nested, isA<GroupedLogger>());
      nested.info('read', attrs: {'lag_ms': 4});
      nested.withAttrs({'region': 'eu'}).info('write');

      expect(records[0].attrs, {
        'db': {
          'replica': {'lag_ms': 4},
        },
      });
      expect(records[1].attrs, {
        'db': {
          'replica': {'region': 'eu'},
        },
      });
    });

    test('grouping composes through a Logger-typed reference', () {
      final records = <Record>[];
      final Logger log = CallbackLogger(records.add).withGroup('db');

      final nested = log.withGroup('replica');
      nested.info('read', attrs: {'rows': 1});

      expect(nested, isA<GroupedLogger>());
      expect(records.single.attrs, {
        'db': {
          'replica': {'rows': 1},
        },
      });
    });

    test('original logger and independent grouped loggers are unaffected', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add, name: 'app');
      final db = log.withGroup('db');
      final http = log.withGroup('http');

      log.info('root', attrs: {'root': true});
      db.info('db event', attrs: {'rows': 1});
      http.info('http event', attrs: {'status': 200});
      log.info('root again', attrs: {'root': true});

      expect(records[0].attrs, {'root': true});
      expect(records[1].attrs, {
        'db': {'rows': 1},
      });
      expect(records[2].attrs, {
        'http': {'status': 200},
      });
      expect(records[3].attrs, {'root': true});
    });

    test('grouped logger with no attrs does not invent an empty group map', () {
      final records = <Record>[];
      final grouped = CallbackLogger(records.add).withGroup('db');

      grouped.info('no attrs');

      expect(records.single.attrs, isEmpty);
    });
  });

  group('one-shot groupAttrs helper', () {
    test('nests one attrs object without affecting future attrs', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add).withAttrs({'service': 'api'});

      log.info(
        'query complete',
        attrs: groupAttrs('db', {
          'rows': 3,
          'replica': {'lag_ms': 2},
        }),
      );
      log.info('later event', attrs: {'ok': true});

      expect(records[0].attrs, {
        'service': 'api',
        'db': {
          'rows': 3,
          'replica': {'lag_ms': 2},
        },
      });
      expect(records[1].attrs, {'service': 'api', 'ok': true});
    });

    test('returns an immutable normalized nested-map snapshot', () {
      final attrs = groupAttrs('db', {
        'rows': 3,
        'pool': {'min': 1},
      });

      expect(attrs, {
        'db': {
          'rows': 3,
          'pool': {'min': 1},
        },
      });
      expect(() => attrs['extra'] = true, throwsUnsupportedError);
      expect(
        () => (attrs['db']! as Map)['extra'] = true,
        throwsUnsupportedError,
      );
    });

    test('one-shot helper deep-merges over existing attrs', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add).withAttrs({
        'db': {
          'host': 'db.internal',
          'pool': {'min': 1, 'max': 8},
        },
      });

      log.info(
        'query complete',
        attrs: groupAttrs('db', {
          'pool': {'max': 16},
          'rows': 3,
        }),
      );

      expect(records.single.attrs, {
        'db': {
          'host': 'db.internal',
          'pool': {'min': 1, 'max': 16},
          'rows': 3,
        },
      });
    });

    test('validates attrs eagerly and rejects the reserved logsmith label', () {
      expect(() => groupAttrs('db', {'bad': Object()}), throwsArgumentError);
      expect(() => groupAttrs('logsmith', {'x': 1}), throwsArgumentError);
    });
  });

  group('deep merge and collision semantics', () {
    test('grouped persistent and call-site attrs deep-merge recursively', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add).withGroup('db').withAttrs({
        'host': 'db.internal',
        'pool': {'min': 1, 'max': 8},
      });

      log.info(
        'query complete',
        attrs: {
          'port': 6000,
          'pool': {'max': 16},
        },
      );

      expect(records.single.attrs, {
        'db': {
          'host': 'db.internal',
          'port': 6000,
          'pool': {'min': 1, 'max': 16},
        },
      });
    });

    test(
      'grouping deep-merges with attrs already present on the inner logger',
      () {
        final records = <Record>[];
        final log = CallbackLogger(records.add)
            .withAttrs({
              'db': {'host': 'db.internal', 'port': 5432},
              'service': 'api',
            })
            .withGroup('db');

        log.info('query complete', attrs: {'port': 6000});

        expect(records.single.attrs, {
          'service': 'api',
          'db': {'host': 'db.internal', 'port': 6000},
        });
      },
    );

    test('scalars, explicit nulls, and mixed map collisions later-win', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add).withGroup('db').withAttrs({
        'host': 'db.internal',
        'pool': {'min': 1},
        'mode': 'primary',
        'nullable': 'present',
      });

      log.info('first', attrs: {'host': 'replica.internal', 'mode': null});
      log.info('second', attrs: {'pool': 'disabled', 'nullable': null});

      expect(records[0].attrs, {
        'db': {
          'host': 'replica.internal',
          'pool': {'min': 1},
          'mode': null,
          'nullable': 'present',
        },
      });
      expect(records[1].attrs, {
        'db': {
          'host': 'db.internal',
          'pool': 'disabled',
          'mode': 'primary',
          'nullable': null,
        },
      });
      expect(
        (records[1].attrs['db']! as Map).containsKey('nullable'),
        isTrue,
        reason: 'explicit null stays distinct from absence',
      );
      expect((records[1].attrs['db']! as Map).containsKey('missing'), isFalse);
    });

    test('nested group paths deep-merge colliding maps in order', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add)
          .withGroup('db')
          .withGroup('replica')
          .withAttrs({
            'pool': {'min': 1},
          });

      log.info(
        'read',
        attrs: {
          'pool': {'max': 4},
          'lag_ms': 2,
        },
      );

      expect(records.single.attrs, {
        'db': {
          'replica': {
            'pool': {'min': 1, 'max': 4},
            'lag_ms': 2,
          },
        },
      });
    });

    test('invalid grouped attrs fail at the call boundary', () {
      final log = CallbackLogger((_) {}).withGroup('db');

      expect(
        () => log.info('bad', attrs: {'bad': Object()}),
        throwsArgumentError,
      );
      expect(() => log.withAttrs({'bad': Object()}), throwsArgumentError);
    });
  });

  group('reserved logsmith namespace', () {
    test('rejects the reserved logsmith group label at every depth', () {
      final log = CallbackLogger((_) {});

      expect(() => log.withGroup('logsmith'), throwsArgumentError);
      expect(() => groupAttrs('logsmith', {'x': 1}), throwsArgumentError);
      expect(
        () => log.withGroup('db').withGroup('logsmith'),
        throwsArgumentError,
      );
    });

    test('grouping attrs are nested beneath the path and never replace top-level logsmith', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add).withGroup('db').withAttrs({
        'logsmith': {
          'timer': {'id': 'forged'},
        },
        'host': 'db.internal',
      });

      log.info('ordinary', attrs: {'rows': 3});

      expect(records.single.attrs, {
        'db': {
          'logsmith': {
            'timer': {'id': 'forged'},
          },
          'host': 'db.internal',
          'rows': 3,
        },
      });
      expect(records.single.attrs.containsKey('logsmith'), isFalse);
    });

    test(
      'top-level logsmith is reserved system structure and stays top-level',
      () {
        final records = <Record>[];
        final log = CallbackLogger(records.add).withGroup('db');

        log.info(
          'system payload',
          attrs: {
            'logsmith': {
              'scope': {'id': 'scope-1'},
            },
            'rows': 3,
          },
        );

        expect(records.single.attrs, {
          'db': {'rows': 3},
          'logsmith': {
            'scope': {'id': 'scope-1'},
          },
        });
      },
    );
  });

  group('timer capability delegation', () {
    test('grouped timer emits lifecycle records with grouped attrs and top-level timer payload', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        CallbackLogger(records.add, name: 'app'),
        timeSource: time,
      );
      final grouped = timed.withGroup('db');

      final handle = grouped.startTimer('query', attrs: {'route': '/orders'});
      time.advance(const Duration(milliseconds: 12));
      handle.end(attrs: {'rows': 3});

      expect(records, hasLength(2));
      final start = records[0];
      expect(start.name, 'app');
      expect(start.level, Level.info);
      expect(start.attrs, {
        'db': {'route': '/orders'},
        'logsmith': {
          'timer': {'id': 'timer-1', 'label': 'query', 'phase': 'start'},
        },
      });
      final end = records[1];
      expect(end.level, Level.success);
      expect(end.attrs, {
        'db': {'route': '/orders', 'rows': 3},
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'query',
            'phase': 'end',
            'outcome': 'success',
            'duration': const Duration(milliseconds: 12),
          },
        },
      });
    });

    test('grouped persistent attrs and nested paths apply to timer lifecycle records', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final grouped = timed.withGroup('db').withGroup('replica').withAttrs({
        'service': 'billing',
      });

      grouped.startTimer('query');
      time.advance(const Duration(milliseconds: 5));
      grouped.cancelTimer('query', attrs: {'reason': 'superseded'});

      expect(records, hasLength(2));
      expect(records[0].attrs, {
        'db': {
          'replica': {'service': 'billing'},
        },
        'logsmith': {
          'timer': {'id': 'timer-1', 'label': 'query', 'phase': 'start'},
        },
      });
      expect(records[1].attrs, {
        'db': {
          'replica': {'service': 'billing', 'reason': 'superseded'},
        },
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'query',
            'phase': 'end',
            'outcome': 'cancelled',
            'duration': const Duration(milliseconds: 5),
          },
        },
      });
    });

    test('grouped timer shares the timer family across derivations', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final db = timed.withGroup('db');
      final http = timed.withGroup('http');

      db.startTimer('shared');
      time.advance(const Duration(milliseconds: 8));
      http.endTimer('shared');

      expect(records, hasLength(2));
      expect(records[1].attrs, {
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'shared',
            'phase': 'end',
            'outcome': 'success',
            'duration': const Duration(milliseconds: 8),
          },
        },
      });
    });

    test('grouped timer cannot overwrite system logsmith payload', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final grouped = timed.withGroup('db').withAttrs({
        'logsmith': {
          'timer': {'id': 'forged'},
        },
      });

      final handle = grouped.startTimer(
        'load',
        attrs: {
          'logsmith': {
            'timer': {'phase': 'forged', 'extra': 'forged'},
          },
          'safe': true,
        },
      );
      time.advance(const Duration(milliseconds: 3));
      handle.end(attrs: {'logsmith': 'forged'});

      expect(records[0].attrs, {
        'db': {
          'logsmith': {
            'timer': {'id': 'forged'},
          },
          'safe': true,
        },
        'logsmith': {
          'timer': {'id': 'timer-1', 'label': 'load', 'phase': 'start'},
        },
      });
      expect(records[1].attrs, {
        'db': {
          'logsmith': {
            'timer': {'id': 'forged'},
          },
          'safe': true,
        },
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'load',
            'phase': 'end',
            'outcome': 'success',
            'duration': const Duration(milliseconds: 3),
          },
        },
      });
    });

    test('grouped logger without timer capability throws StateError for timer operations', () {
      final grouped = SilentLogger().withGroup('db');

      expect(() => grouped.startTimer('load'), throwsStateError);
      expect(() => grouped.endTimer('load'), throwsStateError);
      expect(() => grouped.cancelTimer('load'), throwsStateError);
    });

    test('grouped logger inside TimerLogger keeps timer payload top-level', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final grouped = CallbackLogger(records.add).withGroup('db');
      final timed = TimerLogger(grouped, timeSource: time);

      timed.startTimer('load', attrs: {'route': '/orders'});
      time.advance(const Duration(milliseconds: 4));
      timed.endTimer('load', attrs: {'rows': 2});

      expect(records, hasLength(2));
      expect(records[0].attrs, {
        'db': {'route': '/orders'},
        'logsmith': {
          'timer': {'id': 'timer-1', 'label': 'load', 'phase': 'start'},
        },
      });
      expect(records[1].attrs, {
        'db': {'route': '/orders', 'rows': 2},
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'load',
            'phase': 'end',
            'outcome': 'success',
            'duration': const Duration(milliseconds: 4),
          },
        },
      });
    });
  });

  group('format behavior', () {
    test('structured JSON preserves grouped nesting', () {
      final buffer = StringBuffer();
      final log = SinkLogger(buffer, errorThreshold: null).withGroup('db');

      log.info(
        'query complete',
        attrs: {
          'rows': 3,
          'replica': {'lag_ms': 2},
        },
      );

      final line = buffer.toString().trimRight();
      final decoded = jsonDecode(line) as Map<String, Object?>;
      expect(decoded['attrs'], {
        'db': {
          'rows': 3,
          'replica': {'lag_ms': 2},
        },
      });
    });

    test('terminal text keeps its dotted-key flattening behavior', () {
      final stdout = StringBuffer();
      final stderr = StringBuffer();

      runWithTerminalLoggerSinks(
        stdoutSink: stdout,
        stderrSink: stderr,
        body: () {
          final log = TerminalLogger.singleLine(
            name: 'app',
            colorMode: TerminalColorMode.never,
            stderrThreshold: null,
          ).withGroup('db');
          log.info(
            'query complete',
            attrs: {
              'rows': 3,
              'replica': {'lag_ms': 2},
            },
          );
        },
      );

      final output = stdout.toString();
      expect(output, contains('db.rows=3'));
      expect(output, contains('db.replica.lag_ms=2'));
      expect(output, isNot(contains('db={')));
      expect(stderr.toString(), isEmpty);
    });

    test('logfmt keeps its dotted-key flattening behavior', () {
      final stdout = StringBuffer();
      final stderr = StringBuffer();

      runWithMachineLoggerSinks(
        stdoutSink: stdout,
        stderrSink: stderr,
        body: () {
          final log = MachineLogger.logfmt(
            name: 'app',
            stderrThreshold: null,
          ).withGroup('db');
          log.info(
            'query complete',
            attrs: {
              'rows': 3,
              'replica': {'lag_ms': 2},
            },
          );
        },
      );

      final frame = stdout.toString();
      expect(frame, contains('attrs.db.rows=3'));
      expect(frame, contains('attrs.db.replica.lag_ms=2'));
      expect(stderr.toString(), isEmpty);
    });
  });
}
