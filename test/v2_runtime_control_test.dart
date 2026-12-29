import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith/src/v2/fallback_diagnostics.dart'
    show runWithAdapterDiagnosticSink;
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

void main() {
  group('RuntimeController defaults', () {
    test('allows every event with allow-all defaults and zero counters', () {
      final records = <Record>[];
      final log = ControlledLogger(CallbackLogger(records.add, name: 'app'));
      final controller = log.controller;

      expect(controller.minimumLevel, Level.trace);
      expect(controller.enabled, isTrue);
      expect(controller.paused, isFalse);
      expect(controller.repeatPolicy, isNull);
      expect(
        controller.counters,
        const RuntimeControlCounters(
          filtered: 0,
          replayDropped: 0,
          replayed: 0,
          coalesced: 0,
        ),
      );

      log
        ..trace('t')
        ..debug('d')
        ..info('i')
        ..success('s')
        ..warning('w')
        ..error('e')
        ..fatal('f');

      expect(records.map((record) => record.message), [
        't',
        'd',
        'i',
        's',
        'w',
        'e',
        'f',
      ]);
      expect(records.map((record) => record.level), [
        Level.trace,
        Level.debug,
        Level.info,
        Level.success,
        Level.warning,
        Level.error,
        Level.fatal,
      ]);
      expect(log.name, 'app');
      expect(records.first.name, 'app');
      expect(controller.counters.filtered, 0);
    });

    test('accepts an injectable time source', () {
      final time = ManualTimeSource();
      final controller = RuntimeController(timeSource: time);

      expect(controller.timeSource, same(time));
    });

    test('returns immutable counter snapshots', () {
      final records = <Record>[];
      final controller = RuntimeController();
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );
      final before = controller.counters;

      controller.minimumLevel = Level.error;
      log.info('filtered');
      log.error('delivered');

      expect(before.filtered, 0);
      expect(before.replayed, 0);
      expect(controller.counters.filtered, 1);
      expect(controller.counters.replayed, 0);
      expect(records.map((record) => record.message), ['delivered']);
    });
  });

  group('minimum-level filtering', () {
    test('filters inclusively by numeric minimum level', () {
      final records = <Record>[];
      final controller = RuntimeController();
      final log = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );

      controller.minimumLevel = Level.warning;
      log
        ..trace('t')
        ..debug('d')
        ..info('i')
        ..success('s')
        ..warning('w')
        ..error('e')
        ..fatal('f');

      expect(records.map((record) => record.message), ['w', 'e', 'f']);
      expect(controller.counters.filtered, 4);
    });

    test('treats info and success equivalently at the numeric threshold', () {
      final records = <Record>[];
      final controller = RuntimeController();
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      controller.minimumLevel = Level.success;
      log
        ..debug('debug')
        ..info('info')
        ..success('success');

      expect(records.map((record) => record.message), ['info', 'success']);
      expect(controller.counters.filtered, 1);

      controller.minimumLevel = Level.info;
      log
        ..info('info again')
        ..success('success again');

      expect(records.map((record) => record.message), [
        'info',
        'success',
        'info again',
        'success again',
      ]);
    });

    test('orders custom levels numerically', () {
      final records = <Record>[];
      final controller = RuntimeController();
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      controller.minimumLevel = const Level.custom(2, 'NOTICE');
      log
        ..info('info')
        ..log(const Level.custom(2, 'NOTICE'), 'notice')
        ..warning('warning');

      expect(records.map((record) => record.message), ['notice', 'warning']);
      expect(controller.counters.filtered, 1);
    });

    test('still validates call-site attrs when filtering', () {
      final controller = RuntimeController()..minimumLevel = Level.fatal;
      final log = ControlledLogger(SilentLogger(), controller: controller);

      expect(
        () => log.info('bad', attrs: {'bad': Object()}),
        throwsArgumentError,
      );
      expect(controller.counters.filtered, 0);
    });

    test('reports filtered records through onFiltered', () {
      final records = <Record>[];
      final observed = <Record>[];
      final controller = RuntimeController()
        ..minimumLevel = Level.error
        ..onFiltered = observed.add;
      final log = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );

      log.info('dropped', attrs: {'a': 1});

      expect(records, isEmpty);
      expect(observed, hasLength(1));
      expect(observed.single.message, 'dropped');
      expect(observed.single.level, Level.info);
      expect(observed.single.name, 'app');
      expect(observed.single.attrs, {'a': 1});
      expect(controller.counters.filtered, 1);
    });
  });

  group('disabled state', () {
    test(
      'suppresses every event including fatal and reports them filtered',
      () {
        final records = <Record>[];
        final observed = <Record>[];
        final controller = RuntimeController()
          ..enabled = false
          ..onFiltered = observed.add;
        final log = ControlledLogger(
          CallbackLogger(records.add),
          controller: controller,
        );

        log
          ..trace('t')
          ..info('i')
          ..fatal('f');

        expect(records, isEmpty);
        expect(observed.map((record) => record.message), ['t', 'i', 'f']);
        expect(controller.counters.filtered, 3);

        controller.enabled = true;
        log.info('enabled again');
        expect(records.single.message, 'enabled again');
      },
    );
  });

  group('pause and replay', () {
    test('buffers paused events and replays them in order on resume', () {
      final records = <Record>[];
      final controller = RuntimeController();
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      controller.pause();
      expect(controller.paused, isTrue);
      log
        ..info('first')
        ..warning('second')
        ..error('third');
      expect(records, isEmpty);
      expect(controller.counters.replayed, 0);

      controller.resume();

      expect(controller.paused, isFalse);
      expect(records.map((record) => record.message), [
        'first',
        'second',
        'third',
      ]);
      expect(controller.counters.replayed, 3);
      expect(controller.counters.filtered, 0);
      expect(controller.counters.replayDropped, 0);

      controller.resume();
      expect(records, hasLength(3));
    });

    test('validates call-site attrs at the boundary while paused', () {
      final controller = RuntimeController()..pause();
      final log = ControlledLogger(SilentLogger(), controller: controller);

      expect(
        () => log.info('bad', attrs: {'bad': Object()}),
        throwsArgumentError,
      );
      expect(() => log.withAttrs({'bad': Object()}), throwsArgumentError);

      log.info('valid');
      controller.resume();
      expect(controller.counters.replayed, 1);
    });

    test('snapshots paused attrs and error stacks at acceptance time', () {
      final records = <Record>[];
      final controller = RuntimeController()..pause();
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );
      final nested = {'count': 1};
      final attrs = <String, Object?>{'nested': nested, 'null_value': null};

      log.error('failed', attrs: attrs, error: 'boom');
      attrs['later'] = 'mutation';
      nested['count'] = 2;
      controller.resume();

      expect(records.single.attrs, {
        'nested': {'count': 1},
        'null_value': null,
      });
      expect(records.single.error, 'boom');
      expect(records.single.stackTrace, isNotNull);
    });

    test('drops the oldest buffered event when capacity overflows', () {
      final records = <Record>[];
      final dropped = <Record>[];
      final controller = RuntimeController()
        ..pause()
        ..onReplayDropped = dropped.add;
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
        replayCapacity: 2,
      );

      log
        ..info('m0')
        ..info('m1')
        ..info('m2')
        ..info('m3');

      expect(controller.counters.replayDropped, 2);
      expect(dropped.map((record) => record.message), ['m0', 'm1']);
      expect(dropped.every((record) => record.level == Level.info), isTrue);

      controller.resume();

      expect(records.map((record) => record.message), ['m2', 'm3']);
      expect(controller.counters.replayed, 2);
    });

    test('uses a default replay capacity of 1024', () {
      final records = <Record>[];
      final controller = RuntimeController()..pause();
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      for (var index = 0; index < 1025; index++) {
        log.info('m$index');
      }

      expect(controller.counters.replayDropped, 1);
      controller.resume();

      expect(records, hasLength(1024));
      expect(records.first.message, 'm1');
      expect(records.last.message, 'm1024');
    });

    test('rejects non-positive replay capacity', () {
      expect(
        () => ControlledLogger(SilentLogger(), replayCapacity: 0),
        throwsArgumentError,
      );
      expect(
        () => ControlledLogger(SilentLogger(), replayCapacity: -1),
        throwsArgumentError,
      );
    });

    test('evaluates enabled and level controls at replay time', () {
      final records = <Record>[];
      final filtered = <Record>[];
      final controller = RuntimeController()
        ..pause()
        ..onFiltered = filtered.add;
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log
        ..info('info')
        ..warning('warning')
        ..error('error');
      controller.minimumLevel = Level.warning;
      controller.resume();

      expect(records.map((record) => record.message), ['warning', 'error']);
      expect(filtered.map((record) => record.message), ['info']);
      expect(controller.counters.replayed, 2);
      expect(controller.counters.filtered, 1);
    });

    test('evaluates disabled state at replay time', () {
      final records = <Record>[];
      final controller = RuntimeController()..pause();
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log.info('held');
      controller.enabled = false;
      controller.resume();

      expect(records, isEmpty);
      expect(controller.counters.filtered, 1);
      expect(controller.counters.replayed, 0);

      controller.enabled = true;
      log.info('delivered');
      expect(records.single.message, 'delivered');
    });

    test('delivers replayed records with replay-time timestamps', () async {
      final records = <Record>[];
      final observed = <Record>[];
      final controller = RuntimeController()
        ..pause()
        ..onReplayed = observed.add;
      final log = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );

      log.info('held', attrs: {'key': 'value'});
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final beforeResume = DateTime.now();
      controller.resume();

      expect(records.single.time.isBefore(beforeResume), isFalse);
      expect(observed.single.time.isBefore(beforeResume), isFalse);
      expect(observed.single.message, 'held');
      expect(observed.single.name, 'app');
      expect(observed.single.attrs, {'key': 'value'});
    });

    test('contains replay hook failures and continues replaying', () {
      final diagnostics = RecordingSink();
      final records = <Record>[];
      final controller = RuntimeController()
        ..pause()
        ..onReplayed = (record) => throw StateError('replay hook failed');
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log
        ..info('one')
        ..info('two');
      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: controller.resume,
      );

      expect(records.map((record) => record.message), ['one', 'two']);
      expect(controller.counters.replayed, 2);
      expect(diagnostics.text, contains('onReplayed hook failed'));
      expect(diagnostics.text, contains('replay hook failed'));
    });

    test('reports replay overflow through onReplayDropped', () {
      final dropped = <Record>[];
      final controller = RuntimeController()
        ..pause()
        ..onReplayDropped = dropped.add;
      final log = ControlledLogger(
        CallbackLogger((record) {}),
        controller: controller,
        replayCapacity: 1,
      );

      log.info('first', attrs: {'index': 1});
      log.info('second', attrs: {'index': 2});

      expect(dropped, hasLength(1));
      expect(dropped.single.message, 'first');
      expect(dropped.single.attrs, {'index': 1});
      expect(controller.counters.replayDropped, 1);
    });

    test('buffers paused events before applying current filters', () {
      final records = <Record>[];
      final controller = RuntimeController()
        ..enabled = false
        ..pause();
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log.info('buffered while disabled');
      expect(records, isEmpty);
      expect(controller.counters.filtered, 0);

      controller.enabled = true;
      controller.resume();

      expect(records.single.message, 'buffered while disabled');
      expect(controller.counters.replayed, 1);
    });

    test('contains inner delivery failures during replay and continues', () {
      final diagnostics = RecordingSink();
      final failing = _ThrowingLogger();
      final controller = RuntimeController()..pause();
      final log = ControlledLogger(failing, controller: controller);

      log
        ..info('one')
        ..info('two');
      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: controller.resume,
      );

      expect(failing.attempts, 2);
      expect(controller.counters.replayed, 2);
      expect(
        'controlled logger output failed'.allMatches(diagnostics.text).length,
        2,
      );
    });

    test('contains overflow hook failures and keeps the buffer bounded', () {
      final diagnostics = RecordingSink();
      final records = <Record>[];
      final controller = RuntimeController()
        ..pause()
        ..onReplayDropped = (record) => throw StateError('drop hook failed');
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
        replayCapacity: 1,
      );

      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () {
          log
            ..info('first')
            ..info('second');
        },
      );
      controller.resume();

      expect(records.single.message, 'second');
      expect(controller.counters.replayDropped, 1);
      expect(diagnostics.text, contains('onReplayDropped hook failed'));
    });
  });

  group('lifecycle', () {
    test(
      'flush replays buffered records without resuming paused delivery',
      () async {
        final events = <String>[];
        final controller = RuntimeController()..pause();
        final inner = SpyLogger('spy', events);
        final log = ControlledLogger(inner, controller: controller);

        log.info('held');
        expect(events, isEmpty);

        await log.flush();

        expect(events, ['log:spy:held', 'flush:spy']);
        expect(controller.paused, isTrue);
        expect(controller.counters.replayed, 1);

        log.info('still held');
        expect(events, ['log:spy:held', 'flush:spy']);

        controller.resume();
        expect(events, ['log:spy:held', 'flush:spy', 'log:spy:still held']);
        expect(controller.counters.replayed, 2);
      },
    );

    test('flush skips inner loggers without lifecycle behavior', () async {
      final records = <Record>[];
      final controller = RuntimeController()..pause();
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log.info('held');
      await log.flush();

      expect(records.single.message, 'held');
    });

    test(
      'close replays buffered records, closes inner, and drops later records',
      () async {
        final events = <String>[];
        final diagnostics = RecordingSink();
        final controller = RuntimeController()..pause();
        final inner = SpyLogger('spy', events);
        final log = ControlledLogger(inner, controller: controller);

        log.info('held');
        await runWithAdapterDiagnosticSink(
          diagnosticSink: diagnostics,
          body: () async {
            await log.close();
            expect(() => log.info('after close'), returnsNormally);
            expect(() => log.fatal('after close fatal'), returnsNormally);
          },
        );

        expect(events, ['log:spy:held', 'close:spy']);
        expect(inner.closeCalls, 1);
        expect(controller.paused, isTrue);
        expect(controller.counters.replayed, 1);
        expect(
          'controlled logger is closed'.allMatches(diagnostics.text).length,
          2,
        );
      },
    );

    test('close is idempotent and closes the inner logger once', () async {
      final events = <String>[];
      final inner = SpyLogger('spy', events);
      final log = ControlledLogger(inner);

      await log.close();
      await log.close();

      expect(inner.closeCalls, 1);
      expect(events, ['close:spy']);
    });

    test('close skips inner loggers without lifecycle behavior', () async {
      final records = <Record>[];
      final log = ControlledLogger(CallbackLogger(records.add));

      await log.close();
      expect(records, isEmpty);
    });

    test('close after flush does not replay buffered records twice', () async {
      final events = <String>[];
      final controller = RuntimeController()..pause();
      final log = ControlledLogger(
        SpyLogger('spy', events),
        controller: controller,
      );

      log.info('held');
      await log.flush();
      await log.close();

      expect(events, ['log:spy:held', 'flush:spy', 'close:spy']);
      expect(controller.counters.replayed, 1);
    });

    test(
      'propagates inner flush failures after replaying buffered records',
      () async {
        final events = <String>[];
        final controller = RuntimeController()..pause();
        final inner = SpyLogger('spy', events, throwOnFlush: true);
        final log = ControlledLogger(inner, controller: controller);

        log.info('held');

        await expectLater(
          log.flush(),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              'flush failed: spy',
            ),
          ),
        );
        expect(events, ['log:spy:held', 'flush:spy']);
        expect(controller.counters.replayed, 1);
      },
    );

    test('propagates inner close failures and stays closed', () async {
      final events = <String>[];
      final inner = SpyLogger('spy', events, throwOnClose: true);
      final log = ControlledLogger(inner);

      await expectLater(
        log.close(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'close failed: spy',
          ),
        ),
      );

      expect(inner.closeCalls, 1);
      await expectLater(log.close(), completes);
      expect(inner.closeCalls, 1);
    });
  });

  group('derivation and controller ownership', () {
    test('withAttrs shares controller state and adds persistent attrs', () {
      final records = <Record>[];
      final controller = RuntimeController();
      final base = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );
      final derived = base.withAttrs({'service': 'billing'});

      expect(derived, isA<ControlledLogger>());
      expect(derived, isNot(same(base)));
      expect(derived.controller, same(controller));
      expect(derived.name, 'app');

      controller.minimumLevel = Level.warning;
      base.info('base filtered');
      derived.warning('derived delivered', attrs: {'shared': 'call'});

      expect(records.single.message, 'derived delivered');
      expect(records.single.attrs, {'service': 'billing', 'shared': 'call'});
      expect(controller.counters.filtered, 1);
    });

    test('withAttrs shares the paused replay buffer and routes replay to the derived inner', () {
      final records = <Record>[];
      final controller = RuntimeController()..pause();
      final base = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );
      final derived = base.withAttrs({'service': 'billing'});

      base.info('base held');
      derived.info('derived held');
      expect(records, isEmpty);

      controller.resume();

      expect(records.map((record) => record.message), [
        'base held',
        'derived held',
      ]);
      expect(records[0].attrs, isEmpty);
      expect(records[1].attrs, {'service': 'billing'});
      expect(controller.counters.replayed, 2);
    });

    test(
      'closing a derived logger closes the shared inner lifecycle once',
      () async {
        final events = <String>[];
        final diagnostics = RecordingSink();
        final inner = SpyLogger('spy', events);
        final base = ControlledLogger(inner);
        final derived = base.withAttrs({'service': 'billing'});

        await derived.close();

        expect(inner.closeCalls, 1);

        await runWithAdapterDiagnosticSink(
          diagnosticSink: diagnostics,
          body: () {
            expect(() => base.info('after shared close'), returnsNormally);
          },
        );
        expect(events, ['close:spy']);
        expect(diagnostics.text, contains('controlled logger is closed'));
      },
    );

    test(
      'independent compositions use independent controllers and replay state',
      () {
        final firstRecords = <Record>[];
        final secondRecords = <Record>[];
        final first = ControlledLogger(CallbackLogger(firstRecords.add));
        final second = ControlledLogger(CallbackLogger(secondRecords.add));

        expect(first.controller, isNot(same(second.controller)));

        first.controller
          ..minimumLevel = Level.error
          ..pause();
        second.info('second delivered');
        first.info('first buffered');

        expect(firstRecords, isEmpty);
        expect(secondRecords.single.message, 'second delivered');
        expect(first.controller.counters.filtered, 0);
        expect(second.controller.counters.filtered, 0);

        first.controller.resume();

        expect(first.controller.counters.filtered, 1);
        expect(firstRecords, isEmpty);
      },
    );

    test('one controller shared across separate compositions controls and replays both', () {
      final firstEvents = <String>[];
      final secondEvents = <String>[];
      final controller = RuntimeController();
      final first = ControlledLogger(
        SpyLogger('first', firstEvents),
        controller: controller,
      );
      final second = ControlledLogger(
        SpyLogger('second', secondEvents),
        controller: controller,
      );

      controller.pause();
      first.info('a');
      second.info('b');
      expect(firstEvents, isEmpty);
      expect(secondEvents, isEmpty);

      controller.resume();

      expect(firstEvents, ['log:first:a']);
      expect(secondEvents, ['log:second:b']);
      expect(controller.counters.replayed, 2);

      controller.minimumLevel = Level.error;
      first.warning('filtered');
      second.warning('filtered');

      expect(controller.counters.filtered, 2);
    });
  });

  group('RepeatCoalescingPolicy', () {
    test(
      'exposes the locked immutable policy surface and disabled default',
      () {
        final records = <Record>[];
        final controller = RuntimeController();
        final log = ControlledLogger(
          CallbackLogger(records.add),
          controller: controller,
        );

        expect(controller.repeatPolicy, isNull);
        expect(controller.onCoalesced, isNull);
        expect(controller.counters.coalesced, 0);

        const policy = RepeatCoalescingPolicy(
          window: Duration(seconds: 1),
          passThrough: 3,
        );
        expect(policy.window, const Duration(seconds: 1));
        expect(policy.passThrough, 3);
        expect(policy.key, isNull);

        String? keyOf(Record record) =>
            '${record.level.name}:${record.message}';
        final keyed = RepeatCoalescingPolicy(
          window: const Duration(milliseconds: 500),
          passThrough: 1,
          key: keyOf,
        );
        controller.repeatPolicy = keyed;

        expect(controller.repeatPolicy, same(keyed));
        expect(controller.repeatPolicy!.key, same(keyOf));

        log.info('delivered');
        expect(records.single.message, 'delivered');
      },
    );
  });

  group('compositional placement', () {
    test(
      'control outside async keeps suppressed events out of queue capacity',
      () async {
        final records = <Record>[];
        final controller = RuntimeController()..minimumLevel = Level.warning;
        final log = ControlledLogger(
          AsyncLogger(CallbackLogger(records.add), capacity: 1),
          controller: controller,
        );

        log.info('filtered 1');
        log.info('filtered 2');
        log.warning('kept');

        await log.flush();

        expect(records.map((record) => record.message), ['kept']);
        expect(controller.counters.filtered, 2);
        expect(controller.counters.replayed, 0);
        await log.close();
      },
    );

    test(
      'control outside async holds paused events before the async queue',
      () async {
        final records = <Record>[];
        final controller = RuntimeController()..pause();
        final log = ControlledLogger(
          AsyncLogger(CallbackLogger(records.add)),
          controller: controller,
        );

        log.info('held');
        expect(records, isEmpty);

        controller.resume();
        expect(records, isEmpty, reason: 'resume admits into the async queue');
        await log.flush();

        expect(records.single.message, 'held');
        expect(controller.counters.replayed, 1);
        await log.close();
      },
    );

    test('control inside async applies at delivery time', () async {
      final records = <Record>[];
      final controller = RuntimeController()..minimumLevel = Level.error;
      final log = AsyncLogger(
        ControlledLogger(CallbackLogger(records.add), controller: controller),
      );

      log.warning('queued then filtered');
      log.error('queued then delivered');
      await log.flush();

      expect(records.map((record) => record.message), [
        'queued then delivered',
      ]);
      expect(controller.counters.filtered, 1);
      await log.close();
    });

    test('wrapping a composite controls the whole fan-out', () {
      final first = <Record>[];
      final second = <Record>[];
      final controller = RuntimeController();
      final log = ControlledLogger(
        CompositeLogger([
          CallbackLogger(first.add, name: 'first'),
          CallbackLogger(second.add, name: 'second'),
        ]),
        controller: controller,
      );

      controller.minimumLevel = Level.warning;
      log.info('filtered');
      log.warning('delivered');

      expect(first.map((record) => record.message), ['delivered']);
      expect(second.map((record) => record.message), ['delivered']);
      expect(controller.counters.filtered, 1);

      controller.pause();
      log.error('held');
      expect(first, hasLength(1));

      controller.resume();

      expect(first.map((record) => record.message), ['delivered', 'held']);
      expect(second.map((record) => record.message), ['delivered', 'held']);
      expect(controller.counters.replayed, 1);
    });

    test('wrapping composite children gives per-destination controls', () {
      final first = <Record>[];
      final second = <Record>[];
      final firstController = RuntimeController()..minimumLevel = Level.error;
      final secondController = RuntimeController();
      final log = CompositeLogger([
        ControlledLogger(
          CallbackLogger(first.add, name: 'first'),
          controller: firstController,
        ),
        ControlledLogger(
          CallbackLogger(second.add, name: 'second'),
          controller: secondController,
        ),
      ]);

      log.info('info');
      log.error('error');

      expect(first.map((record) => record.message), ['error']);
      expect(second.map((record) => record.message), ['info', 'error']);
      expect(firstController.counters.filtered, 1);
      expect(secondController.counters.filtered, 0);

      firstController.pause();
      log.error('held for first');
      expect(first.map((record) => record.message), ['error']);
      expect(second.map((record) => record.message), [
        'info',
        'error',
        'held for first',
      ]);

      firstController.resume();
      expect(first.map((record) => record.message), [
        'error',
        'held for first',
      ]);
    });

    test('close delegates through an inner async logger', () async {
      final events = <String>[];
      final controller = RuntimeController()..pause();
      final log = ControlledLogger(
        AsyncLogger(SpyLogger('spy', events)),
        controller: controller,
      );

      log.info('held');
      await log.close();

      expect(events, ['log:spy:held', 'close:spy']);
    });

    test('composite lifecycle delegates through controlled children', () async {
      final events = <String>[];
      final controller = RuntimeController()..pause();
      final log = CompositeLogger([
        ControlledLogger(SpyLogger('first', events), controller: controller),
        SpyLogger('second', events),
      ]);

      log.info('held for first');
      expect(events, ['log:second:held for first']);

      controller.resume();
      expect(events, ['log:second:held for first', 'log:first:held for first']);

      await log.close();
      expect(events, [
        'log:second:held for first',
        'log:first:held for first',
        'close:first',
        'close:second',
      ]);
    });
  });

  group('hook containment', () {
    test(
      'contains hook failures and reports them through fallback diagnostics',
      () {
        final diagnostics = RecordingSink();
        final records = <Record>[];
        final controller = RuntimeController()
          ..minimumLevel = Level.error
          ..onFiltered = (record) => throw StateError('hook failed');
        final log = ControlledLogger(
          CallbackLogger(records.add),
          controller: controller,
        );

        runWithAdapterDiagnosticSink(
          diagnosticSink: diagnostics,
          body: () {
            expect(() => log.info('dropped'), returnsNormally);
          },
        );

        expect(records, isEmpty);
        expect(controller.counters.filtered, 1);
        expect(diagnostics.text, contains('onFiltered hook failed'));
        expect(diagnostics.text, contains('hook failed'));
      },
    );

    test('contains inner delivery failures and continues', () {
      final diagnostics = RecordingSink();
      final failing = _ThrowingLogger();
      final log = ControlledLogger(failing);

      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () {
          expect(() => log.info('event'), returnsNormally);
          expect(() => log.info('second event'), returnsNormally);
        },
      );

      expect(failing.attempts, 2);
      expect(diagnostics.text, contains('controlled logger output failed'));
      expect(diagnostics.text, contains('inner failed'));
    });
  });
}

final class SpyLogger extends Logger {
  SpyLogger(
    this.label,
    this.events, {
    super.name,
    this.throwOnFlush = false,
    this.throwOnClose = false,
  });

  final String label;
  final List<String> events;
  final bool throwOnFlush;
  final bool throwOnClose;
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
    events.add('log:$label:$message');
  }

  @override
  SpyLogger withAttrs(Map<String, Object?> attrs) => SpyLogger(
    label,
    events,
    name: name,
    throwOnFlush: throwOnFlush,
    throwOnClose: throwOnClose,
  );

  Future<void> flush() async {
    flushCalls++;
    events.add('flush:$label');
    if (throwOnFlush) throw StateError('flush failed: $label');
  }

  Future<void> close() async {
    closeCalls++;
    events.add('close:$label');
    if (throwOnClose) throw StateError('close failed: $label');
  }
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
    throw StateError('inner failed');
  }

  @override
  _ThrowingLogger withAttrs(Map<String, Object?> attrs) => _ThrowingLogger();
}
