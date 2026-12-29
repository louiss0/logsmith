import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith/src/attr.dart' show mergeAttrs;
import 'package:logsmith/src/v2/fallback_diagnostics.dart'
    show runWithAdapterDiagnosticSink;
import 'package:logsmith/src/v2/repeat_identity.dart';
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

Map<String, Object?> repeatFacts(Record record) =>
    (record.attrs['logsmith']! as Map<String, Object?>)['repeat']!
        as Map<String, Object?>;

Record identityRecord({
  DateTime? time,
  Level level = Level.info,
  String message = 'message',
  Map<String, Object?> attrs = const {},
  String? name = 'app',
  Object? error,
  StackTrace? stackTrace,
  String? caller,
  IsolateIdentity? isolate,
}) => Record(
  time: time ?? DateTime.utc(2026, 1, 1),
  level: level,
  message: message,
  attrs: attrs,
  name: name,
  error: error,
  stackTrace: stackTrace,
  caller: caller,
  isolate: isolate,
);

final class ThrowingToStringError {
  @override
  String toString() => throw StateError('cannot print');
}

final class OtherThrowingToStringError {
  @override
  String toString() => throw StateError('also cannot print');
}

void main() {
  group('repeat coalescing basics', () {
    test(
      'emits the pass-through allowance including the first and a summary on '
      'quiet-window expiry',
      () {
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

        log.info('same');
        log.info('same');
        log.info('same');
        log.info('same');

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
      },
    );

    test(
      'is disabled by default even for repeated events and elapsed time',
      () {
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

        expect(records.map((record) => record.message), [
          'same',
          'same',
          'same',
        ]);
        expect(controller.counters.coalesced, 0);
      },
    );

    test('allows one copy when passThrough is 1', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 1),
          passThrough: 1,
        );
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log
        ..warning('once')
        ..warning('once')
        ..warning('once');

      expect(records.map((record) => record.message), ['once']);
      expect(controller.counters.coalesced, 2);

      time.advance(const Duration(seconds: 1));
      expect(records.map((record) => record.message), ['once', 'once']);
      expect(repeatFacts(records.last)['suppressed'], 2);
    });

    test(
      'treats a zero window as inert and rejects negative configuration',
      () {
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
          ..info('same')
          ..info('same');
        time.advance(const Duration(seconds: 30));

        expect(records.map((record) => record.message), [
          'same',
          'same',
          'same',
        ]);
        expect(controller.counters.coalesced, 0);

        final original = controller.repeatPolicy;
        expect(
          () => controller.repeatPolicy = RepeatCoalescingPolicy(
            window: const Duration(seconds: 1),
            passThrough: 0,
          ),
          throwsArgumentError,
        );
        expect(
          () => controller.repeatPolicy = RepeatCoalescingPolicy(
            window: const Duration(seconds: 1),
            passThrough: -2,
          ),
          throwsArgumentError,
        );
        expect(
          () => controller.repeatPolicy = RepeatCoalescingPolicy(
            window: const Duration(milliseconds: -1),
            passThrough: 2,
          ),
          throwsArgumentError,
        );
        expect(controller.repeatPolicy, same(original));
      },
    );
  });

  group('sliding window', () {
    test(
      'extends the burst on every matching repeat including suppressed ones',
      () {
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
        time.advance(const Duration(seconds: 9));
        log.info('same');
        time.advance(const Duration(seconds: 9));
        log.info('same');

        // Each matching repeat rescheduled the single pending expiration.
        time.advance(const Duration(seconds: 9));
        expect(records, hasLength(1));
        time.advance(const Duration(seconds: 1));
        expect(records, hasLength(2));
        expect(repeatFacts(records.last)['suppressed'], 2);
        expect(controller.counters.coalesced, 2);

        // The old expiration callbacks were cancelled, so no duplicate summary.
        time.advance(const Duration(minutes: 5));
        expect(records, hasLength(2));
      },
    );

    test('delivered repeats within the allowance also extend the burst', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 2,
        );
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log.info('same');
      time.advance(const Duration(seconds: 6));
      log.info('same');
      time.advance(const Duration(seconds: 6));
      log.info('same');

      expect(records, hasLength(2));
      time.advance(const Duration(seconds: 9));
      expect(records, hasLength(2));
      time.advance(const Duration(seconds: 1));
      expect(records, hasLength(3));
      expect(repeatFacts(records.last)['suppressed'], 1);
    });

    test('starts a fresh burst with a fresh allowance after quiet expiry', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 5),
          passThrough: 1,
        );
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log.info('same');
      log.info('same');
      time.advance(const Duration(seconds: 5));
      expect(records, hasLength(2));
      expect(repeatFacts(records.last)['suppressed'], 1);

      log.info('same');
      expect(records.map((record) => record.message), ['same', 'same', 'same']);
      log.info('same');
      expect(controller.counters.coalesced, 2);
    });
  });

  group('burst end on different events', () {
    test(
      'resolves the prior burst summary before delivering a distinct event',
      () {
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

        log
          ..info('alpha')
          ..info('alpha')
          ..info('alpha')
          ..info('beta');

        expect(records.map((record) => record.message), [
          'alpha',
          'alpha',
          'beta',
        ]);
        expect(repeatFacts(records[1])['suppressed'], 2);
        expect(records[1].attrs.containsKey('logsmith'), isTrue);
        expect(records[2].attrs, isEmpty);
        expect(controller.counters.coalesced, 2);

        time.advance(const Duration(seconds: 10));
        expect(records, hasLength(3));
      },
    );

    test('never rate-limits distinct events', () {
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

      for (var index = 0; index < 20; index++) {
        log.info('event $index');
      }
      time.advance(const Duration(seconds: 10));

      expect(records, hasLength(20));
      expect(controller.counters.coalesced, 0);
    });

    test('keeps separate bursts per effective identity', () {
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

      log
        ..info('alpha')
        ..info('beta')
        ..info('alpha')
        ..info('beta')
        ..info('beta');

      expect(records.map((record) => record.message), [
        'alpha',
        'beta',
        'alpha',
        'beta',
      ]);
      expect(controller.counters.coalesced, 1);
      time.advance(const Duration(seconds: 10));

      expect(records.map((record) => record.message), [
        'alpha',
        'beta',
        'alpha',
        'beta',
        'beta',
      ]);
      expect(repeatFacts(records.last)['suppressed'], 1);
    });
  });

  group('default repeat identity', () {
    test('excludes timestamp, caller, stack trace, and isolate metadata', () {
      final baseline = defaultRepeatIdentity(identityRecord());
      final variations = [
        identityRecord(time: DateTime.utc(2030, 5, 6)),
        identityRecord(caller: 'package:app/a.dart:1'),
        identityRecord(caller: 'package:app/b.dart:99'),
        identityRecord(stackTrace: StackTrace.current),
        identityRecord(isolate: const IsolateIdentity(id: 7, name: 'worker')),
        identityRecord(
          time: DateTime.utc(2030),
          caller: 'package:app/c.dart:3',
          stackTrace: StackTrace.current,
        ),
      ];

      for (final variation in variations) {
        expect(defaultRepeatIdentity(variation), baseline);
      }
    });

    test('includes logger name, level, message, attrs, and error identity', () {
      final baseline = defaultRepeatIdentity(identityRecord());

      expect(
        defaultRepeatIdentity(identityRecord(name: 'other')),
        isNot(baseline),
      );
      expect(
        defaultRepeatIdentity(identityRecord(name: null)),
        isNot(baseline),
      );
      expect(
        defaultRepeatIdentity(identityRecord(level: Level.warning)),
        isNot(baseline),
      );
      expect(
        defaultRepeatIdentity(identityRecord(level: Level.success)),
        isNot(baseline),
      );
      expect(
        defaultRepeatIdentity(
          identityRecord(level: const Level.custom(0, 'NOTICE')),
        ),
        isNot(defaultRepeatIdentity(identityRecord(level: Level.info))),
      );
      expect(
        defaultRepeatIdentity(identityRecord(message: 'different')),
        isNot(baseline),
      );
      expect(
        defaultRepeatIdentity(identityRecord(attrs: {'a': 1})),
        isNot(baseline),
      );
      expect(
        defaultRepeatIdentity(identityRecord(error: StateError('boom'))),
        isNot(baseline),
      );
    });

    test('normalizes attr key order recursively while keeping list order', () {
      final left = defaultRepeatIdentity(
        identityRecord(
          attrs: {
            'a': 1,
            'b': {'x': true, 'y': null},
            'c': ['first', 'second'],
          },
        ),
      );
      final reordered = defaultRepeatIdentity(
        identityRecord(
          attrs: {
            'c': ['first', 'second'],
            'b': {'y': null, 'x': true},
            'a': 1,
          },
        ),
      );
      final reorderedList = defaultRepeatIdentity(
        identityRecord(
          attrs: {
            'a': 1,
            'b': {'x': true, 'y': null},
            'c': ['second', 'first'],
          },
        ),
      );

      expect(reordered, left);
      expect(reorderedList, isNot(left));
    });

    test('distinguishes explicit null, absent keys, and normalized types', () {
      final absent = defaultRepeatIdentity(identityRecord());
      final explicitNull = defaultRepeatIdentity(
        identityRecord(attrs: {'a': null}),
      );
      final integer = defaultRepeatIdentity(identityRecord(attrs: {'a': 1}));
      final doubleValue = defaultRepeatIdentity(
        identityRecord(attrs: {'a': 1.0}),
      );
      final stringValue = defaultRepeatIdentity(
        identityRecord(attrs: {'a': '1'}),
      );

      expect(explicitNull, isNot(absent));
      expect(integer, isNot(doubleValue));
      expect(integer, isNot(stringValue));
      expect(
        defaultRepeatIdentity(
          identityRecord(
            attrs: {
              'when': DateTime.utc(2026, 1, 1),
              'how_long': const Duration(seconds: 2),
              'where': Uri.parse('https://example.test/a'),
            },
          ),
        ),
        defaultRepeatIdentity(
          identityRecord(
            attrs: {
              'where': Uri.parse('https://example.test/a'),
              'how_long': const Duration(seconds: 2),
              'when': DateTime.utc(2026, 1, 1),
            },
          ),
        ),
      );
    });

    test('uses error runtime type and message where available', () {
      final stateA = defaultRepeatIdentity(
        identityRecord(error: StateError('a')),
      );
      final stateA2 = defaultRepeatIdentity(
        identityRecord(error: StateError('a')),
      );
      final stateB = defaultRepeatIdentity(
        identityRecord(error: StateError('b')),
      );
      final formatException = defaultRepeatIdentity(
        identityRecord(error: const FormatException('a')),
      );
      final none = defaultRepeatIdentity(identityRecord());

      expect(stateA, stateA2);
      expect(stateA, isNot(stateB));
      expect(stateA, isNot(formatException));
      expect(stateA, isNot(none));
    });

    test('contains throwing error toString implementations', () {
      final first = defaultRepeatIdentity(
        identityRecord(error: ThrowingToStringError()),
      );
      final second = defaultRepeatIdentity(
        identityRecord(error: ThrowingToStringError()),
      );
      final other = defaultRepeatIdentity(
        identityRecord(error: OtherThrowingToStringError()),
      );

      expect(first, second);
      expect(first, isNot(other));
    });
  });

  group('repeat identity in the controlled pipeline', () {
    test('coalesces across timestamps and stack traces and keeps error types apart', () {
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

      log.error('failed', error: StateError('boom'));
      log.error(
        'failed',
        error: StateError('boom'),
        stackTrace: StackTrace.current,
      );
      log.error('failed', error: StateError('other'));
      log.error('failed', error: const FormatException('boom'));

      expect(records.map((record) => record.message), [
        'failed',
        'failed',
        'failed',
        'failed',
      ]);
      expect(records[1].attrs.containsKey('logsmith'), isTrue);
      expect(repeatFacts(records[1])['suppressed'], 1);
      expect(records[1].error, isA<StateError>());
      expect((records[2].error! as StateError).message, 'other');
      expect(records[3].error, isA<FormatException>());
      expect(controller.counters.coalesced, 1);
    });

    test('coalesces reordered attrs but not distinct attr shapes', () {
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

      log.info(
        'event',
        attrs: {
          'a': 1,
          'nested': {'x': 1, 'y': 2},
        },
      );
      log.info(
        'event',
        attrs: {
          'nested': {'y': 2, 'x': 1},
          'a': 1,
        },
      );
      log.info(
        'event',
        attrs: {
          'a': 1,
          'nested': {'x': 2, 'y': 2},
        },
      );
      log.info('event', attrs: {'a': null});

      expect(records, hasLength(4));
      expect(controller.counters.coalesced, 1);
    });

    test(
      'lets a custom key override the default identity and fall back on null',
      () {
        final time = ManualTimeSource();
        final records = <Record>[];
        final seen = <Record>[];
        final controller = RuntimeController(timeSource: time)
          ..repeatPolicy = RepeatCoalescingPolicy(
            window: const Duration(seconds: 10),
            passThrough: 1,
            key: (record) {
              seen.add(record);
              if (record.message == 'skip') return null;
              return 'constant';
            },
          );
        final log = ControlledLogger(
          CallbackLogger(records.add, name: 'app'),
          controller: controller,
        );

        log.info('first');
        log.warning('second');
        log.info('skip');
        log.info('skip');

        expect(records.map((record) => record.message), [
          'first',
          'first',
          'skip',
        ]);
        expect(records[1].attrs.containsKey('logsmith'), isTrue);
        expect(repeatFacts(records[1])['suppressed'], 1);
        expect(controller.counters.coalesced, 2);
        expect(seen, hasLength(4));
        expect(seen.first.name, 'app');

        time.advance(const Duration(seconds: 10));
        expect(records.map((record) => record.message), [
          'first',
          'first',
          'skip',
          'skip',
        ]);
        final summary = records[1];
        expect(summary.level, Level.info);
        expect(summary.message, 'first');
        expect(repeatFacts(summary)['suppressed'], 1);
        final skipSummary = records[3];
        expect(skipSummary.level, Level.info);
        expect(repeatFacts(skipSummary)['suppressed'], 1);
      },
    );

    test(
      'passes effective attrs to the key callback and contains key failures',
      () {
        final diagnostics = RecordingSink();
        final time = ManualTimeSource();
        final records = <Record>[];
        final seenAttrs = <Map<String, Object?>>[];
        final controller = RuntimeController(timeSource: time)
          ..repeatPolicy = RepeatCoalescingPolicy(
            window: const Duration(seconds: 10),
            passThrough: 1,
            key: (record) {
              seenAttrs.add(record.attrs);
              if (record.message == 'explode') {
                throw StateError('key failed');
              }
              return null;
            },
          );
        final log = ControlledLogger(
          CallbackLogger(records.add, name: 'app'),
          controller: controller,
        );
        final derived = log.withAttrs({'service': 'billing'});

        derived.info('event', attrs: {'request': 1});
        derived.info('event', attrs: {'request': 1});
        runWithAdapterDiagnosticSink(
          diagnosticSink: diagnostics,
          body: () {
            log.info('explode');
            log.info('explode');
          },
        );

        expect(seenAttrs.first, {'service': 'billing', 'request': 1});
        expect(records.map((record) => record.message), [
          'event',
          'event',
          'explode',
        ]);
        expect(repeatFacts(records[1])['suppressed'], 1);
        expect(controller.counters.coalesced, 2);
        expect(diagnostics.text, contains('repeat key failed'));
        expect(diagnostics.text, contains('key failed'));
      },
    );
  });

  group('burst summaries', () {
    test('preserve message, level, error, stack, and attrs with reserved repeat facts', () {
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
      final stack = StackTrace.current;

      log.error(
        'failed',
        attrs: {
          'logsmith': {
            'repeat': {'suppressed': 999, 'extra': 'caller'},
            'other': 1,
          },
          'x': 1,
          'nested': {'a': 1, 'b': null},
        },
        error: StateError('boom'),
        stackTrace: stack,
      );
      log.error(
        'failed',
        attrs: {
          'logsmith': {
            'repeat': {'suppressed': 999, 'extra': 'caller'},
            'other': 1,
          },
          'x': 1,
          'nested': {'a': 1, 'b': null},
        },
        error: StateError('boom'),
        stackTrace: stack,
      );

      time.advance(const Duration(seconds: 10));
      expect(records, hasLength(2));
      final summary = records.last;
      expect(summary.level, Level.error);
      expect(summary.message, 'failed');
      expect(summary.error, isA<StateError>());
      expect(identical(summary.stackTrace, stack), isTrue);
      expect(summary.attrs['x'], 1);
      expect(summary.attrs['nested'], {'a': 1, 'b': null});
      final logsmith = summary.attrs['logsmith']! as Map<String, Object?>;
      expect(logsmith['other'], 1);
      expect(logsmith['repeat'], {
        'suppressed': 1,
        'window': const Duration(seconds: 10),
        'pass_through': 1,
      });
    });

    test('replace non-map reserved logsmith caller attrs', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 5),
          passThrough: 1,
        );
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log.info('same', attrs: {'logsmith': 'caller value', 'k': 'v'});
      log.info('same', attrs: {'logsmith': 'caller value', 'k': 'v'});
      time.advance(const Duration(seconds: 5));

      expect(records, hasLength(2));
      final summary = records.last;
      expect(summary.attrs['k'], 'v');
      expect(summary.attrs['logsmith'], {
        'repeat': {
          'suppressed': 1,
          'window': const Duration(seconds: 5),
          'pass_through': 1,
        },
      });
    });

    test('obeys then-current level filtering at emission time', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final filtered = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        )
        ..onFiltered = filtered.add;
      final log = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );

      log.warning('careful');
      log.warning('careful');
      controller.minimumLevel = Level.fatal;
      time.advance(const Duration(seconds: 10));

      expect(records.map((record) => record.message), ['careful']);
      expect(filtered, hasLength(1));
      expect(filtered.single.message, 'careful');
      expect(filtered.single.level, Level.warning);
      expect(repeatFacts(filtered.single)['suppressed'], 1);
      expect(controller.counters.filtered, 1);
      expect(controller.counters.coalesced, 1);
    });

    test('obeys the disabled state at emission time', () {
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

      log.warning('careful');
      log.warning('careful');
      controller.enabled = false;
      time.advance(const Duration(seconds: 10));

      expect(records, hasLength(1));
      expect(controller.counters.filtered, 1);
      expect(controller.counters.coalesced, 1);
    });

    test('does not itself participate in repeat coalescing', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = RepeatCoalescingPolicy(
          window: const Duration(seconds: 10),
          passThrough: 1,
          key: (record) => 'constant',
        );
      final log = ControlledLogger(
        CallbackLogger(records.add),
        controller: controller,
      );

      log.info('same');
      log.info('same');
      time.advance(const Duration(seconds: 10));
      expect(records, hasLength(2));
      expect(repeatFacts(records.last)['suppressed'], 1);
      expect(controller.counters.coalesced, 1);

      log.info('same');
      expect(records, hasLength(3));
      expect(records.last.attrs, isEmpty);
      log.info('same');
      expect(controller.counters.coalesced, 2);

      time.advance(const Duration(seconds: 10));
      expect(records, hasLength(4));
      expect(repeatFacts(records.last)['suppressed'], 1);
      expect(controller.counters.coalesced, 2);
    });

    test(
      'contains summary delivery failures without failing time advancement',
      () {
        final diagnostics = RecordingSink();
        final time = ManualTimeSource();
        final failing = _ThrowingLogger();
        final controller = RuntimeController(timeSource: time)
          ..repeatPolicy = const RepeatCoalescingPolicy(
            window: Duration(seconds: 10),
            passThrough: 1,
          );
        final log = ControlledLogger(failing, controller: controller);

        runWithAdapterDiagnosticSink(
          diagnosticSink: diagnostics,
          body: () {
            log.info('event');
            log.info('event');
            time.advance(const Duration(seconds: 10));
            time.advance(const Duration(seconds: 10));
          },
        );

        expect(failing.attempts, 2);
        expect(
          'controlled logger output failed'.allMatches(diagnostics.text).length,
          2,
        );
        expect(controller.counters.coalesced, 1);
      },
    );
  });

  group('filtered and disabled events do not update repeat state', () {
    test('filtered matching events do not extend an active burst', () {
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
      log.info('same');
      log.info('same');
      expect(controller.counters.coalesced, 2);

      controller.minimumLevel = Level.error;
      time.advance(const Duration(seconds: 9));
      log.info('same');
      expect(controller.counters.filtered, 1);

      controller.minimumLevel = Level.trace;
      time.advance(const Duration(seconds: 1));
      expect(records, hasLength(2));
      expect(repeatFacts(records.last)['suppressed'], 2);
      expect(controller.counters.coalesced, 2);
    });

    test('filtered distinct events neither end nor start bursts', () {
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

      log.info('alpha');
      log.info('alpha');
      log.info('alpha');
      controller.minimumLevel = Level.error;

      log.info('beta');
      log.info('beta');
      controller.minimumLevel = Level.trace;
      time.advance(const Duration(seconds: 10));

      expect(records.map((record) => record.message), ['alpha', 'alpha']);
      expect(repeatFacts(records.last)['suppressed'], 2);
      expect(controller.counters.filtered, 2);
      expect(controller.counters.coalesced, 2);
    });

    test('disabled events do not update repeat state', () {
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
      log.info('same');
      controller.enabled = false;
      log.info('same');
      log.warning('same');
      expect(controller.counters.filtered, 2);
      expect(controller.counters.coalesced, 1);

      controller.enabled = true;
      time.advance(const Duration(seconds: 9));
      log.info('same');
      expect(controller.counters.coalesced, 2);
      time.advance(const Duration(seconds: 9));
      expect(records, hasLength(1));
      time.advance(const Duration(seconds: 1));
      expect(records, hasLength(2));
      expect(repeatFacts(records.last)['suppressed'], 2);
    });
  });

  group('coalesced accounting, hooks, and policy changes', () {
    test('reports suppressed repetitions with effective attrs and contains hook failures', () {
      final diagnostics = RecordingSink();
      final time = ManualTimeSource();
      final records = <Record>[];
      final coalesced = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        )
        ..onCoalesced = (record) {
          coalesced.add(record);
          throw StateError('coalesced hook failed');
        };
      final log = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );
      final derived = log.withAttrs({'service': 'billing'});

      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () {
          derived.info('event', attrs: {'request': 1});
          derived.info('event', attrs: {'request': 1});
        },
      );

      expect(records.map((record) => record.message), ['event']);
      expect(controller.counters.coalesced, 1);
      expect(coalesced, hasLength(1));
      expect(coalesced.single.message, 'event');
      expect(coalesced.single.level, Level.info);
      expect(coalesced.single.name, 'app');
      expect(coalesced.single.attrs, {'service': 'billing', 'request': 1});
      expect(diagnostics.text, contains('onCoalesced hook failed'));
      expect(diagnostics.text, contains('coalesced hook failed'));
    });

    test('contains onFiltered failures when a summary is filtered', () {
      final diagnostics = RecordingSink();
      final time = ManualTimeSource();
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        )
        ..onFiltered = (record) => throw StateError('filter hook failed');
      final log = ControlledLogger(
        CallbackLogger((record) {}),
        controller: controller,
      );

      log.warning('careful');
      log.warning('careful');
      controller.minimumLevel = Level.fatal;

      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () => time.advance(const Duration(seconds: 10)),
      );

      expect(controller.counters.filtered, 1);
      expect(diagnostics.text, contains('onFiltered hook failed'));
      expect(diagnostics.text, contains('filter hook failed'));
    });

    test(
      'replacing the policy resolves the old burst with the old policy facts',
      () {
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
        log.info('same');
        controller.repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 5),
          passThrough: 2,
        );
        log.info('same');

        expect(records, hasLength(3));
        expect(repeatFacts(records[1]), {
          'suppressed': 1,
          'window': const Duration(seconds: 10),
          'pass_through': 1,
        });

        log.info('same');
        log.info('same');
        expect(records, hasLength(4));
        expect(controller.counters.coalesced, 2);

        time.advance(const Duration(seconds: 5));
        expect(records, hasLength(5));
        expect(repeatFacts(records.last), {
          'suppressed': 1,
          'window': const Duration(seconds: 5),
          'pass_through': 2,
        });
      },
    );

    test(
      'clearing the policy resolves the old burst at admission or expiry',
      () {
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
        log.info('same');
        controller.repeatPolicy = null;
        log.info('same');
        log.info('same');

        expect(records.map((record) => record.message), [
          'same',
          'same',
          'same',
          'same',
        ]);
        expect(repeatFacts(records[1])['suppressed'], 1);
        expect(controller.counters.coalesced, 1);
        time.advance(const Duration(seconds: 10));
        expect(records, hasLength(4));

        controller.repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        );
        log.info('other');
        log.info('other');
        controller.repeatPolicy = null;
        time.advance(const Duration(seconds: 10));
        expect(records, hasLength(6));
        expect(records.last.message, 'other');
        expect(repeatFacts(records.last)['suppressed'], 1);
      },
    );

    test('keeps counter snapshots immutable across coalescing decisions', () {
      final time = ManualTimeSource();
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        );
      final log = ControlledLogger(
        CallbackLogger((record) {}),
        controller: controller,
      );

      log.info('same');
      final before = controller.counters;
      log.info('same');
      final after = controller.counters;

      expect(before.coalesced, 0);
      expect(after.coalesced, 1);
    });

    test('hook records include tracked persistent attrs but not hidden inner attrs', () {
      final time = ManualTimeSource();
      final filtered = <Record>[];
      final inner = TestInnerLogger(
        name: 'app',
        persistentAttrs: {'hidden': 'inner'},
      );
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        )
        ..minimumLevel = Level.error
        ..onFiltered = filtered.add;
      final log = ControlledLogger(inner, controller: controller);
      final derived = log.withAttrs({'service': 'billing'});

      derived.info('filtered', attrs: {'request': 1});

      expect(filtered, hasLength(1));
      expect(filtered.single.attrs, {'service': 'billing', 'request': 1});
      expect(controller.counters.filtered, 1);
    });
  });

  group('lifecycle resolution', () {
    test(
      'flush resolves a pending burst before inner flush and cancels expiry',
      () async {
        final time = ManualTimeSource();
        final events = <String>[];
        final inner = TestInnerLogger(name: 'app', events: events);
        final controller = RuntimeController(timeSource: time)
          ..repeatPolicy = const RepeatCoalescingPolicy(
            window: Duration(seconds: 10),
            passThrough: 1,
          );
        final log = ControlledLogger(inner, controller: controller);

        log
          ..info('same')
          ..info('same')
          ..info('same');
        expect(events, ['log:same']);

        await log.flush();

        expect(events, ['log:same', 'log:same', 'flush']);
        expect(inner.records, hasLength(2));
        expect(repeatFacts(inner.records.last)['suppressed'], 2);
        expect(inner.flushCalls, 1);
        expect(controller.counters.coalesced, 2);

        time.advance(const Duration(seconds: 10));
        expect(events, ['log:same', 'log:same', 'flush']);
      },
    );

    test('close resolves a pending burst before inner close and emits no later summaries', () async {
      final diagnostics = RecordingSink();
      final time = ManualTimeSource();
      final events = <String>[];
      final inner = TestInnerLogger(name: 'app', events: events);
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        );
      final log = ControlledLogger(inner, controller: controller);

      log
        ..info('same')
        ..info('same')
        ..info('same');
      await log.close();

      expect(events, ['log:same', 'log:same', 'close']);
      expect(inner.records, hasLength(2));
      expect(repeatFacts(inner.records.last)['suppressed'], 2);
      expect(inner.closeCalls, 1);

      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () {
          time.advance(const Duration(seconds: 10));
          expect(() => log.info('same'), returnsNormally);
        },
      );
      expect(events, ['log:same', 'log:same', 'close']);
      expect(controller.counters.coalesced, 2);
      expect(diagnostics.text, contains('controlled logger is closed'));

      await log.close();
      expect(inner.closeCalls, 1);
      expect(events, ['log:same', 'log:same', 'close']);
    });

    test('flush while paused replays buffered records and resolves repeat state directly', () async {
      final time = ManualTimeSource();
      final events = <String>[];
      final inner = TestInnerLogger(name: 'app', events: events);
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        )
        ..pause();
      final log = ControlledLogger(inner, controller: controller);

      log
        ..info('same')
        ..info('same');
      expect(events, isEmpty);

      await log.flush();

      expect(events, ['log:same', 'log:same', 'flush']);
      expect(inner.records, hasLength(2));
      expect(repeatFacts(inner.records.last)['suppressed'], 1);
      expect(controller.paused, isTrue);
      expect(controller.counters.replayed, 1);
      expect(controller.counters.coalesced, 1);

      log.info('same');
      expect(events, ['log:same', 'log:same', 'flush']);
      controller.resume();
      expect(events, ['log:same', 'log:same', 'flush', 'log:same']);
      expect(controller.counters.replayed, 2);
    });

    test('close while paused resolves buffered records and repeat state before closing', () async {
      final time = ManualTimeSource();
      final events = <String>[];
      final inner = TestInnerLogger(name: 'app', events: events);
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        )
        ..pause();
      final log = ControlledLogger(inner, controller: controller);

      log
        ..info('same')
        ..info('same');
      await log.close();

      expect(events, ['log:same', 'log:same', 'close']);
      expect(inner.records, hasLength(2));
      expect(repeatFacts(inner.records.last)['suppressed'], 1);
      expect(inner.closeCalls, 1);
      expect(controller.paused, isTrue);
    });

    test(
      'flush resolves only its own pipeline family when a controller is shared',
      () async {
        final time = ManualTimeSource();
        final firstEvents = <String>[];
        final secondEvents = <String>[];
        final firstInner = TestInnerLogger(name: 'first', events: firstEvents);
        final secondInner = TestInnerLogger(
          name: 'second',
          events: secondEvents,
        );
        final controller = RuntimeController(timeSource: time)
          ..repeatPolicy = const RepeatCoalescingPolicy(
            window: Duration(seconds: 10),
            passThrough: 1,
          );
        final first = ControlledLogger(firstInner, controller: controller);
        final second = ControlledLogger(secondInner, controller: controller);

        first
          ..info('same')
          ..info('same');
        second
          ..info('same')
          ..info('same');
        expect(controller.counters.coalesced, 2);

        await first.flush();

        expect(firstEvents, ['log:same', 'log:same', 'flush']);
        expect(secondEvents, ['log:same']);
        expect(secondInner.records, hasLength(1));

        time.advance(const Duration(seconds: 10));
        expect(secondEvents, ['log:same', 'log:same']);
        expect(secondInner.records, hasLength(2));
        expect(repeatFacts(secondInner.records.last)['suppressed'], 1);
      },
    );

    test(
      'closing one composition leaves independent pipeline bursts pending',
      () async {
        final time = ManualTimeSource();
        final firstEvents = <String>[];
        final secondEvents = <String>[];
        final firstInner = TestInnerLogger(name: 'first', events: firstEvents);
        final secondInner = TestInnerLogger(
          name: 'second',
          events: secondEvents,
        );
        final controller = RuntimeController(timeSource: time)
          ..repeatPolicy = const RepeatCoalescingPolicy(
            window: Duration(seconds: 10),
            passThrough: 1,
          );
        final first = ControlledLogger(firstInner, controller: controller);
        final second = ControlledLogger(secondInner, controller: controller);

        first
          ..info('same')
          ..info('same');
        second
          ..info('same')
          ..info('same');

        await first.close();

        expect(firstEvents, ['log:same', 'log:same', 'close']);
        expect(secondEvents, ['log:same']);
        time.advance(const Duration(seconds: 10));
        expect(secondEvents, ['log:same', 'log:same']);
        expect(repeatFacts(secondInner.records.last)['suppressed'], 1);
      },
    );
  });

  group('pause and replay with repeat coalescing', () {
    test(
      'buffers a summary that expires while paused and replays it on resume',
      () {
        final time = ManualTimeSource();
        final records = <Record>[];
        final replayed = <Record>[];
        final controller = RuntimeController(timeSource: time)
          ..repeatPolicy = const RepeatCoalescingPolicy(
            window: Duration(seconds: 10),
            passThrough: 1,
          )
          ..onReplayed = replayed.add;
        final log = ControlledLogger(
          CallbackLogger(records.add, name: 'app'),
          controller: controller,
        );

        log
          ..warning('same')
          ..warning('same');
        controller.pause();
        time.advance(const Duration(seconds: 10));

        expect(records.map((record) => record.message), ['same']);
        expect(controller.paused, isTrue);
        expect(controller.counters.replayed, 0);

        controller.resume();

        expect(records.map((record) => record.message), ['same', 'same']);
        expect(repeatFacts(records.last)['suppressed'], 1);
        expect(controller.counters.replayed, 1);
        expect(replayed, hasLength(1));
        expect(replayed.single.message, 'same');
        expect(repeatFacts(replayed.single)['suppressed'], 1);
      },
    );

    test('filters a buffered paused summary at replay time', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final filtered = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        )
        ..onFiltered = filtered.add;
      final log = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );

      log.warning('same');
      log.warning('same');
      controller.pause();
      time.advance(const Duration(seconds: 10));
      controller.minimumLevel = Level.fatal;
      controller.resume();

      expect(records.map((record) => record.message), ['same']);
      expect(filtered, hasLength(1));
      expect(repeatFacts(filtered.single)['suppressed'], 1);
      expect(controller.counters.filtered, 1);
      expect(controller.counters.replayed, 0);
    });

    test('replays buffered matching events through repeat decisions at resume time', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        )
        ..pause();
      final log = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );

      log
        ..info('same')
        ..info('same');
      time.advance(const Duration(seconds: 5));
      controller.resume();

      expect(records.map((record) => record.message), ['same']);
      expect(controller.counters.replayed, 1);
      expect(controller.counters.coalesced, 1);

      time.advance(const Duration(seconds: 9));
      expect(records, hasLength(1));
      time.advance(const Duration(seconds: 1));
      expect(records, hasLength(2));
      expect(repeatFacts(records.last)['suppressed'], 1);
    });

    test('lets a burst expire while paused so replay starts a fresh burst', () {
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

      log.info('same');
      controller.pause();
      log.info('same');
      time.advance(const Duration(seconds: 10));
      controller.resume();

      expect(records.map((record) => record.message), ['same', 'same']);
      expect(controller.counters.coalesced, 0);
      expect(controller.counters.replayed, 1);

      time.advance(const Duration(seconds: 10));
      expect(records, hasLength(2));
    });

    test('counts a buffered summary toward replay capacity and overflow', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final dropped = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        )
        ..onReplayDropped = dropped.add;
      final log = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
        replayCapacity: 1,
      );

      log.warning('same');
      log.warning('same');
      controller.pause();
      log.info('held');
      time.advance(const Duration(seconds: 10));

      expect(controller.counters.replayDropped, 1);
      expect(dropped.single.message, 'held');

      controller.resume();
      expect(records.map((record) => record.message), ['same', 'same']);
      expect(repeatFacts(records.last)['suppressed'], 1);
    });
  });

  group('withAttrs and shared controller ownership', () {
    test('withAttrs shares burst state and includes tracked persistent attrs in identity', () {
      final time = ManualTimeSource();
      final events = <String>[];
      final inner = TestInnerLogger(name: 'app', events: events);
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        );
      final base = ControlledLogger(inner, controller: controller);
      final derived = base.withAttrs({'service': 'billing'});

      base.info('same', attrs: {'request': 1});
      base.info('same', attrs: {'request': 1});
      derived.info('same', attrs: {'request': 1});
      derived.info('same', attrs: {'request': 1});

      // Shared burst state: the derived event's different effective attrs end
      // the base burst and emit its summary before the derived event lands.
      expect(inner.records, hasLength(3));
      expect(inner.records[0].attrs, {'request': 1});
      expect(inner.records[1].attrs['request'], 1);
      expect(inner.records[1].attrs['service'], isNull);
      expect(repeatFacts(inner.records[1])['suppressed'], 1);
      expect(inner.records[2].attrs, {'service': 'billing', 'request': 1});
      expect(controller.counters.coalesced, 2);

      time.advance(const Duration(seconds: 10));
      expect(inner.records, hasLength(4));
      final derivedSummary = inner.records.last;
      expect(derivedSummary.attrs['service'], 'billing');
      expect(derivedSummary.attrs['request'], 1);
      expect(repeatFacts(derivedSummary)['suppressed'], 1);
    });

    test(
      'merges nested withAttrs chains into effective identity and summaries',
      () {
        final time = ManualTimeSource();
        final records = <Record>[];
        final controller = RuntimeController(timeSource: time)
          ..repeatPolicy = const RepeatCoalescingPolicy(
            window: Duration(seconds: 5),
            passThrough: 1,
          );
        final log = ControlledLogger(
          CallbackLogger(records.add, name: 'app'),
          controller: controller,
        );
        final derived = log
            .withAttrs({
              'service': 'billing',
              'nested': {'a': 1},
            })
            .withAttrs({
              'nested': {'b': 2},
            });

        derived.info('same');
        derived.info('same');
        time.advance(const Duration(seconds: 5));

        expect(records, hasLength(2));
        final summary = records.last;
        expect(summary.attrs['service'], 'billing');
        expect(summary.attrs['nested'], {'a': 1, 'b': 2});
        expect(repeatFacts(summary)['suppressed'], 1);
      },
    );

    test('documents hidden inner persistent attrs as a residual identity limitation', () {
      final time = ManualTimeSource();
      final seenAttrs = <Map<String, Object?>>[];
      final inner = TestInnerLogger(
        name: 'app',
        persistentAttrs: {'hidden': 'inner'},
      );
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = RepeatCoalescingPolicy(
          window: const Duration(seconds: 10),
          passThrough: 1,
          key: (record) {
            seenAttrs.add(record.attrs);
            return null;
          },
        );
      final log = ControlledLogger(inner, controller: controller);

      log.info('same', attrs: {'call': 1});
      log.info('same', attrs: {'call': 1});
      time.advance(const Duration(seconds: 10));

      expect(seenAttrs.first, {'call': 1});
      expect(inner.records.first.attrs, {'hidden': 'inner', 'call': 1});
      expect(controller.counters.coalesced, 1);
      final summary = inner.records.last;
      expect(summary.attrs['hidden'], 'inner');
      expect(summary.attrs['call'], 1);
      expect(repeatFacts(summary)['suppressed'], 1);
    });

    test(
      'separate compositions sharing one controller keep independent bursts',
      () {
        final time = ManualTimeSource();
        final firstRecords = <Record>[];
        final secondRecords = <Record>[];
        final controller = RuntimeController(timeSource: time)
          ..repeatPolicy = const RepeatCoalescingPolicy(
            window: Duration(seconds: 10),
            passThrough: 1,
          );
        final first = ControlledLogger(
          CallbackLogger(firstRecords.add, name: 'first'),
          controller: controller,
        );
        final second = ControlledLogger(
          CallbackLogger(secondRecords.add, name: 'second'),
          controller: controller,
        );

        first
          ..info('same')
          ..info('same');
        second
          ..info('same')
          ..info('same');
        expect(firstRecords, hasLength(1));
        expect(secondRecords, hasLength(1));
        expect(controller.counters.coalesced, 2);

        time.advance(const Duration(seconds: 10));
        expect(firstRecords, hasLength(2));
        expect(secondRecords, hasLength(2));
        expect(firstRecords.last.name, 'first');
        expect(secondRecords.last.name, 'second');
        expect(repeatFacts(firstRecords.last)['suppressed'], 1);
        expect(repeatFacts(secondRecords.last)['suppressed'], 1);
      },
    );
  });

  group('deterministic ordering', () {
    test(
      'orders summaries, distinct events, and expiry with ManualTimeSource',
      () {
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

        log.info('alpha');
        log.info('alpha');
        log.info('beta');
        time.advance(const Duration(seconds: 6));
        log.info('beta');
        time.advance(const Duration(seconds: 9));
        expect(records.map((record) => record.message), [
          'alpha',
          'alpha',
          'beta',
        ]);
        time.advance(const Duration(seconds: 1));

        expect(records.map((record) => record.message), [
          'alpha',
          'alpha',
          'beta',
          'beta',
        ]);
        expect(repeatFacts(records[1])['suppressed'], 1);
        expect(repeatFacts(records[3])['suppressed'], 1);
        expect(controller.counters.coalesced, 2);
      },
    );
  });

  group('remaining summary and lifecycle interactions', () {
    test('filters a prior burst summary on the different-event path', () {
      final time = ManualTimeSource();
      final records = <Record>[];
      final filtered = <Record>[];
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        )
        ..onFiltered = filtered.add;
      final log = ControlledLogger(
        CallbackLogger(records.add, name: 'app'),
        controller: controller,
      );

      log.info('alpha');
      log.info('alpha');
      controller.minimumLevel = Level.error;
      log.error('beta');

      expect(records.map((record) => record.message), ['alpha', 'beta']);
      expect(filtered, hasLength(1));
      expect(filtered.single.message, 'alpha');
      expect(filtered.single.level, Level.info);
      expect(repeatFacts(filtered.single)['suppressed'], 1);
      expect(controller.counters.filtered, 1);
      expect(controller.counters.coalesced, 1);
    });

    test('close after flush emits no duplicate summary', () async {
      final time = ManualTimeSource();
      final events = <String>[];
      final inner = TestInnerLogger(name: 'app', events: events);
      final controller = RuntimeController(timeSource: time)
        ..repeatPolicy = const RepeatCoalescingPolicy(
          window: Duration(seconds: 10),
          passThrough: 1,
        );
      final log = ControlledLogger(inner, controller: controller);

      log
        ..info('same')
        ..info('same')
        ..info('same');
      await log.flush();
      await log.close();

      expect(events, ['log:same', 'log:same', 'flush', 'close']);
      expect(inner.records, hasLength(2));
      expect(repeatFacts(inner.records.last)['suppressed'], 2);
    });

    test(
      'flush while paused delivers an already buffered summary once',
      () async {
        final time = ManualTimeSource();
        final events = <String>[];
        final inner = TestInnerLogger(name: 'app', events: events);
        final controller = RuntimeController(timeSource: time)
          ..repeatPolicy = const RepeatCoalescingPolicy(
            window: Duration(seconds: 10),
            passThrough: 1,
          );
        final log = ControlledLogger(inner, controller: controller);

        log.warning('same');
        log.warning('same');
        controller.pause();
        time.advance(const Duration(seconds: 10));
        expect(events, ['log:same']);

        await log.flush();

        expect(events, ['log:same', 'log:same', 'flush']);
        expect(inner.records, hasLength(2));
        expect(repeatFacts(inner.records.last)['suppressed'], 1);
        expect(controller.counters.replayed, 1);
        expect(controller.paused, isTrue);

        controller.resume();
        expect(events, ['log:same', 'log:same', 'flush']);
      },
    );

    test(
      'delivers a derived logger summary through its derived inner logger',
      () {
        final time = ManualTimeSource();
        final events = <String>[];
        final controller = RuntimeController(timeSource: time)
          ..repeatPolicy = const RepeatCoalescingPolicy(
            window: Duration(seconds: 10),
            passThrough: 1,
          );
        final inner = _RoutingInnerLogger(events: events, tag: 'base');
        final base = ControlledLogger(inner, controller: controller);
        final derived = base.withAttrs({'service': 'billing'});

        derived.info('same');
        derived.info('same');
        time.advance(const Duration(seconds: 10));

        expect(events, ['base/derived:log:same', 'base/derived:log:same']);
        expect(controller.counters.coalesced, 1);
      },
    );
  });
}

final class TestInnerLogger extends Logger {
  TestInnerLogger({
    super.name,
    Map<String, Object?> persistentAttrs = const {},
    List<Record>? records,
    this.events,
  }) : _persistentAttrs = mergeAttrs(const {}, persistentAttrs),
       records = records ?? <Record>[];

  final Map<String, Object?> _persistentAttrs;
  final List<Record> records;
  final List<String>? events;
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
    events?.add('log:$message');
    records.add(
      Record(
        time: DateTime.now(),
        level: level,
        message: message,
        attrs: mergeAttrs(_persistentAttrs, attrs),
        name: name,
        error: error,
        stackTrace: stackTrace,
      ),
    );
  }

  @override
  TestInnerLogger withAttrs(Map<String, Object?> attrs) => TestInnerLogger(
    name: name,
    persistentAttrs: mergeAttrs(_persistentAttrs, attrs),
    records: records,
    events: events,
  );

  Future<void> flush() async {
    flushCalls++;
    events?.add('flush');
  }

  Future<void> close() async {
    closeCalls++;
    events?.add('close');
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

final class _RoutingInnerLogger extends Logger {
  _RoutingInnerLogger({
    required this.events,
    required this.tag,
    Map<String, Object?> persistentAttrs = const {},
  }) : _persistentAttrs = mergeAttrs(const {}, persistentAttrs);

  final List<String> events;
  final String tag;
  final Map<String, Object?> _persistentAttrs;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    events.add('$tag:log:$message');
  }

  @override
  _RoutingInnerLogger withAttrs(Map<String, Object?> attrs) =>
      _RoutingInnerLogger(
        events: events,
        tag: '$tag/derived',
        persistentAttrs: mergeAttrs(_persistentAttrs, attrs),
      );
}
