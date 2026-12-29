@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';

import 'package:logsmith/logsmith_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  group('portable event model in browser runtimes', () {
    test('builds immutable records with deeply merged persistent and call-site '
        'attrs', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add, name: 'billing')
          .withAttrs({
            'db': {'host': 'db.internal', 'port': 5432},
          })
          .withAttrs({
            'db': {
              'pool': {'max': 8},
            },
          });

      log.info(
        'query',
        attrs: {
          'db': {'port': 6000},
          'nothing': null,
        },
      );

      expect(records, hasLength(1));
      final record = records.single;
      expect(record.level, Level.info);
      expect(record.name, 'billing');
      expect(record.message, 'query');
      expect(record.time, isA<DateTime>());
      expect(record.attrs, {
        'db': {
          'host': 'db.internal',
          'port': 6000,
          'pool': {'max': 8},
        },
        'nothing': null,
      });
      expect(() => record.attrs['new'] = true, throwsUnsupportedError);
    });

    test('snapshots attrs and keeps explicit null distinct from absence', () {
      final nested = {'count': 1};
      final attrs = <String, Object?>{'nested': nested, 'nothing': null};
      final records = <Record>[];
      final log = CallbackLogger(records.add).withAttrs({
        'nested': {'base': true},
      });

      log.info('first', attrs: attrs);
      nested['count'] = 2;
      attrs['later'] = true;
      log.info(
        'second',
        attrs: {
          'nested': {'base': null},
        },
      );

      expect(records[0].attrs, {
        'nested': {'base': true, 'count': 1},
        'nothing': null,
      });
      expect(records[1].attrs, {
        'nested': {'base': null},
      });
    });

    test('supports built-in and custom levels with numeric ordering', () {
      expect(Level.trace.value, -8);
      expect(Level.debug.value, -4);
      expect(Level.info.value, 0);
      expect(Level.success.value, Level.info.value);
      expect(Level.success, isNot(Level.info));
      expect(Level.warning.value, 4);
      expect(Level.error.value, 8);
      expect(Level.fatal.value, 12);
      expect(Level.trace < Level.info, isTrue);
      expect(Level.warning >= Level.info, isTrue);

      const custom = Level.custom(2, 'NOTICE');
      expect(custom.value, 2);
      expect(custom.name, 'NOTICE');
      expect(custom, const Level.custom(2, 'NOTICE'));
      expect(custom, isNot(const Level.custom(2, 'OTHER')));
      expect(custom.toString(), 'NOTICE');
      expect([Level.fatal, custom, Level.trace]..sort(), [
        Level.trace,
        custom,
        Level.fatal,
      ]);
    });

    test('rejects unsupported attr values at the call boundary', () {
      final log = CallbackLogger((_) {});

      expect(
        () => log.info('bad', attrs: {'bad': Object()}),
        throwsArgumentError,
      );
      expect(() => log.withAttrs({'bad': Object()}), throwsArgumentError);
    });

    test('carries error and stack metadata and clears nullable metadata', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add, name: 'app');
      final failure = StateError('boom');

      log.error('failed', attrs: {'ok': false}, error: failure);

      final record = records.single;
      expect(record.level, Level.error);
      expect(record.error, same(failure));
      expect(record.stackTrace, isNotNull);
      expect(record.isolate, isNull);

      final cleared = record.copyWith(
        error: null,
        stackTrace: null,
        isolate: null,
        attrs: {'cleared': true},
      );
      expect(cleared.error, isNull);
      expect(cleared.stackTrace, isNull);
      expect(cleared.isolate, isNull);
      expect(cleared.attrs, {'cleared': true});
      expect(cleared.message, 'failed');
      expect(cleared.level, Level.error);
    });

    test('exposes IsolateIdentity as portable immutable data', () {
      const identity = IsolateIdentity(
        id: 7,
        vmId: 'isolates/7',
        name: 'worker',
      );
      expect(identity.id, 7);
      expect(identity.vmId, 'isolates/7');
      expect(identity.name, 'worker');
      expect(identity.displayName, 'worker#7');
      expect(const IsolateIdentity(id: 3).displayName, '#3');
      expect(const IsolateIdentity(id: 3, name: '').displayName, '#3');

      final record = Record(
        time: DateTime.utc(2026),
        level: Level.info,
        message: 'hello',
        isolate: identity,
      );
      expect(record.isolate, same(identity));
    });

    test('IsolateIdentity.capture throws UnsupportedError on the web leaf', () {
      expect(
        IsolateIdentity.capture,
        throwsA(
          isA<UnsupportedError>().having(
            (error) => error.message,
            'message',
            contains('IsolateIdentity.capture is not supported'),
          ),
        ),
      );
    });
  });

  group('composition in browser runtimes', () {
    test('CallbackLogger delivers records and derives persistent attrs', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add, name: 'callback');
      final derived = log.withAttrs({'service': 'billing'});

      expect(derived, isA<CallbackLogger>());
      derived.info('event', attrs: {'ok': true});
      log.info('plain');

      expect(records.map((record) => record.name), ['callback', 'callback']);
      expect(records[0].attrs, {'service': 'billing', 'ok': true});
      expect(records[1].attrs, isEmpty);
    });

    test(
      'CallbackLogger contains callback failures and reports on web print',
      () {
        final lines = captureParentPrint(() {
          final log = CallbackLogger(
            (_) => throw StateError('callback failed'),
            name: 'callback',
          );
          expect(() => log.info('event'), returnsNormally);
        });

        expect(lines, hasLength(1));
        expect(lines.single, contains('logsmith: callback output failed'));
        expect(lines.single, contains('callback failed'));
      },
    );

    test('CallbackLogger reports failures to an onError hook', () {
      final errors = <Object>[];
      final stacks = <StackTrace>[];
      final log = CallbackLogger(
        (_) => throw StateError('callback failed'),
        onError: (error, stackTrace) {
          errors.add(error);
          stacks.add(stackTrace);
        },
      );

      log.info('event');

      expect(errors, [isA<StateError>()]);
      expect(stacks.single, isA<StackTrace>());
    });

    test('CompositeLogger forwards in order and contains child failures', () {
      final first = <String>[];
      final second = <String>[];
      final lines = captureParentPrint(() {
        final log = CompositeLogger([
          ThrowingLogger(StateError('first failed'), name: 'first'),
          CallbackLogger(
            (record) => second.add(record.message),
            name: 'second',
          ),
          CallbackLogger((record) => first.add(record.message), name: 'third'),
        ]);

        log.info('event', attrs: {'ok': true});
      });

      expect(first, ['event']);
      expect(second, ['event']);
      expect(lines.single, contains('logsmith: composite child output failed'));
      expect(lines.single, contains('first failed'));
    });

    test('CompositeLogger derives every child and rejects an empty list', () {
      final first = <Record>[];
      final second = <Record>[];
      final log = CompositeLogger([
        CallbackLogger(first.add),
        CallbackLogger(second.add),
      ]).withAttrs({'service': 'billing'});

      log.info('event', attrs: {'ok': true});

      expect(first.single.attrs, {'service': 'billing', 'ok': true});
      expect(second.single.attrs, {'service': 'billing', 'ok': true});
      expect(() => CompositeLogger(const []), throwsArgumentError);
    });

    test('AsyncLogger queues off the call path and drains on close', () async {
      final records = <Record>[];
      final log = AsyncLogger(
        CallbackLogger(records.add, name: 'async'),
        capacity: 2,
        onError: (error, stackTrace) {},
      );

      log.info('one');
      expect(records, isEmpty);
      log.info('two');
      log.info('three');
      await log.close();

      expect(records.map((record) => record.message), ['two', 'three']);
      expect(records.every((record) => record.name == 'async'), isTrue);
    });

    test('AsyncLogger drops the oldest record on capacity overflow', () async {
      final records = <Record>[];
      final errors = <Object>[];
      final log = AsyncLogger(
        CallbackLogger(records.add),
        capacity: 2,
        onError: (error, stackTrace) => errors.add(error),
      );

      log
        ..info('one')
        ..info('two')
        ..info('three');
      await log.close();

      expect(records.map((record) => record.message), ['two', 'three']);
      expect(errors, hasLength(1));
      expect(errors.single.toString(), contains('queue full'));
    });

    test('AsyncLogger drains fatal events synchronously', () async {
      final records = <Record>[];
      final log = AsyncLogger(CallbackLogger(records.add));

      log.info('queued');
      log.fatal('crash');

      expect(records.map((record) => record.message), ['queued', 'crash']);
      await log.close();
    });

    test('AsyncLogger shares its queue across withAttrs derivatives', () async {
      final records = <Record>[];
      final log = AsyncLogger(CallbackLogger(records.add));
      final derived = log.withAttrs({'service': 'billing'});

      derived.info('event', attrs: {'ok': true});
      await log.close();

      expect(records.single.attrs, {'service': 'billing', 'ok': true});
    });

    test('AsyncLogger drops records after close and reports them', () async {
      final errors = <Object>[];
      final records = <Record>[];
      final log = AsyncLogger(
        CallbackLogger(records.add),
        onError: (error, stackTrace) => errors.add(error),
      );

      await log.close();
      log.info('late');

      expect(records, isEmpty);
      expect(errors.single.toString(), contains('closed'));
    });

    test(
      'AsyncLogger reports inner failures through the web print path',
      () async {
        final lines = <String>[];
        await runZoned(
          () async {
            final log = AsyncLogger(ThrowingLogger(StateError('async failed')));
            log.info('event');
            await Future<void>.delayed(Duration.zero);
            await log.close();
          },
          zoneSpecification: ZoneSpecification(
            print: (_, _, _, line) => lines.add(line),
          ),
        );

        expect(lines, isNotEmpty);
        expect(lines.first, contains('logsmith: async output failed'));
        expect(lines.first, contains('async failed'));
      },
    );

    test('SilentLogger validates events without producing output', () {
      final log = SilentLogger(name: 'quiet');
      final derived = log.withAttrs({'service': 'billing'});

      expect(derived, isA<SilentLogger>());
      expect(() => log.info('ignored', attrs: {'ok': true}), returnsNormally);
      expect(
        () => log.info('bad', attrs: {'bad': Object()}),
        throwsArgumentError,
      );
    });
  });

  group('runtime control in browser runtimes', () {
    test('allows every event by default with zero counters', () {
      final records = <Record>[];
      final controller = RuntimeController();
      final log = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );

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
      expect(controller.counters.filtered, 0);
      expect(log.name, 'app');
      expect(records.first.name, 'app');
    });

    test('filters inclusively by numeric minimum level and custom levels', () {
      final records = <Record>[];
      final observed = <Record>[];
      final controller = RuntimeController()
        ..minimumLevel = Level.warning
        ..onFiltered = observed.add;
      final log = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );

      log
        ..trace('t')
        ..debug('d')
        ..info('i')
        ..success('s')
        ..warning('w')
        ..error('e')
        ..fatal('f');

      expect(records.map((record) => record.message), ['w', 'e', 'f']);
      expect(observed.map((record) => record.message), ['t', 'd', 'i', 's']);
      expect(controller.counters.filtered, 4);

      final customRecords = <Record>[];
      final customController = RuntimeController()
        ..minimumLevel = const Level.custom(2, 'NOTICE');
      final customLog = ControlledLogger(
        CallbackLogger(customRecords.add),
        controller: customController,
      );

      customLog
        ..info('info')
        ..log(const Level.custom(2, 'NOTICE'), 'notice')
        ..warning('warning');

      expect(customRecords.map((record) => record.message), [
        'notice',
        'warning',
      ]);
      expect(customController.counters.filtered, 1);
    });

    test('treats info and success equivalently at the numeric threshold', () {
      final records = <Record>[];
      final controller = RuntimeController()..minimumLevel = Level.success;
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log
        ..debug('debug')
        ..info('info')
        ..success('success');

      expect(records.map((record) => record.message), ['info', 'success']);
      expect(controller.counters.filtered, 1);
    });

    test('suppresses every event including fatal when disabled', () {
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
    });

    test('pauses into the replay buffer and replays in order on resume', () {
      final records = <Record>[];
      final replayed = <Record>[];
      final controller = RuntimeController()
        ..pause()
        ..onReplayed = replayed.add;
      final log = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );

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
      expect(replayed.map((record) => record.message), [
        'first',
        'second',
        'third',
      ]);
      expect(controller.counters.replayed, 3);
      expect(controller.counters.filtered, 0);
      expect(controller.counters.replayDropped, 0);
    });

    test('evaluates filtering at replay time and drops oldest on overflow', () {
      final records = <Record>[];
      final dropped = <Record>[];
      final filtered = <Record>[];
      final controller = RuntimeController()
        ..pause()
        ..onReplayDropped = dropped.add
        ..onFiltered = filtered.add;
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
        replayCapacity: 2,
      );

      log
        ..info('m0')
        ..info('m1')
        ..info('m2');

      expect(records, isEmpty);
      expect(controller.counters.replayDropped, 1);
      expect(dropped.single.message, 'm0');

      controller.minimumLevel = Level.warning;
      controller.resume();

      expect(records, isEmpty);
      expect(filtered.map((record) => record.message), ['m1', 'm2']);
      expect(controller.counters.filtered, 2);
      expect(controller.counters.replayed, 0);
    });

    test('snapshots paused attrs and shares state across withAttrs', () {
      final records = <Record>[];
      final nested = {'count': 1};
      final attrs = <String, Object?>{'nested': nested, 'nothing': null};
      final controller = RuntimeController()..pause();
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      ).withAttrs({'service': 'billing'});

      log.error('failed', attrs: attrs, error: 'boom');
      attrs['later'] = 'mutation';
      nested['count'] = 2;
      controller.resume();

      expect(records.single.attrs, {
        'service': 'billing',
        'nested': {'count': 1},
        'nothing': null,
      });
      expect(records.single.error, 'boom');
      expect(records.single.stackTrace, isNotNull);
      expect(controller.counters.replayed, 1);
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

    test('repeat coalescing is disabled by default', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final controller = RuntimeController(timeSource: time);
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log
        ..info('same')
        ..info('same')
        ..info('same');
      time.advance(const Duration(hours: 1));

      expect(records.map((record) => record.message), ['same', 'same', 'same']);
      expect(controller.counters.coalesced, 0);
    });

    test('coalesces repeats within a sliding window and emits a summary on '
        'quiet expiry', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final coalesced = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 2,
        )
        ..onCoalesced = coalesced.add;
      final log = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );

      log
        ..info('same')
        ..info('same')
        ..info('same')
        ..info('same');

      expect(records.map((record) => record.message), ['same', 'same']);
      expect(controller.counters.coalesced, 2);
      expect(coalesced.map((record) => record.message), ['same', 'same']);

      time.advance(const Duration(seconds: 9, milliseconds: 999));
      expect(records, hasLength(2));

      time.advance(const Duration(milliseconds: 1));
      expect(records, hasLength(3));
      final summary = records.last;
      expect(summary.level, Level.info);
      expect(summary.message, 'same');
      expect(summary.name, 'app');
      expect(repeatFacts(summary), {
        'suppressed': 2,
        'window': const Duration(seconds: 10),
        'pass_through': 2,
      });
    });

    test('a repeat extends the quiet window from the last occurrence', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        );
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log.info('same');
      time.advance(const Duration(seconds: 6));
      log.info('same');
      time.advance(const Duration(seconds: 6));
      expect(records, hasLength(1));

      time.advance(const Duration(seconds: 4));
      expect(records, hasLength(2));
      expect(repeatFacts(records.last)['suppressed'], 1);
    });

    test('a zero window is inert and invalid policy values are rejected', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration.zero,
          passThrough: 1,
        );
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log
        ..info('same')
        ..info('same');
      expect(records.map((record) => record.message), ['same', 'same']);
      expect(controller.counters.coalesced, 0);

      expect(
        () => RuntimeController().repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 1),
          passThrough: 0,
        ),
        throwsArgumentError,
      );
      expect(
        () => RuntimeController().repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: -1),
          passThrough: 1,
        ),
        throwsArgumentError,
      );
    });

    test('supports a custom repeat identity key', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = RepeatCoalescingPolicy(
          window: const Duration(seconds: 5),
          passThrough: 1,
          key: (record) => record.attrs['group'] as String?,
        );
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log.info('first', attrs: {'group': 'g'});
      log.info('second', attrs: {'group': 'g'});
      expect(records.map((record) => record.message), ['first']);
      expect(controller.counters.coalesced, 1);

      time.advance(const Duration(seconds: 5));
      expect(records, hasLength(2));
      expect(records.last.message, 'first');
      expect(repeatFacts(records.last)['suppressed'], 1);
    });
  });

  group('portable sink output in browser runtimes', () {
    test('writes one complete compact JSON frame per record by default', () {
      final primary = RecordingSink();
      final error = RecordingSink();
      final log = SinkLogger(primary, errorSink: error, name: 'audit');

      log.info('invoice charged', attrs: {'amount': 19.99});

      expect(error.writes, isEmpty);
      expect(primary.writes, hasLength(1));
      final frame = primary.writes.single;
      expect(frame, endsWith('\n'));
      final line = frame.substring(0, frame.length - 1);
      expect(line, isNot(contains('\n')));

      final decoded = jsonDecode(line) as Map<String, Object?>;
      expect(decoded['level'], 'INFO');
      expect(decoded['levelValue'], 0);
      expect(decoded['message'], 'invoice charged');
      expect(decoded['name'], 'audit');
      expect(decoded['attrs'], {'amount': 19.99});
      expect(DateTime.parse(decoded['time']! as String).isUtc, isTrue);
    });

    test('routes warning and above to the error sink by default', () {
      final primary = RecordingSink();
      final error = RecordingSink();
      final log = SinkLogger(
        primary,
        errorSink: error,
        serializer: const LineSerializer(),
      );

      log
        ..trace('trace')
        ..debug('debug')
        ..info('info')
        ..success('success')
        ..warning('warning')
        ..error('error')
        ..fatal('fatal');

      expect(primary.writes, [
        'TRACE trace\n',
        'DEBUG debug\n',
        'INFO info\n',
        'SUCCESS success\n',
      ]);
      expect(error.writes, [
        'WARN warning\n',
        'ERROR error\n',
        'FATAL fatal\n',
      ]);
    });

    test(
      'honors custom thresholds, null thresholds, and missing error sinks',
      () {
        final primary = RecordingSink();
        final error = RecordingSink();
        final configured = SinkLogger(
          primary,
          errorSink: error,
          errorThreshold: Level.error,
          serializer: const LineSerializer(),
        );

        configured
          ..warning('warning stays primary')
          ..error('error goes to error sink');

        expect(primary.writes, ['WARN warning stays primary\n']);
        expect(error.writes, ['ERROR error goes to error sink\n']);

        final allPrimary = RecordingSink();
        final allPrimaryError = RecordingSink();
        final nullThreshold = SinkLogger(
          allPrimary,
          errorSink: allPrimaryError,
          errorThreshold: null,
          serializer: const LineSerializer(),
        );

        nullThreshold
          ..warning('warning')
          ..fatal('fatal');

        expect(allPrimary.writes, ['WARN warning\n', 'FATAL fatal\n']);
        expect(allPrimaryError.writes, isEmpty);

        final fallback = RecordingSink();
        final noErrorSink = SinkLogger(
          fallback,
          serializer: const LineSerializer(),
        );

        noErrorSink
          ..info('info')
          ..warning('warning')
          ..fatal('fatal');

        expect(fallback.writes, [
          'INFO info\n',
          'WARN warning\n',
          'FATAL fatal\n',
        ]);
      },
    );

    test('routes custom levels numerically around the threshold', () {
      final primary = RecordingSink();
      final error = RecordingSink();
      final log = SinkLogger(
        primary,
        errorSink: error,
        errorThreshold: Level.warning,
        serializer: const LineSerializer(),
      );

      log
        ..log(const Level.custom(3, 'NOTICE'), 'below warning')
        ..log(const Level.custom(4, 'WARNISH'), 'at warning');

      expect(primary.writes, ['NOTICE below warning\n']);
      expect(error.writes, ['WARNISH at warning\n']);
    });

    test('uses a caller-supplied serializer and derives attrs', () {
      final primary = RecordingSink();
      final log = SinkLogger(
        primary,
        serializer: const LineSerializer(),
        name: 'custom',
      ).withAttrs({'service': 'billing'});

      log.warning('slow request', attrs: {'ok': true});

      expect(primary.writes, ['WARN slow request\n']);
    });

    test(
      'contains sink and serializer failures and reports through onError',
      () {
        final reported = <Object>[];
        final throwingSink = SinkLogger(
          ThrowingSink(),
          onError: (error, stackTrace) => reported.add(error),
        );
        final throwingSerializer = SinkLogger(
          RecordingSink(),
          serializer: const ThrowingSerializer(),
          onError: (error, stackTrace) => reported.add(error),
        );

        expect(() => throwingSink.info('dropped'), returnsNormally);
        expect(() => throwingSerializer.info('dropped'), returnsNormally);
        expect(reported, hasLength(2));
        expect(reported[0].toString(), contains('sink write failed'));
        expect(reported[1].toString(), contains('serializer failed'));
      },
    );

    test(
      'reports sink failures through the portable print path by default',
      () {
        final lines = captureParentPrint(() {
          final log = SinkLogger(ThrowingSink());
          expect(() => log.info('dropped'), returnsNormally);
        });

        expect(lines.single, contains('logsmith: sink output failed'));
        expect(lines.single, contains('sink write failed'));
      },
    );
  });

  group('portable print capture in browser runtimes', () {
    test(
      'converts one print line into one info record with capture source',
      () {
        final records = <Record>[];
        final destination = CallbackLogger(records.add, name: 'capture');

        final original = captureParentPrint(() {
          PrintCapture.run(destination, () {
            print('captured');
          });
        });

        expect(records, hasLength(1));
        final record = records.single;
        expect(record.level, Level.info);
        expect(record.message, 'captured');
        expect(record.attrs, {
          'logsmith': {
            'capture': {'source': 'print'},
          },
        });
        expect(record.name, 'capture');
        expect(original, isEmpty);
      },
    );

    test('uses the configured severity and preserves printed content', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);

      final original = captureParentPrint(() {
        PrintCapture.run(destination, () {
          print('');
          print('  leading and trailing  ');
          print('line one\nline two');
          print(42);
        }, severity: Level.warning);
      });

      expect(original, isEmpty);
      expect(records.map((record) => record.level), [
        Level.warning,
        Level.warning,
        Level.warning,
        Level.warning,
      ]);
      expect(records.map((record) => record.message), [
        '',
        '  leading and trailing  ',
        'line one\nline two',
        '42',
      ]);
    });

    test('does not capture prints outside the dynamic region', () {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);

      final original = captureParentPrint(() {
        print('before');
        PrintCapture.run(destination, () {
          print('inside');
        });
        print('after');
      });

      expect(records.map((record) => record.message), ['inside']);
      expect(original, ['before', 'after']);
    });

    test('returns the body result and captures async zone work', () async {
      final records = <Record>[];
      final destination = CallbackLogger(records.add);

      final syncResult = PrintCapture.run(destination, () {
        print('sync');
        return 42;
      });
      expect(syncResult, 42);

      final futureResult = await PrintCapture.run(destination, () async {
        print('before await');
        await Future<void>.delayed(Duration.zero);
        print('after await');
        scheduleMicrotask(() => print('microtask'));
        await Future<void>.delayed(Duration.zero);
        return 'done';
      });

      expect(futureResult, 'done');
      expect(records.map((record) => record.message), [
        'sync',
        'before await',
        'after await',
        'microtask',
      ]);
    });

    test('tee converts first, then forwards to the parent print path', () {
      final events = <String>[];
      final records = <Record>[];
      final destination = CallbackLogger((record) {
        records.add(record);
        events.add('record:${record.message}');
      });

      runZoned(
        () {
          PrintCapture.run(destination, () {
            print('hello');
          }, tee: true);
        },
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => events.add('raw:$line'),
        ),
      );

      expect(records.map((record) => record.message), ['hello']);
      expect(events, ['record:hello', 'raw:hello']);
    });

    test('nested scopes are innermost-wins and nested tee chains outward', () {
      final outerMessages = <String>[];
      final innerMessages = <String>[];
      final outerDestination = CallbackLogger(
        (record) => outerMessages.add(record.message),
      );
      final innerDestination = CallbackLogger(
        (record) => innerMessages.add(record.message),
      );

      final original = captureParentPrint(() {
        PrintCapture.run(outerDestination, () {
          print('outer before');
          PrintCapture.run(innerDestination, () {
            print('inner only');
          });
          PrintCapture.run(innerDestination, () {
            print('chained');
          }, tee: true);
          print('outer after');
        });
      });

      expect(outerMessages, ['outer before', 'chained', 'outer after']);
      expect(innerMessages, ['inner only', 'chained']);
      expect(original, isEmpty);
    });

    test(
      'captured records are ordinary records for destination derivation',
      () {
        final records = <Record>[];
        final destination = CallbackLogger(records.add)
            .withAttrs({'component': 'legacy'});

        PrintCapture.run(destination, () {
          print('derived');
        });

        expect(records.single.attrs, {
          'component': 'legacy',
          'logsmith': {
            'capture': {'source': 'print'},
          },
        });
      },
    );

    test('destination print output is recursion-protected and forwarded', () {
      final records = <Record>[];
      final destination = CallbackLogger((record) {
        records.add(record);
        print('destination echo');
      });

      final original = captureParentPrint(() {
        PrintCapture.run(destination, () {
          print('input');
        });
      });

      expect(records.map((record) => record.message), ['input']);
      expect(original, ['destination echo']);
    });

    test('contains destination failures and observes them through onError', () {
      final errors = <Object>[];
      final destination = ThrowingLogger(StateError('destination down'));

      final original = captureParentPrint(() {
        PrintCapture.run(
          destination,
          () {
            print('teed');
          },
          tee: true,
          onError: (error, stackTrace) => errors.add(error),
        );
      });

      expect(errors, [isA<StateError>()]);
      expect(original, ['teed']);
    });

    test('reports destination failures through guarded diagnostics', () {
      final destination = ThrowingLogger(StateError('destination down'));
      final lines = captureParentPrint(() {
        PrintCapture.run(destination, () {
          print('line');
        });
      });

      expect(
        lines.single,
        contains('logsmith: capture failed: Bad state: destination down'),
      );
    });

    test('body errors propagate normally in sync and async bodies', () async {
      final destination = CallbackLogger((_) {});

      expect(
        () => PrintCapture.run(
          destination,
          () => throw StateError('sync body failed'),
        ),
        throwsStateError,
      );
      await expectLater(
        PrintCapture.run(destination, () async {
          await Future<void>.delayed(Duration.zero);
          throw StateError('async body failed');
        }),
        throwsStateError,
      );
    });
  });
}
