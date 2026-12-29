import 'dart:convert';

import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith/src/v2/timers.dart'
    show TimerBinding, TimerCapability, timerBindingOf;
import 'package:test/test.dart';

final class _ThresholdLogger extends Logger {
  _ThresholdLogger(this._inner, {required this.minimum});

  final Logger _inner;
  final Level minimum;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (level.value >= minimum.value) {
      _inner.log(
        level,
        message,
        attrs: attrs,
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  _ThresholdLogger withAttrs(Map<String, Object?> attrs) =>
      _ThresholdLogger(_inner.withAttrs(attrs), minimum: minimum);
}

final class _TimerDelegatingLogger extends Logger implements TimerCapability {
  _TimerDelegatingLogger(this._inner, {super.name});

  final Logger _inner;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    _inner.log(
      level,
      message,
      attrs: {'wrapped': true, ...attrs},
      error: error,
      stackTrace: stackTrace,
    );
  }

  @override
  _TimerDelegatingLogger withAttrs(Map<String, Object?> attrs) =>
      _TimerDelegatingLogger(_inner.withAttrs(attrs), name: name);

  @override
  TimerBinding? get timerBinding {
    final inner = timerBindingOf(_inner);
    return inner == null ? null : TimerBinding(inner.family, this);
  }
}

void main() {
  group('named timers', () {
    test('startTimer and endTimer emit structured lifecycle records', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        CallbackLogger(records.add, name: 'app'),
        timeSource: time,
      );

      timed.startTimer('load', attrs: {'route': '/orders'});
      time.advance(const Duration(milliseconds: 1500));
      timed.endTimer('load', attrs: {'rows': 3});

      expect(records, hasLength(2));
      final start = records[0];
      expect(start.level, Level.info);
      expect(start.message, 'timer started: load');
      expect(start.name, 'app');
      expect(start.attrs, {
        'route': '/orders',
        'logsmith': {
          'timer': {'id': 'timer-1', 'label': 'load', 'phase': 'start'},
        },
      });

      final end = records[1];
      expect(end.level, Level.success);
      expect(end.message, 'timer completed: load');
      expect(end.attrs, {
        'route': '/orders',
        'rows': 3,
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'load',
            'phase': 'end',
            'outcome': 'success',
            'duration': const Duration(milliseconds: 1500),
          },
        },
      });
      expect(end.error, isNull);
      expect(end.stackTrace, isNull);
    });

    test('handle end finalizes its own instance among duplicate labels', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        CallbackLogger(records.add, name: 'app'),
        timeSource: time,
      );

      final first = timed.startTimer('load');
      final second = timed.startTimer('load');
      time.advance(const Duration(milliseconds: 20));
      first.end();
      time.advance(const Duration(milliseconds: 30));
      timed.endTimer('load');

      final ends = records.where(
        (record) =>
            (record.attrs['logsmith']! as Map)['timer']['phase'] == 'end',
      );
      expect(ends, hasLength(2));
      final firstEnd = ends.elementAt(0);
      final secondEnd = ends.elementAt(1);
      expect(
        (firstEnd.attrs['logsmith']! as Map)['timer'],
        containsPair('id', 'timer-1'),
      );
      expect(
        (firstEnd.attrs['logsmith']! as Map)['timer'],
        containsPair('duration', const Duration(milliseconds: 20)),
      );
      expect(
        secondEnd.attrs['logsmith']! as Map,
        containsPair('timer', containsPair('id', 'timer-2')),
      );
      expect(
        (secondEnd.attrs['logsmith']! as Map)['timer'],
        containsPair('duration', const Duration(milliseconds: 50)),
      );
      expect(second, isA<TimerHandle>());
    });

    test('label convenience targets the most recent active duplicate', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        CallbackLogger(records.add, name: 'app'),
        timeSource: time,
      );

      final older = timed.startTimer('load');
      final newer = timed.startTimer('load');
      time.advance(const Duration(milliseconds: 10));
      newer.end();
      time.advance(const Duration(milliseconds: 5));
      timed.cancelTimer('load');

      final endRecords = records
          .where(
            (record) =>
                (record.attrs['logsmith']! as Map)['timer']['phase'] == 'end',
          )
          .toList();
      expect(endRecords, hasLength(2));
      expect(
        (endRecords[0].attrs['logsmith']! as Map)['timer'],
        containsPair('id', 'timer-2'),
      );
      expect(
        (endRecords[1].attrs['logsmith']! as Map)['timer'],
        containsPair('id', 'timer-1'),
      );
      expect(
        (endRecords[1].attrs['logsmith']! as Map)['timer'],
        containsPair('outcome', 'cancelled'),
      );
      expect(
        (endRecords[1].attrs['logsmith']! as Map)['timer'],
        containsPair('duration', const Duration(milliseconds: 15)),
      );
      expect(older, isA<TimerHandle>());
    });

    test(
      'handle cancel emits a warning cancelled record without error data',
      () {
        final records = <Record>[];
        final time = ManualTimeSource();
        final timed = TimerLogger(
          CallbackLogger(records.add),
          timeSource: time,
        );

        final handle = timed.startTimer('sync');
        time.advance(const Duration(milliseconds: 7));
        handle.cancel(attrs: {'reason': 'superseded'});

        final cancelled = records.last;
        expect(cancelled.level, Level.warning);
        expect(cancelled.message, 'timer cancelled: sync');
        expect(cancelled.error, isNull);
        expect(cancelled.stackTrace, isNull);
        expect(cancelled.attrs, {
          'reason': 'superseded',
          'logsmith': {
            'timer': {
              'id': 'timer-1',
              'label': 'sync',
              'phase': 'end',
              'outcome': 'cancelled',
              'duration': const Duration(milliseconds: 7),
            },
          },
        });
      },
    );

    test('supplying an error makes the terminal outcome a failure', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final explicitStack = StackTrace.fromString('frame one');

      final handle = timed.startTimer('fetch');
      time.advance(const Duration(milliseconds: 42));
      handle.end(
        attrs: {'retry': 1},
        error: StateError('boom'),
        stackTrace: explicitStack,
      );

      final failed = records.last;
      expect(failed.level, Level.error);
      expect(failed.message, 'timer failed: fetch');
      expect(failed.error, isA<StateError>());
      expect(failed.error.toString(), contains('boom'));
      expect(failed.stackTrace, same(explicitStack));
      expect(
        (failed.attrs['logsmith']! as Map)['timer'],
        containsPair('outcome', 'failure'),
      );
    });

    test('label end with an error captures a stack when none is supplied', () {
      final records = <Record>[];
      final timed = TimerLogger(
        CallbackLogger(records.add),
        timeSource: ManualTimeSource(),
      );

      timed.startTimer('fetch');
      timed.endTimer('fetch', error: 'boom');

      final failed = records.last;
      expect(failed.level, Level.error);
      expect(failed.error, 'boom');
      expect(failed.stackTrace, isNotNull);
    });

    test('first terminal outcome wins and later calls are no-ops', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      final handle = timed.startTimer('load');
      time.advance(const Duration(milliseconds: 10));
      handle.end();
      time.advance(const Duration(milliseconds: 10));
      handle.end(error: 'late failure');
      handle.cancel();
      handle.end();

      expect(records, hasLength(2));
      expect(records.last.level, Level.success);
      expect(
        (records.last.attrs['logsmith']! as Map)['timer'],
        containsPair('duration', const Duration(milliseconds: 10)),
      );

      final cancelled = timed.startTimer('load');
      time.advance(const Duration(milliseconds: 5));
      cancelled.cancel();
      time.advance(const Duration(milliseconds: 5));
      cancelled.end(error: 'late failure');
      cancelled.cancel();

      expect(records, hasLength(4));
      expect(records.last.level, Level.warning);
      expect(
        (records.last.attrs['logsmith']! as Map)['timer'],
        containsPair('duration', const Duration(milliseconds: 5)),
      );
    });

    test('unknown or inactive labels throw StateError', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      expect(() => timed.endTimer('missing'), throwsStateError);
      expect(() => timed.cancelTimer('missing'), throwsStateError);

      final handle = timed.startTimer('load');
      time.advance(const Duration(milliseconds: 1));
      handle.end();

      expect(records, hasLength(2));
      expect(() => timed.endTimer('load'), throwsStateError);
      expect(() => timed.cancelTimer('load'), throwsStateError);
    });

    test(
      'start attrs carry forward and terminal attrs deep-merge over them',
      () {
        final records = <Record>[];
        final time = ManualTimeSource();
        final timed = TimerLogger(
          CallbackLogger(records.add),
          timeSource: time,
        );

        timed.startTimer(
          'query',
          attrs: {
            'request_id': 'r-1',
            'db': {
              'host': 'db.internal',
              'port': 5432,
              'pool': {'min': 1, 'max': 8},
            },
            'scalar': 'early',
            'nulled': 'early',
          },
        );
        time.advance(const Duration(milliseconds: 5));
        timed.endTimer(
          'query',
          attrs: {
            'db': {
              'port': 6000,
              'pool': {'max': 16},
            },
            'scalar': 'late',
            'nulled': null,
          },
        );

        expect(records[0].attrs, {
          'request_id': 'r-1',
          'db': {
            'host': 'db.internal',
            'port': 5432,
            'pool': {'min': 1, 'max': 8},
          },
          'scalar': 'early',
          'nulled': 'early',
          'logsmith': {
            'timer': {'id': 'timer-1', 'label': 'query', 'phase': 'start'},
          },
        });
        expect(records[1].attrs, {
          'request_id': 'r-1',
          'db': {
            'host': 'db.internal',
            'port': 6000,
            'pool': {'min': 1, 'max': 16},
          },
          'scalar': 'late',
          'nulled': null,
          'logsmith': {
            'timer': {
              'id': 'timer-1',
              'label': 'query',
              'phase': 'end',
              'outcome': 'success',
              'duration': const Duration(milliseconds: 5),
            },
          },
        });
      },
    );

    test('reserved logsmith payload cannot be overwritten by caller attrs', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      final handle = timed.startTimer(
        'load',
        attrs: {
          'logsmith': {
            'timer': {
              'id': 'forged',
              'label': 'forged',
              'phase': 'forged',
              'extra': 'forged',
            },
            'other': 'forged',
          },
          'safe': true,
        },
      );
      time.advance(const Duration(milliseconds: 3));
      handle.end(attrs: {'logsmith': 'forged'});

      expect(records[0].attrs, {
        'safe': true,
        'logsmith': {
          'timer': {'id': 'timer-1', 'label': 'load', 'phase': 'start'},
        },
      });
      expect(records[1].attrs, {
        'safe': true,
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

    test('instance IDs are deterministic per family and never reused', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      timed.startTimer('first').end();
      timed.startTimer('second').end();
      timed.startTimer('first').cancel();

      final ids = [
        for (final record in records)
          ((record.attrs['logsmith']! as Map)['timer'] as Map)['id'],
      ];
      expect(ids, [
        'timer-1',
        'timer-1',
        'timer-2',
        'timer-2',
        'timer-3',
        'timer-3',
      ]);
    });

    test('withAttrs shares the timer family and applies derived attrs', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        CallbackLogger(records.add, name: 'app'),
        timeSource: time,
      );
      final derived = timed.withAttrs({'service': 'billing'}).withAttrs({
        'request_id': 'r-1',
      });

      expect(derived, isA<TimerLogger>());
      expect(derived.name, 'app');

      timed.startTimer('base');
      derived.startTimer('shared');
      time.advance(const Duration(milliseconds: 10));
      timed.endTimer('shared');

      final sharedStart = records[1];
      expect(sharedStart.attrs, {
        'service': 'billing',
        'request_id': 'r-1',
        'logsmith': {
          'timer': {'id': 'timer-2', 'label': 'shared', 'phase': 'start'},
        },
      });
      final sharedEnd = records[2];
      expect(sharedEnd.attrs, {
        'service': 'billing',
        'request_id': 'r-1',
        'logsmith': {
          'timer': {
            'id': 'timer-2',
            'label': 'shared',
            'phase': 'end',
            'outcome': 'success',
            'duration': const Duration(milliseconds: 10),
          },
        },
      });
      expect(records[0].attrs, isNot(contains('service')));
    });

    test('independent TimerLogger pipelines have independent families', () {
      final recordsA = <Record>[];
      final recordsB = <Record>[];
      final timeA = ManualTimeSource();
      final timeB = ManualTimeSource();
      final a = TimerLogger(CallbackLogger(recordsA.add), timeSource: timeA);
      final b = TimerLogger(CallbackLogger(recordsB.add), timeSource: timeB);

      final handleA = a.startTimer('load');
      final handleB = b.startTimer('load');
      timeA.advance(const Duration(milliseconds: 4));
      timeB.advance(const Duration(milliseconds: 9));
      a.endTimer('load');

      expect(() => b.endTimer('other'), throwsStateError);
      b.endTimer('load');

      expect(
        (recordsA.last.attrs['logsmith']! as Map)['timer'],
        containsPair('id', 'timer-1'),
      );
      expect(
        (recordsB.last.attrs['logsmith']! as Map)['timer'],
        containsPair('id', 'timer-1'),
      );
      expect(
        (recordsA.last.attrs['logsmith']! as Map)['timer'],
        containsPair('duration', const Duration(milliseconds: 4)),
      );
      expect(
        (recordsB.last.attrs['logsmith']! as Map)['timer'],
        containsPair('duration', const Duration(milliseconds: 9)),
      );
      expect(handleA, isA<TimerHandle>());
      expect(handleB, isA<TimerHandle>());
    });

    test('timer operations throw StateError on non-timer pipelines', () {
      final loggers = <Logger>[
        SilentLogger(),
        CallbackLogger((_) {}),
        AsyncLogger(SilentLogger()),
        CompositeLogger([SilentLogger(), CallbackLogger((_) {})]),
      ];

      for (final logger in loggers) {
        expect(() => logger.startTimer('load'), throwsStateError);
        expect(() => logger.endTimer('load'), throwsStateError);
        expect(() => logger.cancelTimer('load'), throwsStateError);
      }
    });

    test('TimerLogger forwards ordinary records and preserves inner name', () {
      final records = <Record>[];
      final timed = TimerLogger(CallbackLogger(records.add, name: 'app'));
      final stack = StackTrace.current;

      expect(timed.name, 'app');
      expect(
        TimerLogger(CallbackLogger(records.add), name: 'timers').name,
        'timers',
      );

      timed.info(
        'ordinary',
        attrs: {'ok': true},
        error: 'boom',
        stackTrace: stack,
      );
      final record = records.single;
      expect(record.level, Level.info);
      expect(record.message, 'ordinary');
      expect(record.attrs, {'ok': true});
      expect(record.error, 'boom');
      expect(record.stackTrace, same(stack));
      expect(record.name, 'app');
    });

    test(
      'wrappers can delegate timer capability through the internal seam',
      () {
        final records = <Record>[];
        final time = ManualTimeSource();
        final timed = TimerLogger(
          CallbackLogger(records.add),
          timeSource: time,
        );
        final wrapper = _TimerDelegatingLogger(timed);

        final handle = wrapper.startTimer('load');
        time.advance(const Duration(milliseconds: 6));
        wrapper.endTimer('load');

        expect(records, hasLength(2));
        expect(records[0].attrs, {
          'wrapped': true,
          'logsmith': {
            'timer': {'id': 'timer-1', 'label': 'load', 'phase': 'start'},
          },
        });
        expect(records[1].attrs, {
          'wrapped': true,
          'logsmith': {
            'timer': {
              'id': 'timer-1',
              'label': 'load',
              'phase': 'end',
              'outcome': 'success',
              'duration': const Duration(milliseconds: 6),
            },
          },
        });
        expect(handle, isA<TimerHandle>());

        final nonTimer = _TimerDelegatingLogger(SilentLogger());
        expect(timerBindingOf(nonTimer), isNull);
        expect(() => nonTimer.startTimer('load'), throwsStateError);
      },
    );

    test('duration is measured before asynchronous delivery', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final async = AsyncLogger(CallbackLogger(records.add), capacity: 8);
      final timed = TimerLogger(async, timeSource: time);

      final handle = timed.startTimer('load');
      time.advance(const Duration(milliseconds: 100));
      handle.end();
      time.advance(const Duration(seconds: 5));

      expect(records, isEmpty);
      await timed.flush();
      expect(records, hasLength(2));
      expect(records[1].level, Level.success);
      expect(
        (records[1].attrs['logsmith']! as Map)['timer'],
        containsPair('duration', const Duration(milliseconds: 100)),
      );
    });

    test('flush and close never end or cancel active timers', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      final handle = timed.startTimer('load');
      time.advance(const Duration(milliseconds: 10));
      await timed.flush();
      await timed.close();

      expect(records, hasLength(1));
      expect(records.single.message, 'timer started: load');

      time.advance(const Duration(milliseconds: 5));
      handle.end();
      expect(records, hasLength(2));
      expect(
        (records[1].attrs['logsmith']! as Map)['timer'],
        containsPair('duration', const Duration(milliseconds: 15)),
      );
    });

    test(
      'close forwards to the inner async logger without timer side effects',
      () async {
        final records = <Record>[];
        final dropped = <Object>[];
        final time = ManualTimeSource();
        final async = AsyncLogger(
          CallbackLogger(records.add),
          capacity: 8,
          onError: (error, stackTrace) => dropped.add(error),
        );
        final timed = TimerLogger(async, timeSource: time);

        final handle = timed.startTimer('load');
        await timed.close();
        expect(records, hasLength(1));
        expect(records.single.message, 'timer started: load');

        time.advance(const Duration(milliseconds: 5));
        handle.end();
        handle.end();

        expect(records, hasLength(1));
        expect(dropped, hasLength(1));
        expect(dropped.single.toString(), contains('closed'));
      },
    );

    test('structured sink output keeps integer-microsecond durations', () {
      final buffer = StringBuffer();
      final time = ManualTimeSource();
      final timed = TimerLogger(
        SinkLogger(buffer, errorThreshold: null),
        timeSource: time,
      );

      final handle = timed.startTimer('load');
      time.advance(const Duration(milliseconds: 1500));
      handle.end();

      final lines = buffer.toString().trimRight().split('\n');
      expect(lines, hasLength(2));
      final start = jsonDecode(lines[0]) as Map<String, Object?>;
      final end = jsonDecode(lines[1]) as Map<String, Object?>;
      expect(start['level'], 'INFO');
      expect(((start['attrs']! as Map)['logsmith']! as Map)['timer'], {
        'id': 'timer-1',
        'label': 'load',
        'phase': 'start',
      });
      expect(end['level'], 'SUCCESS');
      expect(((end['attrs']! as Map)['logsmith']! as Map)['timer'], {
        'id': 'timer-1',
        'label': 'load',
        'phase': 'end',
        'outcome': 'success',
        'duration': 1500000,
      });
    });

    test('invalid attrs fail before timer state changes', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      expect(
        () => timed.startTimer('load', attrs: {'bad': Object()}),
        throwsArgumentError,
      );
      expect(records, isEmpty);
      expect(() => timed.endTimer('load'), throwsStateError);

      final handle = timed.startTimer('load');
      expect(
        ((records.last.attrs['logsmith']! as Map)['timer'] as Map)['id'],
        'timer-1',
      );
      expect(() => handle.end(attrs: {'bad': Object()}), throwsArgumentError);
      time.advance(const Duration(milliseconds: 2));
      handle.end();

      expect(records, hasLength(2));
      expect(
        (records.last.attrs['logsmith']! as Map)['timer'],
        containsPair('duration', const Duration(milliseconds: 2)),
      );
    });

    test('suppressed lifecycle delivery does not change timer state', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        _ThresholdLogger(CallbackLogger(records.add), minimum: Level.warning),
        timeSource: time,
      );

      final handle = timed.startTimer('load', attrs: {'route': '/orders'});
      time.advance(const Duration(milliseconds: 12));
      handle.end(attrs: {'rows': 2}, error: 'boom');
      handle.end();
      handle.cancel();

      expect(records, hasLength(1));
      final end = records.single;
      expect(end.level, Level.error);
      expect(end.error, 'boom');
      expect(end.attrs, {
        'route': '/orders',
        'rows': 2,
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'load',
            'phase': 'end',
            'outcome': 'failure',
            'duration': const Duration(milliseconds: 12),
          },
        },
      });
    });
  });
}
