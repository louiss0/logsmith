import 'dart:async';
import 'dart:convert';

import 'package:logsmith/logsmith.dart';
import 'package:logsmith/src/color.dart' show stripAnsi;
import 'package:logsmith/src/v2/fallback_diagnostics.dart'
    show runWithAdapterDiagnosticSink;
import 'package:logsmith/src/v2/machine_logger.dart'
    show runWithMachineLoggerSinks;
import 'package:logsmith/src/v2/terminal_logger.dart'
    show runWithTerminalLoggerSinks;
import 'package:test/test.dart';

Map<String, Object?> _logsmith(Record record) =>
    (record.attrs['logsmith']! as Map).cast<String, Object?>();

Map<String, Object?> _scope(Record record) =>
    (_logsmith(record)['scope']! as Map).cast<String, Object?>();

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

({StringBuffer stdout, StringBuffer stderr}) _captureTerminal(
  void Function() body,
) {
  final stdout = StringBuffer();
  final stderr = StringBuffer();
  runWithTerminalLoggerSinks(
    stdoutSink: stdout,
    stderrSink: stderr,
    body: body,
  );
  return (stdout: stdout, stderr: stderr);
}

void main() {
  group('manual visual scopes', () {
    test('startScope emits a begin record and end emits a success record', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add, name: 'app');

      final scope = log.startScope('checkout', attrs: {'order_id': 'ord-1'});
      expect(scope, isA<ScopeLogger>());
      expect(scope.name, 'app');

      scope.info('payment started', attrs: {'amount': 42});
      scope.end(attrs: {'rows': 3});

      expect(records, hasLength(3));

      final begin = records[0];
      expect(begin.level, Level.info);
      expect(begin.message, contains('checkout'));
      expect(begin.attrs, {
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

      final member = records[1];
      expect(member.level, Level.info);
      expect(member.message, 'payment started');
      expect(member.attrs, {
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

      final end = records[2];
      expect(end.level, Level.success);
      expect(end.message, contains('checkout'));
      final endScope = _scope(end);
      expect(endScope['id'], 'scope-1');
      expect(endScope['path'], ['checkout']);
      expect(endScope['depth'], 1);
      expect(endScope['phase'], 'end');
      expect(endScope['outcome'], 'success');
      expect(endScope['duration'], isA<Duration>());
      expect(end.attrs['order_id'], 'ord-1');
      expect(end.attrs['rows'], 3);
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
      expect(_scope(records[1])['outcome'], 'cancelled');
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
      expect(records[3].attrs, {
        'order_id': 'ord-1',
        'service': 'billing',
        'rows': 2,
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
        expect(_scope(records[0]), {
          'id': 'scope-1',
          'path': ['checkout'],
          'depth': 1,
          'phase': 'begin',
        });
        expect(_scope(records[1]), {
          'id': 'scope-2',
          'parent_id': 'scope-1',
          'path': ['checkout', 'payment'],
          'depth': 2,
          'phase': 'begin',
        });
        expect(records[1].attrs['method'], 'card');
        expect(_scope(records[2]), {
          'id': 'scope-2',
          'parent_id': 'scope-1',
          'path': ['checkout', 'payment'],
          'depth': 2,
        });
        expect(_scope(records[3]), {
          'id': 'scope-1',
          'path': ['checkout'],
          'depth': 1,
        });
        expect(records[4].attrs.containsKey('logsmith'), isFalse);
        expect(_scope(records[5]), {
          'id': 'scope-2',
          'parent_id': 'scope-1',
          'path': ['checkout', 'payment'],
          'depth': 2,
          'phase': 'end',
          'outcome': 'success',
          'duration': isA<Duration>(),
        });
        expect(_scope(records[6]), {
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

      expect(_scope(records[0])['id'], 'scope-1');
      expect(_scope(records[0])['path'], ['first']);
      expect(_scope(records[0]).containsKey('parent_id'), isFalse);
      expect(_scope(records[1])['id'], 'scope-2');
      expect(_scope(records[1])['path'], ['second']);
      expect(_scope(records[1]).containsKey('parent_id'), isFalse);
      expect(_scope(records[5])['outcome'], 'cancelled');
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

    test('invalid attrs fail at the boundary before consuming a scope id', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add);

      expect(
        () => log.startScope('bad', attrs: {'bad': Object()}),
        throwsArgumentError,
      );
      expect(records, isEmpty);

      final scope = log.startScope('good');
      expect(_scope(records.single)['id'], 'scope-1');
      expect(() => scope.end(attrs: {'bad': Object()}), throwsArgumentError);
      scope.end();
      expect(records, hasLength(2));
      expect(_scope(records.last)['outcome'], 'success');
    });

    test(
      'manual begin emission failure rethrows without returning a scope',
      () {
        final log = _ThrowingLogger();

        expect(() => log.startScope('checkout'), throwsStateError);
        expect(log.attempts, 1);
      },
    );
  });

  group('lexical visual scopes', () {
    test('scope returns the callback result and ends as success', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add);

      final result = log.scope('checkout', (scope) {
        scope.info('cart loaded');
        return 42;
      });

      expect(result, 42);
      expect(records, hasLength(3));
      expect(records[0].level, Level.info);
      expect(records[1].attrs['logsmith'], {
        'scope': {
          'id': 'scope-1',
          'path': ['checkout'],
          'depth': 1,
        },
      });
      expect(records[2].level, Level.success);
      expect(_scope(records[2])['outcome'], 'success');
    });

    test('scope records failure and rethrows the original error unchanged', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add);
      final failure = StateError('boom');
      final stack = StackTrace.fromString('#0 test frame');

      Object? caught;
      try {
        log.scope<void>('checkout', (scope) {
          scope.info('before failure');
          Error.throwWithStackTrace(failure, stack);
        });
      } catch (error) {
        caught = error;
      }

      expect(identical(caught, failure), isTrue);
      expect(records, hasLength(3));
      final end = records[2];
      expect(end.level, Level.error);
      expect(identical(end.error, failure), isTrue);
      expect(end.stackTrace, isNotNull);
      expect(_scope(end)['outcome'], 'failure');
    });

    test(
      'synchronous scope ends when callback returns even with a Future',
      () async {
        final records = <Record>[];
        final log = CallbackLogger(records.add);
        final completer = Completer<int>();

        final returned = log.scope('checkout', (scope) {
          scope.info('returning future');
          return completer.future;
        });

        expect(returned, isA<Future<int>>());
        expect(records, hasLength(3));
        expect(records.last.level, Level.success);
        completer.complete(7);
        expect(await returned, 7);
      },
    );

    test('scopeAsync ends when the returned future settles', () async {
      final records = <Record>[];
      final log = CallbackLogger(records.add);
      final completer = Completer<int>();

      final pending = log.scopeAsync('sync', (scope) {
        scope.info('uploading');
        return completer.future;
      });

      await pumpEventQueue();
      expect(records, hasLength(2));
      completer.complete(9);
      expect(await pending, 9);
      expect(records, hasLength(3));
      expect(records.last.level, Level.success);
      expect(_scope(records.last)['outcome'], 'success');
    });

    test(
      'scopeAsync records failure and completes with the original error',
      () async {
        final records = <Record>[];
        final log = CallbackLogger(records.add);
        final failure = const FormatException('upload failed');

        Object? caught;
        try {
          await log.scopeAsync<int>('sync', (scope) async {
            await Future<void>.value();
            throw failure;
          });
        } catch (error) {
          caught = error;
        }

        expect(identical(caught, failure), isTrue);
        expect(records, hasLength(2));
        final end = records.last;
        expect(end.level, Level.error);
        expect(identical(end.error, failure), isTrue);
        expect(end.stackTrace, isNotNull);
        expect(_scope(end)['outcome'], 'failure');
      },
    );

    test('scopeAsync contains a synchronous throw from the callback', () async {
      final records = <Record>[];
      final log = CallbackLogger(records.add);

      await expectLater(
        log.scopeAsync<int>('sync', (scope) => throw StateError('sync boom')),
        throwsStateError,
      );

      expect(records, hasLength(2));
      expect(records.last.level, Level.error);
      expect(_scope(records.last)['outcome'], 'failure');
    });

    test('lexical logging failures cannot mask result or error', () {
      final diagnostics = StringBuffer();
      final log = _ThrowingLogger();

      final result = runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () => log.scope('checkout', (_) => 5),
      );
      expect(result, 5);

      Object? caught;
      try {
        runWithAdapterDiagnosticSink(
          diagnosticSink: diagnostics,
          body: () => log.scope<void>(
            'checkout',
            (_) => throw const FormatException('original'),
          ),
        );
      } catch (error) {
        caught = error;
      }
      expect(caught, isA<FormatException>());
      expect((caught! as FormatException).message, 'original');
      expect(diagnostics.toString(), contains('scope start failed'));
      expect(diagnostics.toString(), contains('scope end failed'));
    });

    test(
      'async lexical logging failures cannot mask result or error',
      () async {
        final diagnostics = StringBuffer();
        final log = _ThrowingLogger();

        final result = await runWithAdapterDiagnosticSink(
          diagnosticSink: diagnostics,
          body: () => log.scopeAsync('sync', (_) async => 8),
        );
        expect(result, 8);

        Object? caught;
        try {
          await runWithAdapterDiagnosticSink(
            diagnosticSink: diagnostics,
            body: () => log.scopeAsync<void>(
              'sync',
              (_) async => throw const FormatException('async original'),
            ),
          );
        } catch (error) {
          caught = error;
        }
        expect(caught, isA<FormatException>());
        expect((caught! as FormatException).message, 'async original');
        expect(diagnostics.toString(), contains('scope start failed'));
        expect(diagnostics.toString(), contains('scope end failed'));
      },
    );

    test('lexical scope called on a scope logger creates a nested scope', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add);

      final root = log.startScope('checkout');
      final result = root.scope('payment', (child) {
        child.info('inside');
        return 3;
      });
      root.end();

      expect(result, 3);
      expect(records, hasLength(5));
      expect(_scope(records[1]), {
        'id': 'scope-2',
        'parent_id': 'scope-1',
        'path': ['checkout', 'payment'],
        'depth': 2,
        'phase': 'begin',
      });
      expect(_scope(records[2]), {
        'id': 'scope-2',
        'parent_id': 'scope-1',
        'path': ['checkout', 'payment'],
        'depth': 2,
      });
      expect(_scope(records[3])['outcome'], 'success');
    });

    test(
      'lexical scope is not ended by an explicit cancel already recorded',
      () {
        final records = <Record>[];
        final log = CallbackLogger(records.add);

        log.scope('checkout', (scope) {
          scope.cancel(attrs: {'reason': 'superseded'});
        });

        expect(records, hasLength(2));
        expect(_scope(records.last)['outcome'], 'cancelled');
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
      expect(_scope(records[2])['id'], 'scope-1');
    });
  });

  group('timer capability delegation', () {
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
          _scope(records[1])['duration'],
          const Duration(milliseconds: 12),
        );
        expect(_scope(records[1])['outcome'], 'success');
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
      final start = records[1];
      expect(start.level, Level.info);
      expect(start.attrs, {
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
      final end = records[2];
      expect(end.level, Level.success);
      expect(end.attrs, {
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

    test(
      'scoped operation timers started through a scope carry membership',
      () {
        final records = <Record>[];
        final time = ManualTimeSource();
        final timed = TimerLogger(
          CallbackLogger(records.add, name: 'app'),
          timeSource: time,
        );

        final scope = timed.startScope('checkout');
        final result = scope.time('parse', (measure) {
          time.advance(const Duration(milliseconds: 4));
          return 7;
        });
        time.advance(const Duration(milliseconds: 2));
        scope.end();

        expect(result, 7);
        expect(records, hasLength(4));
        final start = records[1];
        expect(start.attrs, {
          'logsmith': {
            'timer': {
              'id': 'timer-1',
              'label': 'parse',
              'phase': 'start',
              'path': ['parse'],
              'depth': 1,
            },
            'scope': {
              'id': 'scope-1',
              'path': ['checkout'],
              'depth': 1,
            },
          },
        });
        final end = records[2];
        expect(end.attrs, {
          'logsmith': {
            'timer': {
              'id': 'timer-1',
              'label': 'parse',
              'phase': 'end',
              'path': ['parse'],
              'depth': 1,
              'outcome': 'success',
              'duration': const Duration(milliseconds: 4),
            },
            'scope': {
              'id': 'scope-1',
              'path': ['checkout'],
              'depth': 1,
            },
          },
        });
      },
    );

    test('scope duration is computed before asynchronous delivery', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        AsyncLogger(CallbackLogger(records.add, name: 'app')),
        timeSource: time,
      );

      final scope = timed.startScope('checkout');
      time.advance(const Duration(milliseconds: 5));
      scope.end();
      time.advance(const Duration(milliseconds: 100));
      await pumpEventQueue();

      expect(records, hasLength(2));
      expect(_scope(records.last)['duration'], const Duration(milliseconds: 5));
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
      'grouped and scoped combinations preserve grouped attrs and membership',
      () {
        final records = <Record>[];
        final time = ManualTimeSource();
        final timed = TimerLogger(
          CallbackLogger(records.add, name: 'app'),
          timeSource: time,
        );

        final groupedScope = timed
            .withGroup('db')
            .startScope('checkout')
            .withAttrs({'service': 'billing'});
        groupedScope.info('query', attrs: {'rows': 3});
        final handle = groupedScope.startTimer(
          'load',
          attrs: {'route': '/orders'},
        );
        time.advance(const Duration(milliseconds: 6));
        handle.end(attrs: {'rows': 4});
        groupedScope.end();

        expect(records, hasLength(5));
        expect(records[1].attrs, {
          'db': {'service': 'billing', 'rows': 3},
          'logsmith': {
            'scope': {
              'id': 'scope-1',
              'path': ['checkout'],
              'depth': 1,
            },
          },
        });
        expect(records[2].attrs, {
          'db': {'service': 'billing', 'route': '/orders'},
          'logsmith': {
            'timer': {'id': 'timer-1', 'label': 'load', 'phase': 'start'},
            'scope': {
              'id': 'scope-1',
              'path': ['checkout'],
              'depth': 1,
            },
          },
        });
        expect(records[3].attrs, {
          'db': {'service': 'billing', 'route': '/orders', 'rows': 4},
          'logsmith': {
            'timer': {
              'id': 'timer-1',
              'label': 'load',
              'phase': 'end',
              'outcome': 'success',
              'duration': const Duration(milliseconds: 6),
            },
            'scope': {
              'id': 'scope-1',
              'path': ['checkout'],
              'depth': 1,
            },
          },
        });
      },
    );

    test('nested scope through grouped scope keeps group attrs and parent identity', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        CallbackLogger(records.add, name: 'app'),
        timeSource: time,
      );

      final root = timed.startScope('checkout');
      final grouped = root.withGroup('db');
      final child = grouped.startScope('payment', attrs: {'method': 'card'});
      child.info('capture', attrs: {'rows': 2});
      child.end();
      root.end();

      expect(records, hasLength(5));
      expect(_scope(records[1]), {
        'id': 'scope-2',
        'parent_id': 'scope-1',
        'path': ['checkout', 'payment'],
        'depth': 2,
        'phase': 'begin',
      });
      expect(records[1].attrs['db'], {'method': 'card'});
      expect(records[2].attrs, {
        'db': {'method': 'card', 'rows': 2},
        'logsmith': {
          'scope': {
            'id': 'scope-2',
            'parent_id': 'scope-1',
            'path': ['checkout', 'payment'],
            'depth': 2,
          },
        },
      });
      expect(records[3].attrs['db'], {'method': 'card'});
      expect(_scope(records[3])['outcome'], 'success');
    });

    test('scope.withGroup keeps grouped attrs and scope membership', () {
      final records = <Record>[];
      final time = ManualTimeSource();
      final timed = TimerLogger(
        CallbackLogger(records.add, name: 'app'),
        timeSource: time,
      );

      final scope = timed.startScope('checkout');
      final grouped = scope.withGroup('db');
      grouped.info('query', attrs: {'rows': 3});
      final handle = grouped.startTimer('load');
      time.advance(const Duration(milliseconds: 1));
      handle.end();
      scope.end();

      expect(records, hasLength(5));
      expect(records[1].attrs, {
        'db': {'rows': 3},
        'logsmith': {
          'scope': {
            'id': 'scope-1',
            'path': ['checkout'],
            'depth': 1,
          },
        },
      });
      expect(records[2].attrs, {
        'logsmith': {
          'timer': {'id': 'timer-1', 'label': 'load', 'phase': 'start'},
          'scope': {
            'id': 'scope-1',
            'path': ['checkout'],
            'depth': 1,
          },
        },
      });
    });
  });

  group('terminal rendering', () {
    test(
      'nested and interleaved scopes render breadcrumbs, depth, and markers',
      () {
        final time = ManualTimeSource();
        final captured = _captureTerminal(() {
          final log = TimerLogger(
            TerminalLogger.singleLine(
              name: 'app',
              colorMode: TerminalColorMode.never,
              stderrThreshold: null,
            ),
            timeSource: time,
          );
          final checkout = log.startScope(
            'checkout',
            attrs: {'order_id': 'ord-1'},
          );
          final payment = checkout.startScope('payment');
          final inventory = log.startScope('inventory');

          checkout.info('cart loaded');
          payment.info('capture started');
          inventory.warning('inventory response was slow');
          payment.error('capture failed');
          time.advance(const Duration(milliseconds: 812));
          payment.cancel();
          time.advance(const Duration(milliseconds: 600));
          checkout.end();
          time.advance(const Duration(milliseconds: 500));
          inventory.end();
        });

        final output = stripAnsi(captured.stdout.toString());
        final lines = output.trimRight().split('\n');
        expect(captured.stderr.toString(), isEmpty);

        expect(output, contains('── begin checkout ──'));
        expect(output, contains('── begin checkout › payment ──'));
        expect(output, contains('── begin inventory ──'));
        expect(output, contains('[checkout] cart loaded'));
        expect(output, contains('[checkout › payment] capture started'));
        expect(output, contains('[inventory] inventory response was slow'));
        expect(
          output,
          contains('── end checkout › payment · cancelled · 812ms ──'),
        );
        expect(output, contains('── end checkout · success · 1.412s ──'));
        expect(output, contains('── end inventory · success · 1.912s ──'));

        final paymentLine = lines.firstWhere(
          (line) => line.contains('[checkout › payment] capture started'),
        );
        expect(paymentLine, startsWith('  '));
        expect(paymentLine, isNot(startsWith('    ')));
        final inventoryLine = lines.firstWhere(
          (line) => line.contains('[inventory] inventory response was slow'),
        );
        expect(inventoryLine, isNot(startsWith('  ')));

        for (final connector in ['├', '└', '│']) {
          expect(
            output,
            isNot(contains(connector)),
            reason: 'append-only output must not draw false tree connectors',
          );
        }
        expect(output, isNot(contains('logsmith.scope')));
        expect(output, isNot(contains('scope.id')));
        expect(output, contains('order_id=ord-1'));
      },
    );

    test('terminal output keeps timer payload flattened alongside scope membership', () {
      final time = ManualTimeSource();
      final captured = _captureTerminal(() {
        final log = TimerLogger(
          TerminalLogger.singleLine(
            colorMode: TerminalColorMode.never,
            stderrThreshold: null,
          ),
          timeSource: time,
        );
        final scope = log.startScope('checkout');
        final handle = scope.startTimer('load');
        time.advance(const Duration(milliseconds: 12));
        handle.end();
        scope.end();
      });

      final output = stripAnsi(captured.stdout.toString());
      expect(output, contains('[checkout] timer started: load'));
      expect(output, contains('logsmith.timer.id=timer-1'));
      expect(output, contains('logsmith.timer.duration=12ms'));
      expect(output, isNot(contains('logsmith.scope')));
    });

    test('multiline scope records keep continuation and depth indentation', () {
      final captured = _captureTerminal(() {
        final log = TerminalLogger.multiline(
          colorMode: TerminalColorMode.never,
          stderrThreshold: null,
        );
        final root = log.startScope('checkout');
        final child = root.startScope('payment');
        child.info('line one\nline two');
        child.end();
        root.end();
      });

      final output = stripAnsi(captured.stdout.toString());
      final lines = output.trimRight().split('\n');
      final childLine = lines.firstWhere(
        (line) => line.contains('[checkout › payment] line one'),
      );
      expect(childLine, startsWith('  '));
      expect(
        lines.any(
          (line) =>
              line.startsWith('  ') &&
              line.contains('│') &&
              line.contains('line two'),
        ),
        isTrue,
      );
    });
  });

  group('machine and structured formats', () {
    test('structured JSON preserves nested logsmith.scope identity', () {
      final buffer = StringBuffer();
      final time = ManualTimeSource();
      final log = TimerLogger(
        SinkLogger(buffer, errorThreshold: null),
        timeSource: time,
      );

      final root = log.startScope('checkout', attrs: {'order_id': 'ord-1'});
      final child = root.startScope('payment');
      time.advance(const Duration(milliseconds: 5));
      child.end();
      time.advance(const Duration(milliseconds: 7));
      root.end();

      final decoded = buffer
          .toString()
          .trimRight()
          .split('\n')
          .map((line) => jsonDecode(line) as Map<String, Object?>)
          .toList();
      expect(decoded, hasLength(4));

      final childBegin = decoded[1]['attrs'] as Map<String, Object?>;
      expect(childBegin['logsmith'], {
        'scope': {
          'id': 'scope-2',
          'parent_id': 'scope-1',
          'path': ['checkout', 'payment'],
          'depth': 2,
          'phase': 'begin',
        },
      });

      final childEnd = decoded[2]['attrs'] as Map<String, Object?>;
      expect(childEnd['logsmith'], {
        'scope': {
          'id': 'scope-2',
          'parent_id': 'scope-1',
          'path': ['checkout', 'payment'],
          'depth': 2,
          'phase': 'end',
          'outcome': 'success',
          'duration': 5000,
        },
      });

      final rootEnd = decoded[3]['attrs'] as Map<String, Object?>;
      expect(rootEnd['order_id'], 'ord-1');
      expect((rootEnd['logsmith']! as Map)['scope'], {
        'id': 'scope-1',
        'path': ['checkout'],
        'depth': 1,
        'phase': 'end',
        'outcome': 'success',
        'duration': 12000,
      });
    });

    test('logfmt keeps its dotted-key flattening for scope identity', () {
      final stdout = StringBuffer();
      final stderr = StringBuffer();
      runWithMachineLoggerSinks(
        stdoutSink: stdout,
        stderrSink: stderr,
        body: () {
          final log = MachineLogger.logfmt(name: 'app', stderrThreshold: null);
          final scope = log.startScope('checkout');
          scope.info('event');
          scope.end();
        },
      );

      final frame = stdout.toString();
      expect(frame, contains('attrs.logsmith.scope.id=scope-1'));
      expect(frame, contains('attrs.logsmith.scope.phase=begin'));
      expect(stderr.toString(), isEmpty);
    });
  });
}
