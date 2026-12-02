import 'dart:async';

import 'package:logsmith/src/v2/adapters.dart';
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

final class SpyLogger extends Logger {
  SpyLogger(
    this.label,
    this.events, {
    super.name,
    this.throwOnLog = false,
    this.throwOnFlush = false,
  });

  final String label;
  final List<String> events;
  final bool throwOnLog;
  final bool throwOnFlush;
  int flushCalls = 0;
  int closeCalls = 0;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    events.add('log:$label');
    if (throwOnLog) throw StateError('log failed: $label');
  }

  @override
  SpyLogger withAttrs(Map<String, Object?> attrs) => SpyLogger(
    label,
    events,
    name: name,
    throwOnLog: throwOnLog,
    throwOnFlush: throwOnFlush,
  );

  Future<void> flush() async {
    flushCalls++;
    events.add('flush:$label');
    if (throwOnFlush) throw StateError('flush failed: $label');
  }

  Future<void> close() async {
    closeCalls++;
    events.add('close:$label');
  }
}

final class BlockingFlushLogger extends Logger {
  BlockingFlushLogger({super.name});

  final completer = Completer<void>();
  int flushCalls = 0;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {}

  @override
  BlockingFlushLogger withAttrs(Map<String, Object?> attrs) =>
      BlockingFlushLogger(name: name);

  Future<void> flush() {
    flushCalls++;
    return completer.future;
  }
}

void main() {
  group('SilentLogger', () {
    test('accepts valid events without output or lifecycle surface', () {
      final logger = SilentLogger(name: 'quiet');

      expect(
        () => logger.info('accepted', attrs: {'null_value': null}),
        returnsNormally,
      );
      expect(logger.name, 'quiet');
    });

    test('validates attrs at log and withAttrs boundaries', () {
      final logger = SilentLogger();

      expect(
        () => logger.info('bad', attrs: {'bad': Object()}),
        throwsArgumentError,
      );
      expect(() => logger.withAttrs({'bad': Object()}), throwsArgumentError);
    });

    test('withAttrs returns an immutable derived SilentLogger', () {
      final base = SilentLogger(name: 'quiet');

      final derived = base.withAttrs({'request_id': 'r-1'});

      expect(derived, isA<SilentLogger>());
      expect(derived, isNot(same(base)));
      expect(derived.name, 'quiet');
      expect(() => derived.info('accepted'), returnsNormally);
      expect(() => base.info('still accepted'), returnsNormally);
    });
  });

  group('CallbackLogger', () {
    test('delivers immutable structured records to the callback', () {
      final records = <Record>[];
      Object? topLevelMutationError;
      Object? nestedMutationError;
      final logger = CallbackLogger((record) {
        records.add(record);
        try {
          record.attrs['other'] = 2;
        } catch (error) {
          topLevelMutationError = error;
        }
        try {
          (record.attrs['nested']! as Map<String, Object?>)['x'] = 1;
        } catch (error) {
          nestedMutationError = error;
        }
      }, name: 'callback');

      logger.warning(
        'event',
        attrs: {
          'null_value': null,
          'nested': {'count': 1},
        },
      );

      final record = records.single;
      expect(record.name, 'callback');
      expect(record.level, Level.warning);
      expect(record.message, 'event');
      expect(record.attrs, {
        'null_value': null,
        'nested': {'count': 1},
      });
      expect(topLevelMutationError, isA<UnsupportedError>());
      expect(nestedMutationError, isA<UnsupportedError>());
    });

    test(
      'withAttrs preserves callback behavior and merges persistent attrs',
      () {
        final records = <Record>[];
        final base = CallbackLogger(records.add, name: 'callback');

        final derived = base.withAttrs({
          'service': 'billing',
          'shared': 'base',
        });
        derived.info('derived', attrs: {'shared': 'call'});
        base.info('base');

        expect(derived, isA<CallbackLogger>());
        expect(derived, isNot(same(base)));
        expect(records, hasLength(2));
        expect(records[0].attrs, {'service': 'billing', 'shared': 'call'});
        expect(records[1].attrs, isEmpty);
        expect(records[0].name, 'callback');
      },
    );

    test('contains callback exceptions and reports them through onError', () {
      final failure = StateError('callback failed');
      final reported = <(Object, StackTrace)>[];
      final logger = CallbackLogger(
        (record) => throw failure,
        onError: (error, stackTrace) => reported.add((error, stackTrace)),
      );

      expect(() => logger.info('dropped'), returnsNormally);

      expect(reported, hasLength(1));
      expect(reported.single.$1, same(failure));
      expect(reported.single.$2, isA<StackTrace>());
    });

    test('withAttrs preserves error reporting behavior', () {
      final failure = StateError('callback failed');
      final reported = <Object>[];
      final base = CallbackLogger(
        (record) => throw failure,
        onError: (error, stackTrace) => reported.add(error),
      );

      final derived = base.withAttrs({'service': 'billing'});
      expect(() => derived.info('dropped'), returnsNormally);

      expect(reported, hasLength(1));
      expect(reported.single, same(failure));
    });

    test('writes a fallback diagnostic when no error handler exists', () {
      final diagnostics = RecordingSink();

      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () {
          final logger = CallbackLogger((record) => throw StateError('boom'));
          expect(() => logger.info('dropped'), returnsNormally);
        },
      );

      expect(diagnostics.text, contains('logsmith: callback output failed'));
      expect(diagnostics.text, contains('boom'));
    });

    test('contains error-handler failures with a fallback diagnostic', () {
      final diagnostics = RecordingSink();

      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () {
          final logger = CallbackLogger(
            (record) => throw StateError('callback failed'),
            onError: (error, stackTrace) => throw StateError('hook failed'),
          );
          expect(() => logger.info('dropped'), returnsNormally);
        },
      );

      expect(diagnostics.text, contains('callback failed'));
      expect(diagnostics.text, contains('hook failed'));
    });
  });

  group('CompositeLogger', () {
    test('rejects an empty child list', () {
      expect(() => CompositeLogger(const []), throwsArgumentError);
    });

    test(
      'fans out in child order and attempts every child after a failure',
      () {
        final events = <String>[];
        final diagnostics = RecordingSink();
        final first = SpyLogger('first', events);
        final failing = SpyLogger('failing', events, throwOnLog: true);
        final last = SpyLogger('last', events);

        runWithAdapterDiagnosticSink(
          diagnosticSink: diagnostics,
          body: () {
            final logger = CompositeLogger([first, failing, last]);
            expect(() => logger.info('event'), returnsNormally);
          },
        );

        expect(events, ['log:first', 'log:failing', 'log:last']);
        expect(diagnostics.text, contains('composite child output failed'));
        expect(diagnostics.text, contains('log failed: failing'));
      },
    );

    test('validates call-site attrs before fanning out to any child', () {
      final events = <String>[];
      final logger = CompositeLogger([SpyLogger('spy', events)]);

      expect(
        () => logger.info('bad', attrs: {'bad': Object()}),
        throwsArgumentError,
      );
      expect(events, isEmpty);
    });

    test(
      'withAttrs derives nested children and preserves structure and names',
      () {
        final firstRecords = <Record>[];
        final secondRecords = <Record>[];
        final composite = CompositeLogger([
          CallbackLogger(firstRecords.add, name: 'first'),
          CompositeLogger([CallbackLogger(secondRecords.add, name: 'second')]),
        ]);

        final derived = composite.withAttrs({'service': 'billing'});
        derived.info('event', attrs: {'shared': 'call'});

        expect(derived, isA<CompositeLogger>());
        expect(derived, isNot(same(composite)));
        expect(firstRecords.single.name, 'first');
        expect(secondRecords.single.name, 'second');
        expect(firstRecords.single.attrs, {
          'service': 'billing',
          'shared': 'call',
        });
        expect(secondRecords.single.attrs, {
          'service': 'billing',
          'shared': 'call',
        });
      },
    );

    test(
      'flush and close attempt every lifecycle-capable child in order',
      () async {
        final events = <String>[];
        final first = SpyLogger('first', events);
        final second = SpyLogger('second', events);
        final logger = CompositeLogger([first, SilentLogger(), second]);

        await logger.flush();
        await logger.close();

        expect(events, [
          'flush:first',
          'flush:second',
          'close:first',
          'close:second',
        ]);
        expect(first.flushCalls, 1);
        expect(second.flushCalls, 1);
        expect(first.closeCalls, 1);
        expect(second.closeCalls, 1);
      },
    );

    test('flush invokes every child before waiting for completion', () async {
      final events = <String>[];
      final blocking = BlockingFlushLogger();
      final second = SpyLogger('second', events);
      final logger = CompositeLogger([blocking, second]);

      final flushFuture = logger.flush();
      await pumpEventQueue();
      try {
        expect(blocking.flushCalls, 1);
        expect(second.flushCalls, 1);
      } finally {
        blocking.completer.complete();
      }
      await flushFuture;
    });

    test('lifecycle failure does not prevent later children and surfaces after all attempts', () async {
      final events = <String>[];
      final failing = SpyLogger('failing', events, throwOnFlush: true);
      final last = SpyLogger('last', events);
      final logger = CompositeLogger([failing, last]);

      await expectLater(
        logger.flush(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'flush failed: failing',
          ),
        ),
      );

      expect(events, ['flush:failing', 'flush:last']);
      expect(failing.flushCalls, 1);
      expect(last.flushCalls, 1);
    });
  });
}
