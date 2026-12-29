import 'dart:async';

import 'package:logsmith/src/v2/logger_core.dart';
import 'package:logsmith/logsmith.dart';
import 'package:test/test.dart';

/// Test-only in-memory implementation using the shared v2 record machinery.
final class MemoryLogger extends Logger {
  MemoryLogger({
    super.name,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  }) : _core = LoggerCore(
         captureCaller: captureCaller,
         captureIsolate: captureIsolate,
         zoneAttrs: zoneAttrs,
       ),
       _records = <Record>[],
       calls = <LoggedCall>[];

  MemoryLogger._(this._core, this._records, this.calls, {super.name});

  final LoggerCore _core;
  final List<Record> _records;
  final List<LoggedCall> calls;

  List<Record> get records => List.unmodifiable(_records);

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    final record = _core.buildRecord(
      name: name,
      level: level,
      message: message,
      attrs: attrs,
      error: error,
      stackTrace: stackTrace,
    );
    calls.add(
      LoggedCall(
        level: level,
        message: message,
        attrs: attrs,
        error: error,
        stackTrace: stackTrace,
      ),
    );
    _records.add(record);
  }

  @override
  MemoryLogger withAttrs(Map<String, Object?> attrs) =>
      MemoryLogger._(_core.derive(attrs), _records, calls, name: name);
}

final class LoggedCall {
  const LoggedCall({
    required this.level,
    required this.message,
    required this.attrs,
    required this.error,
    required this.stackTrace,
  });

  final Level level;
  final String message;
  final Map<String, Object?> attrs;
  final Object? error;
  final StackTrace? stackTrace;
}

void main() {
  group('v2 Logger interface', () {
    test('supports controlled inheritance with a final external subclass', () {
      final logger = MemoryLogger(name: 'memory');

      expect(logger, isA<Logger>());
      expect(logger.name, 'memory');
    });

    test('level extensions forward every argument unchanged', () {
      final logger = MemoryLogger();
      final stack = StackTrace.current;
      const levels = [
        (Level.trace, 'trace'),
        (Level.debug, 'debug'),
        (Level.info, 'info'),
        (Level.success, 'success'),
        (Level.warning, 'warning'),
        (Level.error, 'error'),
        (Level.fatal, 'fatal'),
      ];

      logger.trace('trace', attrs: {'n': 1}, error: 'e1', stackTrace: stack);
      logger.debug('debug', attrs: {'n': 2}, error: 'e2', stackTrace: stack);
      logger.info('info', attrs: {'n': 3}, error: 'e3', stackTrace: stack);
      logger.success(
        'success',
        attrs: {'n': 4},
        error: 'e4',
        stackTrace: stack,
      );
      logger.warning(
        'warning',
        attrs: {'n': 5},
        error: 'e5',
        stackTrace: stack,
      );
      logger.error('error', attrs: {'n': 6}, error: 'e6', stackTrace: stack);
      logger.fatal('fatal', attrs: {'n': 7}, error: 'e7', stackTrace: stack);

      expect(logger.calls, hasLength(levels.length));
      for (final (index, expected) in levels.indexed) {
        final call = logger.calls[index];
        expect(call.level, expected.$1);
        expect(call.message, expected.$2);
        expect(call.attrs, {'n': index + 1});
        expect(call.error, 'e${index + 1}');
        expect(call.stackTrace, same(stack));
      }
    });

    test('generic log accepts custom levels', () {
      final logger = MemoryLogger();
      const notice = Level.custom(2, 'NOTICE');

      logger.log(notice, 'custom');

      expect(logger.calls.single.level, notice);
    });
  });

  group('shared v2 record-building machinery', () {
    test('withAttrs returns a derived logger whose persistent attrs merge into records', () {
      final base = MemoryLogger(name: 'memory');
      final derived = base.withAttrs({'request_id': 'r-1'});

      derived.info('first');
      base.info('second');

      expect(derived, isNot(same(base)));
      expect(derived.name, 'memory');
      expect(derived.records, hasLength(2));
      expect(derived.records[0].attrs, {'request_id': 'r-1'});
      expect(derived.records[1].attrs, isEmpty);
    });

    test(
      'applies zone, persistent, later persistent, then call-site precedence',
      () {
        final base = MemoryLogger(
          zoneAttrs: {'shared': #shared, 'zone_only': #zoneOnly},
        );
        final logger = base
            .withAttrs({'shared': 'early', 'chain': 'early'})
            .withAttrs({'shared': 'later', 'chain': 'later'});

        runZoned(
          () => logger.info('zoned', attrs: {'shared': 'call'}),
          zoneValues: {#shared: 'zone', #zoneOnly: 'zone-value'},
        );

        expect(logger.records.single.attrs, {
          'shared': 'call',
          'chain': 'later',
          'zone_only': 'zone-value',
        });
      },
    );

    test(
      'reads configured zone attrs at each logging call and omits absent keys',
      () {
        final logger = MemoryLogger(zoneAttrs: {'request_id': #requestId});

        logger.info('outside');
        runZoned(() => logger.info('first'), zoneValues: {#requestId: 'r-1'});

        expect(logger.records[0].attrs, isEmpty);
        expect(logger.records[1].attrs, {'request_id': 'r-1'});
      },
    );

    test('validates attrs at withAttrs and log boundaries', () {
      final logger = MemoryLogger();

      expect(() => logger.withAttrs({'bad': Object()}), throwsArgumentError);
      expect(
        () => logger.info('bad', attrs: {'nested': Object()}),
        throwsArgumentError,
      );
      expect(logger.records, isEmpty);
    });

    test(
      'snapshots persistent and call-site attrs and preserves explicit nulls',
      () {
        final persistentNested = {'count': 1};
        final logger = MemoryLogger().withAttrs({
          'persistent_null': null,
          'nested': persistentNested,
        });
        persistentNested['count'] = 2;

        final callNested = {'count': 10};
        logger.info(
          'snapshot',
          attrs: {'call_null': null, 'call_nested': callNested},
        );
        callNested['count'] = 11;
        logger.info('again');

        expect(logger.records[0].attrs, {
          'persistent_null': null,
          'nested': {'count': 1},
          'call_null': null,
          'call_nested': {'count': 10},
        });
        expect(logger.records[1].attrs, {
          'persistent_null': null,
          'nested': {'count': 1},
        });
      },
    );

    test('deeply merges colliding nested maps across persistent and call-site attrs', () {
      final logger = MemoryLogger().withAttrs({
        'db': {
          'host': 'db.internal',
          'port': 5432,
          'pool': {'min': 1, 'max': 8},
        },
      });

      logger.info(
        'query',
        attrs: {
          'db': {
            'port': 6000,
            'pool': {'max': 16},
          },
        },
      );

      expect(logger.records.single.attrs, {
        'db': {
          'host': 'db.internal',
          'port': 6000,
          'pool': {'min': 1, 'max': 16},
        },
      });
    });

    test(
      'deeply merges nested maps across zone, persistent, and call-site layers',
      () {
        final zoneNested = <String, Object?>{
          'trace': {'id': 't-1'},
          'user': 'zone',
        };
        final base = MemoryLogger(zoneAttrs: {'context': #context});
        final logger = base
            .withAttrs({
              'context': {
                'request': {'id': 'r-1', 'ip': '10.0.0.1'},
                'user': 'early',
              },
            })
            .withAttrs({
              'context': {
                'request': {'id': 'r-2'},
                'user': 'later',
              },
            });

        runZoned(
          () => logger.info(
            'zoned',
            attrs: {
              'context': {
                'request': {'route': '/orders'},
              },
            },
          ),
          zoneValues: {#context: zoneNested},
        );
        zoneNested['trace'] = {'id': 'mutated'};

        expect(logger.records.single.attrs, {
          'context': {
            'trace': {'id': 't-1'},
            'user': 'later',
            'request': {'id': 'r-2', 'ip': '10.0.0.1', 'route': '/orders'},
          },
        });
      },
    );

    test('replaces scalars, explicit nulls, and mixed map collisions with later values', () {
      final logger = MemoryLogger().withAttrs({
        'scalar': 'early',
        'nulled': 'early',
        'null_over_map': {'a': 1},
        'map_over_null': null,
        'map_over_scalar': 'early',
        'scalar_over_map': {'a': 1},
        'list_over_map': {'a': 1},
        'map_over_list': [1, 2],
        'kept': {'a': 1},
      });

      logger.info(
        'collide',
        attrs: {
          'scalar': 'later',
          'nulled': null,
          'null_over_map': null,
          'map_over_null': {'b': 2},
          'map_over_scalar': {'b': 2},
          'scalar_over_map': 'later',
          'list_over_map': [1],
          'map_over_list': {'b': 2},
        },
      );

      final attrs = logger.records.single.attrs;
      expect(attrs, {
        'scalar': 'later',
        'nulled': null,
        'null_over_map': null,
        'map_over_null': {'b': 2},
        'map_over_scalar': {'b': 2},
        'scalar_over_map': 'later',
        'list_over_map': [1],
        'map_over_list': {'b': 2},
        'kept': {'a': 1},
      });
      expect(attrs.containsKey('nulled'), isTrue);
      expect(attrs.containsKey('absent'), isFalse);
    });

    test('deep merge snapshots nested maps without mutating or sharing mutable inputs', () {
      final earlyNested = <String, Object?>{
        'pool': {'min': 1},
      };
      final base = MemoryLogger().withAttrs({'db': earlyNested});
      final lateNested = <String, Object?>{
        'pool': {'max': 8},
      };
      final derived = base.withAttrs({'db': lateNested});

      (earlyNested['pool']! as Map<String, Object?>)['min'] = 99;
      lateNested['pool'] = {'max': 999};

      final callNested = <String, Object?>{'host': 'db.internal'};
      derived.info('merged', attrs: {'db': callNested});
      callNested['host'] = 'mutated';

      base.info('base');
      derived.info('second');

      expect(base.records[1].attrs, {
        'db': {
          'pool': {'min': 1},
        },
      });
      final attrs = derived.records[0].attrs;
      expect(attrs, {
        'db': {
          'pool': {'min': 1, 'max': 8},
          'host': 'db.internal',
        },
      });
      final db = attrs['db']! as Map<String, Object?>;
      final pool = db['pool']! as Map<String, Object?>;
      expect(() => db['x'] = 1, throwsUnsupportedError);
      expect(() => pool['x'] = 1, throwsUnsupportedError);
      expect(derived.records[2].attrs, {
        'db': {
          'pool': {'min': 1, 'max': 8},
        },
      });
    });

    test('captures current stack for an error without a stack trace', () {
      final logger = MemoryLogger();
      final explicit = StackTrace.current;

      logger.info('auto', error: 'boom');
      logger.info('explicit', error: 'boom', stackTrace: explicit);
      logger.info('stack only', stackTrace: explicit);

      expect(logger.records[0].error, 'boom');
      expect(logger.records[0].stackTrace, isNotNull);
      expect(logger.records[1].stackTrace, same(explicit));
      expect(logger.records[2].error, isNull);
      expect(logger.records[2].stackTrace, same(explicit));
    });

    test('captures event time and logger name at record creation', () {
      final logger = MemoryLogger(name: 'memory');
      final before = DateTime.now();

      logger.info('timed');

      final after = DateTime.now();
      final record = logger.records.single;
      expect(record.name, 'memory');
      expect(record.time.isBefore(before), isFalse);
      expect(record.time.isAfter(after), isFalse);
    });

    test('captures caller and isolate only when enabled and preserves that configuration', () {
      final plain = MemoryLogger();
      plain.info('plain');
      expect(plain.records.single.caller, isNull);
      expect(plain.records.single.isolate, isNull);

      final capturing = MemoryLogger(
        captureCaller: true,
        captureIsolate: true,
      ).withAttrs({'derived': true});
      capturing.info('captured');

      final record = capturing.records.single;
      expect(record.caller, matches(RegExp(r'v2_core_test\.dart:\d+')));
      expect(record.isolate, isNotNull);
      expect(record.attrs, {'derived': true});
    });
  });

  group('v2 Record', () {
    test('stores immutable normalized attrs without a rendering kind', () {
      final record = Record(
        time: DateTime.utc(2026),
        level: Level.info,
        message: 'created',
        attrs: {
          'nullValue': null,
          'nested': {
            'ids': [1, 2],
          },
        },
      );

      expect(record.attrs, containsPair('nullValue', null));
      expect(() => record.attrs['x'] = 1, throwsUnsupportedError);
      final nested = record.attrs['nested']! as Map<String, Object?>;
      final ids = nested['ids']! as List<Object?>;
      expect(() => nested['x'] = 1, throwsUnsupportedError);
      expect(() => ids.add(3), throwsUnsupportedError);
    });

    test(
      'copyWith preserves fields and can explicitly clear nullable metadata',
      () {
        final stack = StackTrace.current;
        final record = Record(
          time: DateTime.utc(2026),
          level: Level.error,
          message: 'failed',
          attrs: {'request_id': 'r-1'},
          name: 'worker',
          error: 'boom',
          stackTrace: stack,
          caller: 'main.dart:10:2',
          isolate: const IsolateIdentity(
            id: 7,
            vmId: 'isolates/7',
            name: 'main',
          ),
        );

        final copied = record.copyWith(message: 'changed');
        expect(copied.message, 'changed');
        expect(copied.level, record.level);
        expect(copied.attrs, {'request_id': 'r-1'});
        expect(copied.name, 'worker');
        expect(copied.error, 'boom');
        expect(copied.stackTrace, same(stack));
        expect(copied.caller, 'main.dart:10:2');
        expect(copied.isolate, record.isolate);

        final cleared = record.copyWith(
          name: null,
          error: null,
          stackTrace: null,
          caller: null,
          isolate: null,
        );
        expect(cleared.name, isNull);
        expect(cleared.error, isNull);
        expect(cleared.stackTrace, isNull);
        expect(cleared.caller, isNull);
        expect(cleared.isolate, isNull);
      },
    );
  });
}
