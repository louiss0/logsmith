@TestOn('browser')
library;

import 'dart:async';

import 'package:logsmith/logsmith_core.dart';
import 'package:test/test.dart';

import 'support.dart';

StackTrace _captureStack() {
  try {
    throw StateError('source');
  } catch (_, stackTrace) {
    return stackTrace;
  }
}

void main() {
  group('time sources in browser runtimes', () {
    test('ManualTimeSource advances deterministically and validates input', () {
      final source = ManualTimeSource();
      expect(source.monotonicNow(), Duration.zero);

      source.advance(const Duration(milliseconds: 250));
      expect(source.monotonicNow(), const Duration(milliseconds: 250));
      source.advance(const Duration(milliseconds: 750));
      expect(source.monotonicNow(), const Duration(seconds: 1));

      expect(
        () => source.advance(const Duration(milliseconds: -1)),
        throwsArgumentError,
      );
      expect(source.monotonicNow(), const Duration(seconds: 1));
    });

    test('ManualTimeSource runs due callbacks in order and breaks ties', () {
      final source = ManualTimeSource();
      final log = <String>[];
      void record(String name) {
        log.add('$name@${source.monotonicNow().inMilliseconds}');
      }

      source.schedule(const Duration(milliseconds: 30), () => record('late'));
      source.schedule(const Duration(milliseconds: 10), () => record('early'));
      source.schedule(const Duration(milliseconds: 20), () => record('middle'));
      source.schedule(const Duration(milliseconds: 20), () => record('tie'));
      source.schedule(Duration.zero, () => record('zero'));

      source.advance(Duration.zero);
      expect(log, ['zero@0']);

      source.advance(const Duration(milliseconds: 30));
      expect(log, ['zero@0', 'early@10', 'middle@20', 'tie@20', 'late@30']);
    });

    test(
      'ManualTimeSource supports cancellation and re-entrant protection',
      () {
        final source = ManualTimeSource();
        final fired = <String>[];
        final cancelled = source.schedule(
          const Duration(milliseconds: 5),
          () => fired.add('cancelled'),
        );
        source.schedule(
          const Duration(milliseconds: 10),
          () => fired.add('kept'),
        );
        cancelled.cancel();
        cancelled.cancel();

        source.advance(const Duration(milliseconds: 10));
        expect(fired, ['kept']);

        var reentrantError = false;
        source.schedule(const Duration(milliseconds: 1), () {
          try {
            source.advance(const Duration(milliseconds: 1));
          } on StateError {
            reentrantError = true;
          }
        });
        source.advance(const Duration(milliseconds: 1));
        expect(reentrantError, isTrue);
      },
    );

    test(
      'ManualTimeSource rethrows the first callback error after all run',
      () {
        final source = ManualTimeSource();
        final fired = <String>[];

        source.schedule(const Duration(milliseconds: 1), () {
          fired.add('first');
          throw StateError('callback failed');
        });
        source.schedule(
          const Duration(milliseconds: 2),
          () => fired.add('second'),
        );

        Object? caught;
        try {
          source.advance(const Duration(milliseconds: 3));
        } catch (error) {
          caught = error;
        }

        expect(fired, ['first', 'second']);
        expect(caught, isA<StateError>());
        expect(source.monotonicNow(), const Duration(milliseconds: 3));
      },
    );

    test(
      'SystemTimeSource uses real browser timers and monotonic time',
      () async {
        final source = SystemTimeSource();
        final before = source.monotonicNow();
        final completed = Completer<void>();

        final handle = source.schedule(Duration.zero, completed.complete);
        await completed.future.timeout(const Duration(seconds: 5));
        handle.cancel();

        expect(source.monotonicNow() >= before, isTrue);
        expect(source.monotonicNow() >= Duration.zero, isTrue);
      },
    );
  });

  group('named timers in browser runtimes', () {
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
      expect(end.error, isNull);
      expect(end.stackTrace, isNull);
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
    });

    test('handle end finalizes its own instance among duplicate labels', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      final first = timed.startTimer('load');
      timed.startTimer('load');
      time.advance(const Duration(milliseconds: 20));
      first.end();
      time.advance(const Duration(milliseconds: 30));
      timed.endTimer('load');

      final ends = records.where(
        (record) => timerFacts(record)['phase'] == 'end',
      );
      expect(ends, hasLength(2));
      expect(timerFacts(ends.elementAt(0))['id'], 'timer-1');
      expect(
        timerFacts(ends.elementAt(0))['duration'],
        const Duration(milliseconds: 20),
      );
      expect(timerFacts(ends.elementAt(1))['id'], 'timer-2');
      expect(
        timerFacts(ends.elementAt(1))['duration'],
        const Duration(milliseconds: 50),
      );
    });

    test('label convenience targets the most recent active duplicate', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      timed.startTimer('load');
      final newer = timed.startTimer('load');
      time.advance(const Duration(milliseconds: 10));
      newer.end();
      time.advance(const Duration(milliseconds: 5));
      timed.cancelTimer('load');

      final ends = records
          .where((record) => timerFacts(record)['phase'] == 'end')
          .toList();
      expect(ends, hasLength(2));
      expect(timerFacts(ends[0])['id'], 'timer-2');
      expect(timerFacts(ends[1])['id'], 'timer-1');
      expect(timerFacts(ends[1])['outcome'], 'cancelled');
      expect(timerFacts(ends[1])['duration'], const Duration(milliseconds: 15));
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
      final explicitStack = _captureStack();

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
      expect(timerFacts(failed)['outcome'], 'failure');
      expect(timerFacts(failed)['duration'], const Duration(milliseconds: 42));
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
        timerFacts(records.last)['duration'],
        const Duration(milliseconds: 10),
      );
    });

    test(
      'unknown or inactive labels and non-timer pipelines throw StateError',
      () {
        final records = <Record>[];
        final time = ManualTimeSource();
        final timed = TimerLogger(
          CallbackLogger(records.add),
          timeSource: time,
        );

        expect(() => timed.endTimer('missing'), throwsStateError);
        expect(() => timed.cancelTimer('missing'), throwsStateError);

        final handle = timed.startTimer('load');
        time.advance(const Duration(milliseconds: 1));
        handle.end();
        expect(() => timed.endTimer('load'), throwsStateError);
        expect(() => timed.cancelTimer('load'), throwsStateError);

        final plain = CallbackLogger((_) {});
        expect(() => plain.startTimer('load'), throwsStateError);
        expect(() => plain.endTimer('load'), throwsStateError);
        expect(() => plain.cancelTimer('load'), throwsStateError);
      },
    );

    test('start attrs carry forward and terminal attrs deep-merge', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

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
    });

    test('withAttrs shares the timer family and applies derived attrs', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final derived = timed.withAttrs({'service': 'billing'});

      final handle = derived.startTimer('load');
      time.advance(const Duration(milliseconds: 3));
      timed.endTimer('load');

      expect(records, hasLength(2));
      expect(records[0].attrs['service'], 'billing');
      expect(records[1].attrs['service'], 'billing');
      expect(timerFacts(records[1])['id'], timerFacts(records[0])['id']);
      expect(
        timerFacts(records[1])['duration'],
        const Duration(milliseconds: 3),
      );
      expect(handle, isA<TimerHandle>());
    });
  });

  group('scoped operation timers in browser runtimes', () {
    test('startOperation emits root operation lifecycle records', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      final handle = timed.startOperation('job', attrs: {'queue': 'mail'});
      time.advance(const Duration(milliseconds: 1500));
      handle.end(attrs: {'items': 4});

      expect(records, hasLength(2));
      expect(records[0].message, 'operation started: job');
      expect(records[0].attrs, {
        'queue': 'mail',
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'job',
            'phase': 'start',
            'path': ['job'],
            'depth': 1,
          },
        },
      });
      expect(records[1].message, 'operation completed: job');
      expect(records[1].level, Level.success);
      expect(records[1].attrs, {
        'queue': 'mail',
        'items': 4,
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'job',
            'phase': 'end',
            'path': ['job'],
            'depth': 1,
            'outcome': 'success',
            'duration': const Duration(milliseconds: 1500),
          },
        },
      });
    });

    test('manual failure and cancel outcomes carry error and duration', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final explicitStack = _captureStack();

      final failed = timed.startOperation('fetch');
      time.advance(const Duration(milliseconds: 42));
      failed.end(
        attrs: {'retry': 1},
        error: StateError('boom'),
        stackTrace: explicitStack,
      );

      final failure = records.last;
      expect(failure.level, Level.error);
      expect(failure.message, 'operation failed: fetch');
      expect(failure.error, isA<StateError>());
      expect(failure.stackTrace, same(explicitStack));
      expect(timerFacts(failure), {
        'id': 'timer-1',
        'label': 'fetch',
        'phase': 'end',
        'path': ['fetch'],
        'depth': 1,
        'outcome': 'failure',
        'duration': const Duration(milliseconds: 42),
      });

      final cancelled = timed.startOperation('job');
      time.advance(const Duration(milliseconds: 7));
      cancelled.cancel(attrs: {'reason': 'superseded'});

      final cancelRecord = records.last;
      expect(cancelRecord.level, Level.warning);
      expect(cancelRecord.message, 'operation cancelled: job');
      expect(cancelRecord.error, isNull);
      expect(cancelRecord.stackTrace, isNull);
      expect(cancelRecord.attrs, {
        'reason': 'superseded',
        'logsmith': {
          'timer': {
            'id': 'timer-2',
            'label': 'job',
            'phase': 'end',
            'path': ['job'],
            'depth': 1,
            'outcome': 'cancelled',
            'duration': const Duration(milliseconds: 7),
          },
        },
      });
    });

    test('first terminal outcome wins and later calls are no-ops', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      final handle = timed.startOperation('job');
      time.advance(const Duration(milliseconds: 10));
      handle.end();
      time.advance(const Duration(milliseconds: 10));
      handle.end(error: 'late failure');
      handle.cancel();
      handle.end();

      expect(records, hasLength(2));
      expect(records.last.level, Level.success);
      expect(
        timerFacts(records.last)['duration'],
        const Duration(milliseconds: 10),
      );

      final cancelled = timed.startOperation('job');
      time.advance(const Duration(milliseconds: 5));
      cancelled.cancel();
      time.advance(const Duration(milliseconds: 5));
      cancelled.end(error: 'late failure');
      cancelled.cancel();

      expect(records, hasLength(4));
      expect(records.last.level, Level.warning);
      expect(
        timerFacts(records.last)['duration'],
        const Duration(milliseconds: 5),
      );
    });

    test('time measures a synchronous callback and returns its result', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      final result = timed.time('parse', (measure) {
        time.advance(const Duration(milliseconds: 12));
        return 42;
      }, attrs: {'source': 'upload'});

      expect(result, 42);
      expect(records, hasLength(2));
      expect(records[0].message, 'operation started: parse');
      expect(records[1].message, 'operation completed: parse');
      expect(records[1].level, Level.success);
      expect(records[1].attrs['source'], 'upload');
      expect(timerFacts(records[1])['id'], 'timer-1');
      expect(timerFacts(records[1])['path'], ['parse']);
      expect(timerFacts(records[1])['depth'], 1);
      expect(
        timerFacts(records[1])['duration'],
        const Duration(milliseconds: 12),
      );
    });

    test('thrown errors record failure and rethrow unchanged', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final original = StateError('parse failed');

      Object? caught;
      try {
        timed.time<int>('parse', (measure) {
          time.advance(const Duration(milliseconds: 8));
          throw original;
        });
      } catch (error) {
        caught = error;
      }

      expect(caught, same(original));
      expect(records, hasLength(2));
      final end = records[1];
      expect(end.level, Level.error);
      expect(end.message, 'operation failed: parse');
      expect(end.error, same(original));
      expect(end.stackTrace, isNotNull);
      expect(timerFacts(end)['outcome'], 'failure');
      expect(timerFacts(end)['duration'], const Duration(milliseconds: 8));
    });

    test('nested lexical operations carry parent, path, and depth', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      final result = timed.time('request', (parent) {
        time.advance(const Duration(milliseconds: 1));
        final child = parent.time('query', (childMeasure) {
          time.advance(const Duration(milliseconds: 2));
          final grandchild = childMeasure.time('decode', (_) {
            time.advance(const Duration(milliseconds: 3));
            return 'ok';
          });
          expect(grandchild, 'ok');
          return 'rows';
        }, attrs: {'sql': 'select 1'});
        expect(child, 'rows');
        return 'done';
      });

      expect(result, 'done');
      expect(records.map((record) => record.message), [
        'operation started: request',
        'operation started: query',
        'operation started: decode',
        'operation completed: decode',
        'operation completed: query',
        'operation completed: request',
      ]);
      expect(timerFacts(records[0]), {
        'id': 'timer-1',
        'label': 'request',
        'phase': 'start',
        'path': ['request'],
        'depth': 1,
      });
      expect(records[1].attrs, {
        'sql': 'select 1',
        'logsmith': {
          'timer': {
            'id': 'timer-2',
            'label': 'query',
            'phase': 'start',
            'parent_id': 'timer-1',
            'path': ['request', 'query'],
            'depth': 2,
          },
        },
      });
      expect(timerFacts(records[2]), {
        'id': 'timer-3',
        'label': 'decode',
        'phase': 'start',
        'parent_id': 'timer-2',
        'path': ['request', 'query', 'decode'],
        'depth': 3,
      });
      expect(timerFacts(records[3]), {
        'id': 'timer-3',
        'label': 'decode',
        'phase': 'end',
        'parent_id': 'timer-2',
        'path': ['request', 'query', 'decode'],
        'depth': 3,
        'outcome': 'success',
        'duration': const Duration(milliseconds: 3),
      });
      expect(timerFacts(records[4]), {
        'id': 'timer-2',
        'label': 'query',
        'phase': 'end',
        'parent_id': 'timer-1',
        'path': ['request', 'query'],
        'depth': 2,
        'outcome': 'success',
        'duration': const Duration(milliseconds: 5),
      });
      expect(timerFacts(records[5]), {
        'id': 'timer-1',
        'label': 'request',
        'phase': 'end',
        'path': ['request'],
        'depth': 1,
        'outcome': 'success',
        'duration': const Duration(milliseconds: 6),
      });
    });

    test('manual child operations started through a context are nested', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      timed.time('request', (parent) {
        final upload = parent.startOperation('upload', attrs: {'bytes': 10});
        time.advance(const Duration(milliseconds: 4));
        upload.end(attrs: {'ok': true});
        time.advance(const Duration(milliseconds: 1));
      });

      expect(records.map((record) => record.message), [
        'operation started: request',
        'operation started: upload',
        'operation completed: upload',
        'operation completed: request',
      ]);
      expect(timerFacts(records[1]), {
        'id': 'timer-2',
        'label': 'upload',
        'phase': 'start',
        'parent_id': 'timer-1',
        'path': ['request', 'upload'],
        'depth': 2,
      });
      expect(timerFacts(records[2]), {
        'id': 'timer-2',
        'label': 'upload',
        'phase': 'end',
        'parent_id': 'timer-1',
        'path': ['request', 'upload'],
        'depth': 2,
        'outcome': 'success',
        'duration': const Duration(milliseconds: 4),
      });
      expect(
        timerFacts(records[3])['duration'],
        const Duration(milliseconds: 5),
      );
    });

    test('timeAsync ends when the returned future settles', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final gate = Completer<String>();

      final pending = timed.timeAsync('load', (measure) async {
        time.advance(const Duration(milliseconds: 10));
        final value = await gate.future;
        time.advance(const Duration(milliseconds: 15));
        return value;
      }, attrs: {'route': '/orders'});

      expect(records, hasLength(1));
      time.advance(const Duration(seconds: 5));
      gate.complete('rows');
      expect(await pending, 'rows');

      expect(records, hasLength(2));
      expect(records[1].level, Level.success);
      expect(records[1].message, 'operation completed: load');
      expect(
        timerFacts(records[1])['duration'],
        const Duration(milliseconds: 5025),
      );
    });

    test(
      'timeAsync records failure and completes with the original error',
      () async {
        final records = <Record>[];
        final time = ManualTimeSource();
        final timed = TimerLogger(
          CallbackLogger(records.add),
          timeSource: time,
        );
        final original = StateError('load failed');
        final gate = Completer<void>();

        final pending = timed.timeAsync<String>('load', (measure) async {
          await gate.future;
          time.advance(const Duration(milliseconds: 7));
          throw original;
        });

        gate.complete();
        Object? caught;
        try {
          await pending;
        } catch (error) {
          caught = error;
        }

        expect(caught, same(original));
        expect(records, hasLength(2));
        final end = records[1];
        expect(end.level, Level.error);
        expect(end.message, 'operation failed: load');
        expect(end.error, same(original));
        expect(end.stackTrace, isNotNull);
        expect(timerFacts(end)['outcome'], 'failure');
        expect(timerFacts(end)['duration'], const Duration(milliseconds: 7));
      },
    );

    test('measurement context is invalid after its parent operation ends', () {
      final records = <Record>[];
      final timed = TimerLogger(
        CallbackLogger(records.add),
        timeSource: ManualTimeSource(),
      );
      MeasurementContext? leaked;

      timed.time('request', (measure) {
        leaked = measure;
        return 1;
      });

      expect(() => leaked!.startOperation('late'), throwsStateError);
      expect(() => leaked!.time('late', (_) => 1), throwsStateError);
      expect(() => leaked!.timeAsync('late', (_) async => 1), throwsStateError);
      expect(records, hasLength(2));
    });

    test('operation timer operations throw StateError without capability', () {
      final plain = CallbackLogger((_) {});
      expect(() => plain.startOperation('job'), throwsStateError);
      var bodyRan = false;
      expect(
        () => plain.time('job', (_) {
          bodyRan = true;
          return 1;
        }),
        throwsStateError,
      );
      expect(
        () => plain.timeAsync('job', (_) async {
          bodyRan = true;
          return 1;
        }),
        throwsStateError,
      );
      expect(bodyRan, isFalse);
    });
  });

  group('structural attr grouping in browser runtimes', () {
    test('withGroup nests call-site and persistent attrs under its path', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add, name: 'app');
      final grouped = log.withGroup('db').withAttrs({
        'host': 'db.internal',
        'port': 5432,
      });

      expect(grouped, isA<GroupedLogger>());
      expect(grouped.name, 'app');
      grouped.info('query complete', attrs: {'rows': 3});

      expect(records.single.attrs, {
        'db': {'host': 'db.internal', 'port': 5432, 'rows': 3},
      });
    });

    test('nested group contexts compose deeper paths in order', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add, name: 'app');
      final nested = log.withGroup('db').withGroup('replica');

      nested.info('read', attrs: {'lag_ms': 4});
      nested.withAttrs({'region': 'eu'}).info('write');
      log.info('root', attrs: {'root': true});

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
      expect(records[2].attrs, {'root': true});
    });

    test('grouped logger with no attrs does not invent an empty group map', () {
      final records = <Record>[];
      final grouped = CallbackLogger(records.add).withGroup('db');

      grouped.info('no attrs');

      expect(records.single.attrs, isEmpty);
    });

    test('groupAttrs is an immutable one-shot deep-merging helper', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add).withAttrs({
        'service': 'api',
        'db': {
          'host': 'db.internal',
          'pool': {'min': 1},
        },
      });

      final attrs = groupAttrs('db', {
        'rows': 3,
        'pool': {'max': 8},
      });
      log.info('query complete', attrs: attrs);
      log.info('later event', attrs: {'ok': true});

      expect(attrs, {
        'db': {
          'rows': 3,
          'pool': {'max': 8},
        },
      });
      expect(() => attrs['extra'] = true, throwsUnsupportedError);
      expect(
        () => (attrs['db']! as Map)['extra'] = true,
        throwsUnsupportedError,
      );
      expect(records[0].attrs, {
        'service': 'api',
        'db': {
          'host': 'db.internal',
          'rows': 3,
          'pool': {'min': 1, 'max': 8},
        },
      });
      expect(records[1].attrs, {
        'service': 'api',
        'db': {
          'host': 'db.internal',
          'pool': {'min': 1},
        },
        'ok': true,
      });
    });

    test('reserved logsmith group labels are rejected at every depth', () {
      final log = CallbackLogger((_) {});
      expect(() => log.withGroup('logsmith'), throwsArgumentError);
      expect(
        () => log.withGroup('db').withGroup('logsmith'),
        throwsArgumentError,
      );
      expect(() => groupAttrs('logsmith', {'a': 1}), throwsArgumentError);
    });

    test('grouped logger delegates timer capability with grouped attrs', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        CallbackLogger(records.add, name: 'app'),
        timeSource: time,
      );
      final grouped = timed.withGroup('db').withAttrs({'pool': 'primary'});

      final handle = grouped.startTimer('load', attrs: {'route': '/orders'});
      time.advance(const Duration(milliseconds: 6));
      handle.end(attrs: {'rows': 4});

      expect(records, hasLength(2));
      expect(records[0].attrs, {
        'db': {'pool': 'primary', 'route': '/orders'},
        'logsmith': {
          'timer': {'id': 'timer-1', 'label': 'load', 'phase': 'start'},
        },
      });
      expect(records[1].attrs, {
        'db': {'pool': 'primary', 'route': '/orders', 'rows': 4},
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
    });

    test('grouped logger keeps operation timer payload top-level', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final grouped = timed.withGroup('db').withAttrs({'pool': 'primary'});

      grouped.time('query', (measure) {
        time.advance(const Duration(milliseconds: 3));
      });

      expect(records[1].attrs, {
        'db': {'pool': 'primary'},
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'query',
            'phase': 'end',
            'path': ['query'],
            'depth': 1,
            'outcome': 'success',
            'duration': const Duration(milliseconds: 3),
          },
        },
      });
    });
  });

  group('visual scopes in browser runtimes', () {
    test('startScope emits begin, member, and success end records', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add, name: 'app');

      final scope = log.startScope('checkout', attrs: {'order_id': 'ord-1'});
      expect(scope, isA<ScopeLogger>());
      expect(scope.name, 'app');

      scope.info('payment started', attrs: {'amount': 42});
      scope.end(attrs: {'rows': 3});

      expect(records, hasLength(3));
      expect(records[0].level, Level.info);
      expect(records[0].message, contains('checkout'));
      expect(records[0].attrs, {
        'order_id': 'ord-1',
        'logsmith': {
          'scope': {
            'id': 'scope-1',
            'path': ['checkout'],
            'depth': 1,
            'phase': 'begin',
          },
        },
      });
      expect(records[1].attrs, {
        'order_id': 'ord-1',
        'amount': 42,
        'logsmith': {
          'scope': {
            'id': 'scope-1',
            'path': ['checkout'],
            'depth': 1,
          },
        },
      });
      expect(records[2].level, Level.success);
      expect(records[2].attrs, {
        'order_id': 'ord-1',
        'rows': 3,
        'logsmith': {
          'scope': {
            'id': 'scope-1',
            'path': ['checkout'],
            'depth': 1,
            'phase': 'end',
            'outcome': 'success',
            'duration': isA<Duration>(),
          },
        },
      });
    });

    test('cancel is explicit, warning-severity, and first terminal wins', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add);

      final scope = log.startScope('upload');
      scope.cancel(attrs: {'reason': 'superseded'});
      scope.end();
      scope.cancel();
      scope.end(attrs: {'bad': Object()});

      expect(records, hasLength(2));
      expect(records[1].level, Level.warning);
      expect(records[1].message, contains('upload'));
      expect(scopeFacts(records[1])['outcome'], 'cancelled');
      expect(records[1].attrs['reason'], 'superseded');
    });

    test('withAttrs preserves membership and adds attrs without mutation', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add);

      final scope = log.startScope('checkout', attrs: {'order_id': 'ord-1'});
      final derived = scope.withAttrs({'service': 'billing'});
      expect(derived, isA<ScopeLogger>());

      derived.info('charging');
      scope.info('plain');
      derived.end(attrs: {'rows': 2});
      scope.end();

      expect(records, hasLength(4));
      expect(records[1].attrs, {
        'order_id': 'ord-1',
        'service': 'billing',
        'logsmith': {
          'scope': {
            'id': 'scope-1',
            'path': ['checkout'],
            'depth': 1,
          },
        },
      });
      expect(records[2].attrs, {
        'order_id': 'ord-1',
        'logsmith': {
          'scope': {
            'id': 'scope-1',
            'path': ['checkout'],
            'depth': 1,
          },
        },
      });
      expect(scopeFacts(records[3])['outcome'], 'success');
      expect(records[3].attrs['service'], 'billing');
      expect(records[3].attrs['rows'], 2);
    });

    test(
      'nested scopes carry parent_id, ordered path, and one-based depth',
      () {
        final records = <Record>[];
        final log = CallbackLogger(records.add);

        final root = log.startScope('checkout');
        final child = root.startScope('payment', attrs: {'method': 'card'});
        child.info('capture');
        root.info('parent event');
        log.info('root logger event');
        child.end();
        root.end();

        expect(records, hasLength(7));
        expect(scopeFacts(records[0]), {
          'id': 'scope-1',
          'path': ['checkout'],
          'depth': 1,
          'phase': 'begin',
        });
        expect(scopeFacts(records[1]), {
          'id': 'scope-2',
          'parent_id': 'scope-1',
          'path': ['checkout', 'payment'],
          'depth': 2,
          'phase': 'begin',
        });
        expect(records[1].attrs['method'], 'card');
        expect(scopeFacts(records[2]), {
          'id': 'scope-2',
          'parent_id': 'scope-1',
          'path': ['checkout', 'payment'],
          'depth': 2,
        });
        expect(scopeFacts(records[3]), {
          'id': 'scope-1',
          'path': ['checkout'],
          'depth': 1,
        });
        expect(records[4].attrs.containsKey('logsmith'), isFalse);
        expect(scopeFacts(records[5]), {
          'id': 'scope-2',
          'parent_id': 'scope-1',
          'path': ['checkout', 'payment'],
          'depth': 2,
          'phase': 'end',
          'outcome': 'success',
          'duration': isA<Duration>(),
        });
        expect(scopeFacts(records[6]), {
          'id': 'scope-1',
          'path': ['checkout'],
          'depth': 1,
          'phase': 'end',
          'outcome': 'success',
          'duration': isA<Duration>(),
        });
      },
    );

    test('independent root scopes share family sequence without nesting', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add);

      final first = log.startScope('first');
      final second = log.startScope('second');
      first.info('a');
      second.info('b');
      first.end();
      second.cancel();

      expect(scopeFacts(records[0])['id'], 'scope-1');
      expect(scopeFacts(records[0])['path'], ['first']);
      expect(scopeFacts(records[0]).containsKey('parent_id'), isFalse);
      expect(scopeFacts(records[1])['id'], 'scope-2');
      expect(scopeFacts(records[1])['path'], ['second']);
      expect(scopeFacts(records[1]).containsKey('parent_id'), isFalse);
      expect(scopeFacts(records[5])['outcome'], 'cancelled');
    });

    test('reserved logsmith cannot be overwritten and attrs deep-merge', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add);

      final scope = log.startScope(
        'checkout',
        attrs: {
          'logsmith': {
            'scope': {'id': 'forged'},
          },
          'db': {
            'host': 'db.internal',
            'pool': {'min': 1},
          },
        },
      );
      scope.info(
        'query',
        attrs: {
          'logsmith': {
            'scope': {'id': 'forged-member'},
            'timer': {'id': 'timer-forged'},
          },
          'rows': 3,
        },
      );
      scope.end(
        attrs: {
          'logsmith': {
            'scope': {'outcome': 'forged'},
          },
          'db': {
            'pool': {'max': 8},
          },
        },
      );

      expect(records, hasLength(3));
      expect(records[0].attrs, {
        'db': {
          'host': 'db.internal',
          'pool': {'min': 1},
        },
        'logsmith': {
          'scope': {
            'id': 'scope-1',
            'path': ['checkout'],
            'depth': 1,
            'phase': 'begin',
          },
        },
      });
      expect(records[1].attrs, {
        'db': {
          'host': 'db.internal',
          'pool': {'min': 1},
        },
        'rows': 3,
        'logsmith': {
          'scope': {
            'id': 'scope-1',
            'path': ['checkout'],
            'depth': 1,
          },
          'timer': {'id': 'timer-forged'},
        },
      });
      expect(records[2].attrs, {
        'db': {
          'host': 'db.internal',
          'pool': {'min': 1, 'max': 8},
        },
        'logsmith': {
          'scope': {
            'id': 'scope-1',
            'path': ['checkout'],
            'depth': 1,
            'phase': 'end',
            'outcome': 'success',
            'duration': isA<Duration>(),
          },
        },
      });
    });

    test('invalid attrs fail before consuming a scope id', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add);

      expect(
        () => log.startScope('bad', attrs: {'bad': Object()}),
        throwsArgumentError,
      );
      expect(records, isEmpty);

      final scope = log.startScope('good');
      expect(scopeFacts(records.single)['id'], 'scope-1');
      expect(() => scope.end(attrs: {'bad': Object()}), throwsArgumentError);
      scope.end();
      expect(records, hasLength(2));
      expect(scopeFacts(records.last)['outcome'], 'success');
    });

    test('lexical scope returns the callback result and ends as success', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add);

      final result = log.scope('checkout', (scope) {
        scope.info('cart loaded');
        return 42;
      });

      expect(result, 42);
      expect(records, hasLength(3));
      expect(records[0].level, Level.info);
      expect(scopeFacts(records[1]), {
        'id': 'scope-1',
        'path': ['checkout'],
        'depth': 1,
      });
      expect(records[2].level, Level.success);
      expect(scopeFacts(records[2])['outcome'], 'success');
    });

    test('lexical scope records failure and rethrows the original error', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add);
      final failure = StateError('boom');

      Object? caught;
      try {
        log.scope<void>('checkout', (scope) {
          scope.info('before failure');
          throw failure;
        });
      } catch (error) {
        caught = error;
      }

      expect(caught, same(failure));
      expect(records, hasLength(3));
      final end = records[2];
      expect(end.level, Level.error);
      expect(end.error, same(failure));
      expect(end.stackTrace, isNotNull);
      expect(scopeFacts(end)['outcome'], 'failure');
      expect(scopeFacts(end)['duration'], isA<Duration>());
    });

    test('scopeAsync ends when the returned future settles', () async {
      final records = <Record>[];
      final log = CallbackLogger(records.add);

      final result = await log.scopeAsync('sync', (scope) async {
        scope.info('uploading');
        await Future<void>.delayed(Duration.zero);
        return 'done';
      });

      expect(result, 'done');
      expect(records, hasLength(3));
      expect(records[2].level, Level.success);
      expect(scopeFacts(records[2])['outcome'], 'success');

      final failure = StateError('async boom');
      Object? caught;
      try {
        await log.scopeAsync<void>('failing', (scope) async {
          await Future<void>.delayed(Duration.zero);
          throw failure;
        });
      } catch (error) {
        caught = error;
      }
      expect(caught, same(failure));
      expect(records.last.level, Level.error);
      expect(scopeFacts(records.last)['outcome'], 'failure');
    });

    test(
      'scope uses the timer family time source for deterministic duration',
      () {
        final records = <Record>[];
        final time = ManualTimeSource();
        final timed = TimerLogger(
          CallbackLogger(records.add, name: 'app'),
          timeSource: time,
        );

        final scope = timed.startScope(
          'checkout',
          attrs: {'order_id': 'ord-1'},
        );
        time.advance(const Duration(milliseconds: 12));
        scope.end();

        expect(records, hasLength(2));
        expect(
          scopeFacts(records[1])['duration'],
          const Duration(milliseconds: 12),
        );
        expect(scopeFacts(records[1])['outcome'], 'success');
      },
    );

    test('named timers started through a scope carry scope membership', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        CallbackLogger(records.add, name: 'app'),
        timeSource: time,
      );

      final scope = timed.startScope('checkout');
      final handle = scope.startTimer('load', attrs: {'route': '/orders'});
      time.advance(const Duration(milliseconds: 5));
      handle.end(attrs: {'rows': 3});

      expect(records, hasLength(3));
      expect(records[1].attrs, {
        'route': '/orders',
        'logsmith': {
          'timer': {'id': 'timer-1', 'label': 'load', 'phase': 'start'},
          'scope': {
            'id': 'scope-1',
            'path': ['checkout'],
            'depth': 1,
          },
        },
      });
      expect(records[2].attrs, {
        'route': '/orders',
        'rows': 3,
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'load',
            'phase': 'end',
            'outcome': 'success',
            'duration': const Duration(milliseconds: 5),
          },
          'scope': {
            'id': 'scope-1',
            'path': ['checkout'],
            'depth': 1,
          },
        },
      });
    });

    test('derived scope loggers keep timer family and membership', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        CallbackLogger(records.add, name: 'app'),
        timeSource: time,
      );

      final scope = timed.startScope('checkout');
      final derived = scope.withAttrs({'service': 'billing'});
      final handle = derived.startTimer('load');
      time.advance(const Duration(milliseconds: 3));
      handle.end();

      expect(records, hasLength(3));
      expect(records[1].attrs, {
        'service': 'billing',
        'logsmith': {
          'timer': {'id': 'timer-1', 'label': 'load', 'phase': 'start'},
          'scope': {
            'id': 'scope-1',
            'path': ['checkout'],
            'depth': 1,
          },
        },
      });
      expect(records[2].attrs['service'], 'billing');
    });

    test(
      'non-timer pipelines throw StateError for timer operations on scopes',
      () {
        final log = CallbackLogger((_) {});
        final scope = log.startScope('checkout');

        expect(() => scope.startTimer('load'), throwsStateError);
        expect(() => scope.endTimer('load'), throwsStateError);
        expect(() => scope.cancelTimer('load'), throwsStateError);
        expect(() => scope.startOperation('job'), throwsStateError);
        expect(() => scope.time('job', (_) => 1), throwsStateError);
        expect(() => scope.timeAsync('job', (_) async => 1), throwsStateError);

        scope.end();
      },
    );

    test('no hidden propagation from parent logger into scope members', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add);

      final scope = log.startScope('checkout');
      log.info('parent event');
      scope.info('scope event');
      scope.end();

      expect(records[1].attrs.containsKey('logsmith'), isFalse);
      expect(scopeFacts(records[2])['id'], 'scope-1');
    });
  });
}
