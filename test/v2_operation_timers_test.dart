import 'dart:async';
import 'dart:convert';

import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith/src/v2/fallback_diagnostics.dart'
    show runWithAdapterDiagnosticSink;
import 'package:logsmith/src/v2/timers.dart'
    show TimerBinding, TimerCapability, timerBindingOf;
import 'package:test/test.dart';

Map<String, Object?> _timer(Record record) =>
    ((record.attrs['logsmith']! as Map)['timer']! as Map)
        .cast<String, Object?>();

final class _RecordingSink implements StringSink {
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

final class _ThrowingLogger extends Logger {
  int attempts = 0;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    attempts++;
    throw StateError('destination unavailable');
  }

  @override
  Logger withAttrs(Map<String, Object?> attrs) => this;
}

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

final class _OperationDelegatingLogger extends Logger
    implements TimerCapability {
  _OperationDelegatingLogger(this._inner, {super.name});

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
  _OperationDelegatingLogger withAttrs(Map<String, Object?> attrs) =>
      _OperationDelegatingLogger(_inner.withAttrs(attrs), name: name);

  @override
  TimerBinding? get timerBinding {
    final inner = timerBindingOf(_inner);
    return inner == null ? null : TimerBinding(inner.family, this);
  }
}

void main() {
  group('manual operation timers', () {
    test('startOperation emits root operation lifecycle records', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        CallbackLogger(records.add, name: 'app'),
        timeSource: time,
      );

      final handle = timed.startOperation('job', attrs: {'queue': 'mail'});
      time.advance(const Duration(milliseconds: 1500));
      handle.end(attrs: {'items': 4});

      expect(records, hasLength(2));
      final start = records[0];
      expect(start.level, Level.info);
      expect(start.message, 'operation started: job');
      expect(start.name, 'app');
      expect(start.attrs, {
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

      final end = records[1];
      expect(end.level, Level.success);
      expect(end.message, 'operation completed: job');
      expect(end.error, isNull);
      expect(end.stackTrace, isNull);
      expect(end.attrs, {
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

    test('supplying an error makes the terminal outcome a failure', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final explicitStack = StackTrace.fromString('frame one');

      final handle = timed.startOperation('fetch');
      time.advance(const Duration(milliseconds: 42));
      handle.end(
        attrs: {'retry': 1},
        error: StateError('boom'),
        stackTrace: explicitStack,
      );

      final failed = records.last;
      expect(failed.level, Level.error);
      expect(failed.message, 'operation failed: fetch');
      expect(failed.error, isA<StateError>());
      expect(failed.error.toString(), contains('boom'));
      expect(failed.stackTrace, same(explicitStack));
      expect(failed.attrs, {
        'retry': 1,
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'fetch',
            'phase': 'end',
            'path': ['fetch'],
            'depth': 1,
            'outcome': 'failure',
            'duration': const Duration(milliseconds: 42),
          },
        },
      });
    });

    test('manual failure captures a stack when none is supplied', () {
      final records = <Record>[];
      final timed = TimerLogger(
        CallbackLogger(records.add),
        timeSource: ManualTimeSource(),
      );

      timed.startOperation('fetch').end(error: 'boom');

      final failed = records.last;
      expect(failed.level, Level.error);
      expect(failed.error, 'boom');
      expect(failed.stackTrace, isNotNull);
    });

    test('cancel emits a warning cancelled outcome without error data', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      final handle = timed.startOperation('job');
      time.advance(const Duration(milliseconds: 7));
      handle.cancel(attrs: {'reason': 'superseded'});

      final cancelled = records.last;
      expect(cancelled.level, Level.warning);
      expect(cancelled.message, 'operation cancelled: job');
      expect(cancelled.error, isNull);
      expect(cancelled.stackTrace, isNull);
      expect(cancelled.attrs, {
        'reason': 'superseded',
        'logsmith': {
          'timer': {
            'id': 'timer-1',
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
        _timer(records.last)['duration'],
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
      expect(_timer(records.last)['duration'], const Duration(milliseconds: 5));
    });

    test('start attrs carry forward and terminal attrs deep-merge', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      final handle = timed.startOperation(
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
      handle.end(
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
          'timer': {
            'id': 'timer-1',
            'label': 'query',
            'phase': 'start',
            'path': ['query'],
            'depth': 1,
          },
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
            'path': ['query'],
            'depth': 1,
            'outcome': 'success',
            'duration': const Duration(milliseconds: 5),
          },
        },
      });
    });

    test('reserved logsmith payload cannot be overwritten by caller attrs', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      final handle = timed.startOperation(
        'job',
        attrs: {
          'logsmith': {
            'timer': {
              'id': 'forged',
              'label': 'forged',
              'phase': 'forged',
              'path': ['forged'],
              'depth': 99,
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
          'timer': {
            'id': 'timer-1',
            'label': 'job',
            'phase': 'start',
            'path': ['job'],
            'depth': 1,
          },
        },
      });
      expect(records[1].attrs, {
        'safe': true,
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'job',
            'phase': 'end',
            'path': ['job'],
            'depth': 1,
            'outcome': 'success',
            'duration': const Duration(milliseconds: 3),
          },
        },
      });
    });

    test('invalid attrs fail before operation state changes', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      expect(
        () => timed.startOperation('job', attrs: {'bad': Object()}),
        throwsArgumentError,
      );
      expect(records, isEmpty);

      final handle = timed.startOperation('job');
      expect(_timer(records.last)['id'], 'timer-1');
      expect(() => handle.end(attrs: {'bad': Object()}), throwsArgumentError);
      time.advance(const Duration(milliseconds: 2));
      handle.end();

      expect(records, hasLength(2));
      expect(_timer(records.last)['duration'], const Duration(milliseconds: 2));
    });
  });

  group('operation timer identity and families', () {
    test('operations share the timer family ID sequence with named timers', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      timed.startTimer('named').end();
      timed.startOperation('manual').end();
      timed.time('lexical', (_) {});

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

    test('withAttrs shares the family and applies derived attrs', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        CallbackLogger(records.add, name: 'app'),
        timeSource: time,
      );
      final derived = timed.withAttrs({'service': 'billing'});

      final handle = derived.startOperation('job', attrs: {'job_id': 7});
      timed.startTimer('named').end();
      time.advance(const Duration(milliseconds: 4));
      handle.end();

      expect(records[0].attrs, {
        'service': 'billing',
        'job_id': 7,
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
      expect(
        _timer(records[2])['id'],
        'timer-2',
        reason: 'named timers and operations share the family sequence',
      );
      expect(_timer(records[3])['id'], 'timer-1');
      expect(records[3].attrs, {
        'service': 'billing',
        'job_id': 7,
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'job',
            'phase': 'end',
            'path': ['job'],
            'depth': 1,
            'outcome': 'success',
            'duration': const Duration(milliseconds: 4),
          },
        },
      });
    });

    test('independent pipelines have independent operation ID sequences', () {
      final recordsA = <Record>[];
      final recordsB = <Record>[];
      final timeA = ManualTimeSource();
      final timeB = ManualTimeSource();
      final a = TimerLogger(CallbackLogger(recordsA.add), timeSource: timeA);
      final b = TimerLogger(CallbackLogger(recordsB.add), timeSource: timeB);

      final handleA = a.startOperation('job');
      final handleB = b.startOperation('job');
      timeA.advance(const Duration(milliseconds: 4));
      timeB.advance(const Duration(milliseconds: 9));
      handleA.end();
      handleB.end();

      expect(_timer(recordsA.last)['id'], 'timer-1');
      expect(_timer(recordsB.last)['id'], 'timer-1');
      expect(
        _timer(recordsA.last)['duration'],
        const Duration(milliseconds: 4),
      );
      expect(
        _timer(recordsB.last)['duration'],
        const Duration(milliseconds: 9),
      );
    });
  });

  group('synchronous lexical operation timers', () {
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
      expect(_timer(records[1])['id'], 'timer-1');
      expect(_timer(records[1])['label'], 'parse');
      expect(_timer(records[1])['phase'], 'end');
      expect(_timer(records[1])['path'], ['parse']);
      expect(_timer(records[1])['depth'], 1);
      expect(_timer(records[1])['duration'], const Duration(milliseconds: 12));
      expect(records[1].attrs['source'], 'upload');
    });

    test('thrown errors record failure and rethrow unchanged', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final original = StateError('parse failed');
      final originalStack = StackTrace.fromString('package:app/parse.dart 7:3');

      Object? caught;
      StackTrace? caughtStack;
      try {
        timed.time<int>('parse', (measure) {
          time.advance(const Duration(milliseconds: 8));
          Error.throwWithStackTrace(original, originalStack);
        });
      } catch (error, stackTrace) {
        caught = error;
        caughtStack = stackTrace;
      }

      expect(caught, same(original));
      expect(caughtStack.toString(), originalStack.toString());
      expect(records, hasLength(2));
      final end = records[1];
      expect(end.level, Level.error);
      expect(end.message, 'operation failed: parse');
      expect(end.error, same(original));
      expect(end.stackTrace.toString(), originalStack.toString());
      expect(_timer(end)['outcome'], 'failure');
      expect(_timer(end)['duration'], const Duration(milliseconds: 8));
      expect(_timer(end)['path'], ['parse']);
    });

    test(
      'a Future returned from the sync form is only a returned value',
      () async {
        final records = <Record>[];
        final time = ManualTimeSource();
        final timed = TimerLogger(
          CallbackLogger(records.add),
          timeSource: time,
        );
        final gate = Completer<String>();

        final returned = timed.time('parse', (measure) {
          time.advance(const Duration(milliseconds: 3));
          return gate.future;
        });

        expect(records, hasLength(2));
        expect(_timer(records[1])['phase'], 'end');
        expect(_timer(records[1])['outcome'], 'success');
        expect(_timer(records[1])['duration'], const Duration(milliseconds: 3));

        time.advance(const Duration(seconds: 10));
        gate.complete('later');
        expect(await returned, 'later');
        expect(records, hasLength(2));
        expect(_timer(records[1])['duration'], const Duration(milliseconds: 3));
      },
    );

    test('sync form returning a failing Future ends immediately', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final original = StateError('deferred failure');

      final returned = timed.time('parse', (measure) {
        return Future<String>.error(original);
      });

      expect(records, hasLength(2));
      expect(records[1].level, Level.success);
      expect(_timer(records[1])['duration'], Duration.zero);
      await expectLater(returned, throwsA(same(original)));
      expect(records, hasLength(2));
    });
  });

  group('nested operation timers', () {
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

      expect(_timer(records[0]), {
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
      expect(_timer(records[2]), {
        'id': 'timer-3',
        'label': 'decode',
        'phase': 'start',
        'parent_id': 'timer-2',
        'path': ['request', 'query', 'decode'],
        'depth': 3,
      });
      expect(_timer(records[3]), {
        'id': 'timer-3',
        'label': 'decode',
        'phase': 'end',
        'parent_id': 'timer-2',
        'path': ['request', 'query', 'decode'],
        'depth': 3,
        'outcome': 'success',
        'duration': const Duration(milliseconds: 3),
      });
      expect(records[4].attrs, {
        'sql': 'select 1',
        'logsmith': {
          'timer': {
            'id': 'timer-2',
            'label': 'query',
            'phase': 'end',
            'parent_id': 'timer-1',
            'path': ['request', 'query'],
            'depth': 2,
            'outcome': 'success',
            'duration': const Duration(milliseconds: 5),
          },
        },
      });
      expect(_timer(records[5]), {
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
      expect(records[1].attrs, {
        'bytes': 10,
        'logsmith': {
          'timer': {
            'id': 'timer-2',
            'label': 'upload',
            'phase': 'start',
            'parent_id': 'timer-1',
            'path': ['request', 'upload'],
            'depth': 2,
          },
        },
      });
      expect(records[2].attrs, {
        'bytes': 10,
        'ok': true,
        'logsmith': {
          'timer': {
            'id': 'timer-2',
            'label': 'upload',
            'phase': 'end',
            'parent_id': 'timer-1',
            'path': ['request', 'upload'],
            'depth': 2,
            'outcome': 'success',
            'duration': const Duration(milliseconds: 4),
          },
        },
      });
      expect(_timer(records[3])['duration'], const Duration(milliseconds: 5));
    });

    test(
      'manual child handles follow cancellation and first-terminal-wins',
      () {
        final records = <Record>[];
        final time = ManualTimeSource();
        final timed = TimerLogger(
          CallbackLogger(records.add),
          timeSource: time,
        );

        timed.time('request', (parent) {
          final child = parent.startOperation('upload');
          time.advance(const Duration(milliseconds: 2));
          child.cancel(attrs: {'reason': 'aborted'});
          child.end(error: 'late failure');
          child.cancel();
        });

        expect(records, hasLength(4));
        final childEnd = records[2];
        expect(childEnd.level, Level.warning);
        expect(childEnd.message, 'operation cancelled: upload');
        expect(_timer(childEnd), {
          'id': 'timer-2',
          'label': 'upload',
          'phase': 'end',
          'parent_id': 'timer-1',
          'path': ['request', 'upload'],
          'depth': 2,
          'outcome': 'cancelled',
          'duration': const Duration(milliseconds: 2),
        });
        expect(childEnd.error, isNull);
      },
    );

    test('deeper mixed nesting keeps ordered path and direct parent_id', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);

      timed.time('request', (parent) {
        parent.time('stage', (stage) {
          final child = stage.startOperation('task');
          child.end();
        });
      });

      final taskStart = records.firstWhere(
        (record) =>
            _timer(record)['label'] == 'task' &&
            _timer(record)['phase'] == 'start',
      );
      expect(_timer(taskStart), {
        'id': 'timer-3',
        'label': 'task',
        'phase': 'start',
        'parent_id': 'timer-2',
        'path': ['request', 'stage', 'task'],
        'depth': 3,
      });
    });
  });

  group('measurement context', () {
    test('is not a logger and ordinary records stay ordinary', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        CallbackLogger(records.add, name: 'app'),
        timeSource: time,
      );

      timed.time('request', (measure) {
        expect(measure, isNot(isA<Logger>()));
        timed.info('ordinary', attrs: {'step': 1});
        timed.withAttrs({'service': 'api'}).info('derived');
        return null;
      });

      expect(records.map((record) => record.message), [
        'operation started: request',
        'ordinary',
        'derived',
        'operation completed: request',
      ]);
      expect(records[1].attrs, {'step': 1});
      expect(records[1].attrs.containsKey('logsmith'), isFalse);
      expect(records[2].attrs, {'service': 'api'});
      expect(records[2].attrs.containsKey('logsmith'), isFalse);
    });

    test('is invalid after its parent sync operation returns', () {
      final records = <Record>[];
      final timed = TimerLogger(
        CallbackLogger(records.add),
        timeSource: ManualTimeSource(),
      );
      late MeasurementContext captured;

      timed.time('request', (measure) {
        captured = measure;
        measure.time('child', (_) {});
      });

      var bodyRan = false;
      expect(() => captured.startOperation('late'), throwsStateError);
      expect(
        () => captured.time('late', (_) {
          bodyRan = true;
          return 1;
        }),
        throwsStateError,
      );
      expect(
        () => captured.timeAsync('late', (_) async {
          bodyRan = true;
          return 1;
        }),
        throwsStateError,
      );
      expect(bodyRan, isFalse);
    });

    test('child context is invalid after its own operation ends', () {
      final records = <Record>[];
      final timed = TimerLogger(
        CallbackLogger(records.add),
        timeSource: ManualTimeSource(),
      );

      timed.time('request', (parent) {
        late MeasurementContext childContext;
        parent.time('child', (child) {
          childContext = child;
          child.startOperation('grandchild').end();
        });

        expect(() => childContext.startOperation('late'), throwsStateError);
        expect(() => childContext.time('late', (_) => 1), throwsStateError);

        // The parent operation is still active.
        final sibling = parent.startOperation('sibling');
        sibling.end();
      });

      expect(
        records.map((record) => record.message),
        contains('operation completed: sibling'),
      );
    });

    test(
      'async context stays active until the returned future settles',
      () async {
        final records = <Record>[];
        final time = ManualTimeSource();
        final timed = TimerLogger(
          CallbackLogger(records.add),
          timeSource: time,
        );
        final gate = Completer<void>();
        late MeasurementContext captured;

        final pending = timed.timeAsync('request', (measure) async {
          captured = measure;
          await gate.future;
          // Still active after resuming inside the body.
          measure.time('inner', (_) {});
          return 'done';
        });

        // While pending, the parent operation is active.
        final sibling = captured.startOperation('sibling');
        sibling.end();

        gate.complete();
        expect(await pending, 'done');

        expect(() => captured.startOperation('late'), throwsStateError);
        expect(() => captured.time('late', (_) => 1), throwsStateError);
        expect(
          () => captured.timeAsync('late', (_) async => 1),
          throwsStateError,
        );
      },
    );
  });

  group('asynchronous lexical operation timers', () {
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

      expect(records, hasLength(1), reason: 'start is emitted synchronously');
      expect(records.single.level, Level.info);
      expect(records.single.message, 'operation started: load');
      expect(records.single.attrs, {
        'route': '/orders',
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'load',
            'phase': 'start',
            'path': ['load'],
            'depth': 1,
          },
        },
      });

      time.advance(const Duration(seconds: 5));
      gate.complete('rows');
      expect(await pending, 'rows');

      expect(records, hasLength(2));
      final end = records[1];
      expect(end.level, Level.success);
      expect(end.message, 'operation completed: load');
      expect(end.attrs, {
        'route': '/orders',
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'load',
            'phase': 'end',
            'path': ['load'],
            'depth': 1,
            'outcome': 'success',
            'duration': const Duration(milliseconds: 5025),
          },
        },
      });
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
        final originalStack = StackTrace.fromString(
          'package:app/load.dart 9:1',
        );
        final gate = Completer<void>();

        final pending = timed.timeAsync<String>('load', (measure) async {
          await gate.future;
          time.advance(const Duration(milliseconds: 7));
          Error.throwWithStackTrace(original, originalStack);
        });

        gate.complete();
        Object? caught;
        StackTrace? caughtStack;
        try {
          await pending;
        } catch (error, stackTrace) {
          caught = error;
          caughtStack = stackTrace;
        }

        expect(caught, same(original));
        expect(caughtStack.toString(), originalStack.toString());
        expect(records, hasLength(2));
        final end = records[1];
        expect(end.level, Level.error);
        expect(end.message, 'operation failed: load');
        expect(end.error, same(original));
        expect(end.stackTrace.toString(), originalStack.toString());
        expect(_timer(end)['outcome'], 'failure');
        expect(_timer(end)['duration'], const Duration(milliseconds: 7));
      },
    );

    test(
      'timeAsync handles a body that throws before returning a future',
      () async {
        final records = <Record>[];
        final time = ManualTimeSource();
        final timed = TimerLogger(
          CallbackLogger(records.add),
          timeSource: time,
        );
        final original = StateError('immediate failure');
        final originalStack = StackTrace.fromString(
          'package:app/load.dart 3:1',
        );

        final pending = timed.timeAsync<String>('load', (measure) {
          time.advance(const Duration(milliseconds: 2));
          Error.throwWithStackTrace(original, originalStack);
        });

        Object? caught;
        StackTrace? caughtStack;
        try {
          await pending;
        } catch (error, stackTrace) {
          caught = error;
          caughtStack = stackTrace;
        }

        expect(caught, same(original));
        expect(caughtStack.toString(), originalStack.toString());
        expect(records, hasLength(2));
        expect(records[1].level, Level.error);
        expect(_timer(records[1])['outcome'], 'failure');
        expect(_timer(records[1])['duration'], const Duration(milliseconds: 2));
      },
    );

    test(
      'concurrent operations interleave with independent durations',
      () async {
        final records = <Record>[];
        final time = ManualTimeSource();
        final timed = TimerLogger(
          CallbackLogger(records.add),
          timeSource: time,
        );
        final slow = Completer<String>();
        final fast = Completer<String>();

        final slowFuture = timed.timeAsync('slow', (measure) async {
          return slow.future;
        });
        time.advance(const Duration(milliseconds: 10));
        final fastFuture = timed.timeAsync('fast', (measure) async {
          return fast.future;
        });
        time.advance(const Duration(milliseconds: 5));
        fast.complete('f');
        expect(await fastFuture, 'f');

        time.advance(const Duration(milliseconds: 20));
        slow.complete('s');
        expect(await slowFuture, 's');

        expect(records.map((record) => record.message), [
          'operation started: slow',
          'operation started: fast',
          'operation completed: fast',
          'operation completed: slow',
        ]);
        final fastEnd = records[2];
        final slowEnd = records[3];
        expect(_timer(fastEnd)['id'], 'timer-2');
        expect(_timer(fastEnd)['path'], ['fast']);
        expect(_timer(fastEnd)['duration'], const Duration(milliseconds: 5));
        expect(_timer(slowEnd)['id'], 'timer-1');
        expect(_timer(slowEnd)['path'], ['slow']);
        expect(_timer(slowEnd)['duration'], const Duration(milliseconds: 35));
      },
    );

    test('nested async operations keep identity across interleaving', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final childGate = Completer<void>();

      final pending = timed.timeAsync('request', (parent) async {
        final childFuture = parent.timeAsync('upload', (child) async {
          await childGate.future;
          return 'uploaded';
        }, attrs: {'bytes': 12});
        time.advance(const Duration(milliseconds: 3));
        childGate.complete();
        expect(await childFuture, 'uploaded');
        time.advance(const Duration(milliseconds: 2));
        return 'ok';
      });

      expect(await pending, 'ok');
      expect(records.map((record) => record.message), [
        'operation started: request',
        'operation started: upload',
        'operation completed: upload',
        'operation completed: request',
      ]);
      expect(_timer(records[1]), {
        'id': 'timer-2',
        'label': 'upload',
        'phase': 'start',
        'parent_id': 'timer-1',
        'path': ['request', 'upload'],
        'depth': 2,
      });
      expect(records[1].attrs['bytes'], 12);
      expect(_timer(records[2]), {
        'id': 'timer-2',
        'label': 'upload',
        'phase': 'end',
        'parent_id': 'timer-1',
        'path': ['request', 'upload'],
        'depth': 2,
        'outcome': 'success',
        'duration': const Duration(milliseconds: 3),
      });
      expect(_timer(records[3]), {
        'id': 'timer-1',
        'label': 'request',
        'phase': 'end',
        'path': ['request'],
        'depth': 1,
        'outcome': 'success',
        'duration': const Duration(milliseconds: 5),
      });
    });

    test('a never-settling future never emits an end record', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final never = Completer<void>();

      unawaited(timed.timeAsync('stuck', (measure) => never.future));
      time.advance(const Duration(seconds: 30));

      expect(records, hasLength(1));
      expect(records.single.message, 'operation started: stuck');
      expect(records.single.attrs['logsmith'], {
        'timer': {
          'id': 'timer-1',
          'label': 'stuck',
          'phase': 'start',
          'path': ['stuck'],
          'depth': 1,
        },
      });
    });
  });

  group('lexical emission containment', () {
    test('sync logging failure cannot replace the callback result', () {
      final diagnostics = _RecordingSink();
      final timed = TimerLogger(_ThrowingLogger());
      late int result;

      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () {
          result = timed.time('parse', (measure) {
            return 7;
          });
        },
      );

      expect(result, 7);
      expect(diagnostics.text, contains('operation timer start failed'));
      expect(diagnostics.text, contains('operation timer end failed'));
    });

    test('sync logging failure cannot mask the callback error', () {
      final diagnostics = _RecordingSink();
      final timed = TimerLogger(_ThrowingLogger());
      final original = StateError('callback failed');
      final originalStack = StackTrace.fromString('package:app/parse.dart 4:2');

      Object? caught;
      StackTrace? caughtStack;
      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () {
          try {
            timed.time<int>('parse', (measure) {
              Error.throwWithStackTrace(original, originalStack);
            });
          } catch (error, stackTrace) {
            caught = error;
            caughtStack = stackTrace;
          }
        },
      );

      expect(caught, same(original));
      expect(caughtStack.toString(), originalStack.toString());
      expect(diagnostics.text, contains('operation timer start failed'));
      expect(diagnostics.text, contains('operation timer end failed'));
    });

    test(
      'async logging failure cannot replace the result or mask errors',
      () async {
        final diagnostics = _RecordingSink();
        final timed = TimerLogger(_ThrowingLogger());

        final value = await runWithAdapterDiagnosticSink(
          diagnosticSink: diagnostics,
          body: () => timed.timeAsync('load', (measure) async => 5),
        );
        expect(value, 5);
        expect(diagnostics.text, contains('operation timer start failed'));
        expect(diagnostics.text, contains('operation timer end failed'));

        final original = StateError('load failed');
        final originalStack = StackTrace.fromString(
          'package:app/load.dart 6:4',
        );
        final diagnostics2 = _RecordingSink();
        Object? caught;
        StackTrace? caughtStack;
        await runWithAdapterDiagnosticSink(
          diagnosticSink: diagnostics2,
          body: () async {
            try {
              await timed.timeAsync<int>('load', (measure) async {
                Error.throwWithStackTrace(original, originalStack);
              });
            } catch (error, stackTrace) {
              caught = error;
              caughtStack = stackTrace;
            }
          },
        );
        expect(caught, same(original));
        expect(caughtStack.toString(), originalStack.toString());
        expect(diagnostics2.text, contains('operation timer start failed'));
        expect(diagnostics2.text, contains('operation timer end failed'));
      },
    );
  });

  group('non-timer pipelines', () {
    test(
      'operation timer operations throw StateError without timer capability',
      () {
        final loggers = <Logger>[
          SilentLogger(),
          CallbackLogger((_) {}),
          AsyncLogger(SilentLogger()),
          CompositeLogger([SilentLogger(), CallbackLogger((_) {})]),
          ControlledLogger(SilentLogger()),
        ];

        for (final logger in loggers) {
          expect(() => logger.startOperation('job'), throwsStateError);
          var bodyRan = false;
          expect(
            () => logger.time('job', (_) {
              bodyRan = true;
              return 1;
            }),
            throwsStateError,
          );
          expect(
            () => logger.timeAsync('job', (_) async {
              bodyRan = true;
              return 1;
            }),
            throwsStateError,
          );
          expect(bodyRan, isFalse);
        }
      },
    );
  });

  group('operation timers and delivery control', () {
    test('suppressed lifecycle delivery does not change timer state', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        _ThresholdLogger(CallbackLogger(records.add), minimum: Level.warning),
        timeSource: time,
      );

      final handle = timed.startOperation('job', attrs: {'route': '/orders'});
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
            'label': 'job',
            'phase': 'end',
            'path': ['job'],
            'depth': 1,
            'outcome': 'failure',
            'duration': const Duration(milliseconds: 12),
          },
        },
      });
    });

    test('controlled filtering suppresses records without changing timers', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final controller = RuntimeController(timeSource: time)
        ..minimumLevel = Level.error;
      final controlled = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );
      final timed = TimerLogger(controlled, timeSource: time);

      timed.time('successful', (measure) {
        time.advance(const Duration(milliseconds: 5));
      });
      expect(records, isEmpty);
      expect(controller.counters.filtered, 2);

      final handle = timed.startOperation('failing');
      time.advance(const Duration(milliseconds: 9));
      handle.end(error: 'boom');
      handle.end();

      expect(records, hasLength(1));
      final end = records.single;
      expect(end.level, Level.error);
      expect(_timer(end)['duration'], const Duration(milliseconds: 9));
      expect(_timer(end)['outcome'], 'failure');
    });

    test('paused delivery never pauses measured operation time', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final controller = RuntimeController(timeSource: time);
      final controlled = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );
      final timed = TimerLogger(controlled, timeSource: time);
      final gate = Completer<void>();

      controller.pause();
      final pending = timed.timeAsync('load', (measure) async {
        await gate.future;
        return 'ok';
      });

      expect(records, isEmpty);
      time.advance(const Duration(milliseconds: 100));
      gate.complete();
      expect(await pending, 'ok');
      time.advance(const Duration(seconds: 5));
      expect(records, isEmpty);

      controller.resume();
      expect(records, hasLength(2));
      expect(records[0].message, 'operation started: load');
      expect(records[1].message, 'operation completed: load');
      expect(
        _timer(records[1])['duration'],
        const Duration(milliseconds: 100),
        reason: 'duration is measured at completion, not at replay delivery',
      );
      expect(controller.counters.replayed, 2);
    });

    test(
      'closed controlled delivery drops late records without timer errors',
      () async {
        final diagnostics = _RecordingSink();
        final records = <Record>[];
        final time = ManualTimeSource();
        final controlled = ControlledLogger(CallbackLogger(records.add));
        final timed = TimerLogger(controlled, timeSource: time);

        final handle = timed.startOperation('job');
        await timed.close();
        expect(records, hasLength(1));

        time.advance(const Duration(milliseconds: 5));
        runWithAdapterDiagnosticSink(
          diagnosticSink: diagnostics,
          body: () {
            handle.end();
            handle.end();
          },
        );

        expect(records, hasLength(1));
        expect(diagnostics.text, contains('controlled logger is closed'));
      },
    );

    test('duration is measured before asynchronous delivery', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final async = AsyncLogger(CallbackLogger(records.add), capacity: 8);
      final timed = TimerLogger(async, timeSource: time);

      final handle = timed.startOperation('load');
      time.advance(const Duration(milliseconds: 100));
      handle.end();
      time.advance(const Duration(seconds: 5));

      expect(records, isEmpty);
      await timed.flush();
      expect(records, hasLength(2));
      expect(_timer(records[0])['phase'], 'start');
      expect(_timer(records[1])['phase'], 'end');
      expect(_timer(records[1])['duration'], const Duration(milliseconds: 100));
    });

    test(
      'async operation duration is independent of delayed async delivery',
      () async {
        final records = <Record>[];
        final time = ManualTimeSource();
        final async = AsyncLogger(CallbackLogger(records.add), capacity: 8);
        final timed = TimerLogger(async, timeSource: time);
        final gate = Completer<void>();

        final pending = timed.timeAsync('load', (measure) async {
          await gate.future;
          return 'ok';
        });
        time.advance(const Duration(milliseconds: 100));
        gate.complete();
        expect(await pending, 'ok');
        time.advance(const Duration(seconds: 5));
        await timed.flush();

        expect(records, hasLength(2));
        expect(_timer(records[0])['phase'], 'start');
        expect(_timer(records[1])['phase'], 'end');
        expect(
          _timer(records[1])['duration'],
          const Duration(milliseconds: 100),
        );
      },
    );

    test('wrappers can delegate timer capability for operations', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final wrapper = _OperationDelegatingLogger(timed);

      final result = wrapper.time('request', (parent) {
        time.advance(const Duration(milliseconds: 4));
        final child = parent.startOperation('upload');
        time.advance(const Duration(milliseconds: 2));
        child.end();
        return 'ok';
      });

      expect(result, 'ok');
      expect(records.map((record) => record.message), [
        'operation started: request',
        'operation started: upload',
        'operation completed: upload',
        'operation completed: request',
      ]);
      expect(records[0].attrs, {
        'wrapped': true,
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'request',
            'phase': 'start',
            'path': ['request'],
            'depth': 1,
          },
        },
      });
      expect(records[1].attrs, {
        'wrapped': true,
        'logsmith': {
          'timer': {
            'id': 'timer-2',
            'label': 'upload',
            'phase': 'start',
            'parent_id': 'timer-1',
            'path': ['request', 'upload'],
            'depth': 2,
          },
        },
      });
      expect(records[2].attrs['wrapped'], isTrue);
      expect(records[3].attrs['wrapped'], isTrue);
      expect(_timer(records[3])['duration'], const Duration(milliseconds: 6));

      final nonTimer = _OperationDelegatingLogger(SilentLogger());
      expect(timerBindingOf(nonTimer), isNull);
      expect(() => nonTimer.startOperation('job'), throwsStateError);
    });

    test('structured sink output keeps path, depth, and microseconds', () {
      final buffer = StringBuffer();
      final time = ManualTimeSource();
      final timed = TimerLogger(
        SinkLogger(buffer, errorThreshold: null),
        timeSource: time,
      );

      timed.time('request', (parent) {
        parent.time('query', (_) {
          time.advance(const Duration(milliseconds: 1500));
        });
      });

      final lines = buffer.toString().trimRight().split('\n');
      expect(lines, hasLength(4));
      final queryStart = jsonDecode(lines[1]) as Map<String, Object?>;
      final queryEnd = jsonDecode(lines[2]) as Map<String, Object?>;
      expect(((queryStart['attrs']! as Map)['logsmith']! as Map)['timer'], {
        'id': 'timer-2',
        'label': 'query',
        'phase': 'start',
        'parent_id': 'timer-1',
        'path': ['request', 'query'],
        'depth': 2,
      });
      expect(((queryEnd['attrs']! as Map)['logsmith']! as Map)['timer'], {
        'id': 'timer-2',
        'label': 'query',
        'phase': 'end',
        'parent_id': 'timer-1',
        'path': ['request', 'query'],
        'depth': 2,
        'outcome': 'success',
        'duration': 1500000,
      });
      expect(queryEnd['level'], 'SUCCESS');
    });

    test('operations are not named timers for label convenience', () {
      final records = <Record>[];
      final timed = TimerLogger(
        CallbackLogger(records.add),
        timeSource: ManualTimeSource(),
      );

      timed.startOperation('load');
      expect(() => timed.endTimer('load'), throwsStateError);
      expect(() => timed.cancelTimer('load'), throwsStateError);

      timed.startTimer('load').end();
      expect(records, hasLength(3));
      expect(_timer(records[1])['id'], 'timer-2');
    });
  });
  group('operation timers and repeat coalescing', () {
    test('otherwise identical operations do not coalesce by default', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        );
      final log = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );
      final timed = TimerLogger(log, timeSource: time);

      void load() {
        timed.time('load', (measure) {
          time.advance(const Duration(milliseconds: 5));
        }, attrs: {'route': '/orders'});
      }

      load();
      load();
      time.advance(const Duration(seconds: 10));

      expect(controller.counters.coalesced, 0);
      expect(records.map((record) => record.message), [
        'operation started: load',
        'operation completed: load',
        'operation started: load',
        'operation completed: load',
      ]);
      expect(_timer(records[0])['id'], 'timer-1');
      expect(_timer(records[2])['id'], 'timer-2');
    });

    test(
      'a custom repeat key can intentionally coalesce repeated operations',
      () {
        final time = ManualTimeSource();
        final records = <Record>[];
        final controller = RuntimeController(timeSource: time)
          ..repeatPolicy = RepeatCoalescingPolicy(
            window: const Duration(seconds: 10),
            passThrough: 2,
            key: (record) {
              final logsmith = record.attrs['logsmith'];
              final timer = logsmith is Map ? logsmith['timer'] : null;
              if (timer is! Map) return null;
              // Ignore the per-instance timer identity, phase, outcome, and
              // duration so repeated operations share one repeat burst.
              return '${timer['label']}|${record.attrs['route']}';
            },
          );
        final log = ControlledLogger(
          CallbackLogger(records.add, name: 'app'),
          controller: controller,
        );
        final timed = TimerLogger(log, timeSource: time);

        void load() {
          timed.time('load', (measure) {
            time.advance(const Duration(milliseconds: 5));
          }, attrs: {'route': '/orders'});
        }

        load();
        load();

        expect(records.map((record) => record.message), [
          'operation started: load',
          'operation completed: load',
        ]);
        expect(controller.counters.coalesced, 2);

        time.advance(const Duration(seconds: 10));

        expect(records, hasLength(3));
        final summary = records.last;
        expect(summary.level, Level.info);
        expect(summary.message, 'operation started: load');
        final logsmith = summary.attrs['logsmith']! as Map;
        expect(logsmith['timer'], {
          'id': 'timer-1',
          'label': 'load',
          'phase': 'start',
          'path': ['load'],
          'depth': 1,
        });
        expect(logsmith['repeat'], {
          'suppressed': 2,
          'window': const Duration(seconds: 10),
          'pass_through': 2,
        });
      },
    );
  });

  group('operation timers and structural grouping', () {
    test('grouped loggers keep operation timer payload top-level', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(CallbackLogger(records.add), timeSource: time);
      final grouped = timed.withGroup('db').withAttrs({'pool': 'primary'});

      grouped.time('query', (parent) {
        time.advance(const Duration(milliseconds: 3));
        final child = parent.startOperation('fetch', attrs: {'rows': 2});
        time.advance(const Duration(milliseconds: 2));
        child.end();
      }, attrs: {'sql': 'select 1'});

      expect(records, hasLength(4));
      expect(records[0].attrs, {
        'db': {'pool': 'primary', 'sql': 'select 1'},
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'query',
            'phase': 'start',
            'path': ['query'],
            'depth': 1,
          },
        },
      });
      expect(records[1].attrs, {
        'db': {'pool': 'primary', 'rows': 2},
        'logsmith': {
          'timer': {
            'id': 'timer-2',
            'label': 'fetch',
            'phase': 'start',
            'parent_id': 'timer-1',
            'path': ['query', 'fetch'],
            'depth': 2,
          },
        },
      });
      expect(records[2].attrs, {
        'db': {'pool': 'primary', 'rows': 2},
        'logsmith': {
          'timer': {
            'id': 'timer-2',
            'label': 'fetch',
            'phase': 'end',
            'parent_id': 'timer-1',
            'path': ['query', 'fetch'],
            'depth': 2,
            'outcome': 'success',
            'duration': const Duration(milliseconds: 2),
          },
        },
      });
      expect(records[3].attrs, {
        'db': {'pool': 'primary', 'sql': 'select 1'},
        'logsmith': {
          'timer': {
            'id': 'timer-1',
            'label': 'query',
            'phase': 'end',
            'path': ['query'],
            'depth': 1,
            'outcome': 'success',
            'duration': const Duration(milliseconds: 5),
          },
        },
      });
    });
  });
}
