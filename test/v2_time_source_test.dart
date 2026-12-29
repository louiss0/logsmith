import 'dart:async';

import 'package:logsmith/logsmith_core.dart';
import 'package:test/test.dart';

void main() {
  group('ManualTimeSource monotonic time', () {
    test('starts at Duration.zero and advances deterministically', () {
      final source = ManualTimeSource();

      expect(source.monotonicNow(), Duration.zero);

      source.advance(const Duration(milliseconds: 250));
      expect(source.monotonicNow(), const Duration(milliseconds: 250));

      source.advance(const Duration(milliseconds: 750));
      expect(source.monotonicNow(), const Duration(seconds: 1));
    });

    test('rejects negative advancement without moving time', () {
      final source = ManualTimeSource()..advance(const Duration(seconds: 2));

      expect(
        () => source.advance(const Duration(milliseconds: -1)),
        throwsArgumentError,
      );
      expect(source.monotonicNow(), const Duration(seconds: 2));
    });

    test('zero advancement leaves time unchanged and runs nothing extra', () {
      final source = ManualTimeSource();
      final fired = <String>[];
      source.schedule(const Duration(seconds: 1), () => fired.add('later'));

      source.advance(Duration.zero);

      expect(source.monotonicNow(), Duration.zero);
      expect(fired, isEmpty);
    });
  });

  group('ManualTimeSource scheduling', () {
    test('runs a callback only once its delay has elapsed', () {
      final source = ManualTimeSource();
      final fired = <String>[];
      source.schedule(const Duration(milliseconds: 10), () => fired.add('due'));

      source.advance(const Duration(milliseconds: 9));
      expect(fired, isEmpty);
      expect(source.monotonicNow(), const Duration(milliseconds: 9));

      source.advance(const Duration(milliseconds: 1));
      expect(fired, ['due']);
      expect(source.monotonicNow(), const Duration(milliseconds: 10));

      source.advance(const Duration(seconds: 1));
      expect(fired, ['due']);
    });

    test('runs due callbacks in time order and reports due time inside', () {
      final source = ManualTimeSource();
      final log = <String>[];
      void record(String name) {
        log.add('$name@${source.monotonicNow().inMilliseconds}');
      }

      source.schedule(const Duration(milliseconds: 30), () => record('late'));
      source.schedule(const Duration(milliseconds: 10), () => record('early'));
      source.schedule(const Duration(milliseconds: 20), () => record('middle'));

      source.advance(const Duration(milliseconds: 30));

      expect(log, ['early@10', 'middle@20', 'late@30']);
      expect(source.monotonicNow(), const Duration(milliseconds: 30));
    });

    test('breaks due-time ties by scheduling order', () {
      final source = ManualTimeSource();
      final fired = <int>[];
      for (var index = 0; index < 4; index++) {
        source.schedule(
          const Duration(milliseconds: 10),
          () => fired.add(index),
        );
      }

      source.advance(const Duration(milliseconds: 10));

      expect(fired, [0, 1, 2, 3]);
    });

    test('treats zero and negative delays as immediately due', () {
      final source = ManualTimeSource()..advance(const Duration(seconds: 5));
      final fired = <String>[];

      source.schedule(Duration.zero, () => fired.add('zero'));
      source.schedule(const Duration(milliseconds: -3), () => fired.add('neg'));
      expect(fired, isEmpty, reason: 'scheduling never runs callbacks eagerly');

      source.advance(Duration.zero);

      expect(fired, ['zero', 'neg']);
      expect(source.monotonicNow(), const Duration(seconds: 5));
    });

    test('runs callbacks scheduled during advance when they fall due', () {
      final source = ManualTimeSource();
      final log = <String>[];
      void record(String name) {
        log.add('$name@${source.monotonicNow().inMilliseconds}');
      }

      source.schedule(const Duration(milliseconds: 10), () {
        record('outer');
        source.schedule(Duration.zero, () => record('immediate'));
        source.schedule(const Duration(milliseconds: 5), () => record('inner'));
        source.schedule(
          const Duration(milliseconds: 50),
          () => record('beyond'),
        );
      });
      source.schedule(const Duration(milliseconds: 20), () => record('later'));

      source.advance(const Duration(milliseconds: 20));

      expect(log, ['outer@10', 'immediate@10', 'inner@15', 'later@20']);
      expect(source.monotonicNow(), const Duration(milliseconds: 20));

      source.advance(const Duration(milliseconds: 50));
      expect(log, [
        'outer@10',
        'immediate@10',
        'inner@15',
        'later@20',
        'beyond@60',
      ]);
    });

    test('keeps callbacks scheduled beyond the target for later advances', () {
      final source = ManualTimeSource();
      final fired = <String>[];
      source.schedule(const Duration(milliseconds: 10), () {
        fired.add('first');
        source.schedule(
          const Duration(milliseconds: 10),
          () => fired.add('second'),
        );
      });

      source.advance(const Duration(milliseconds: 10));
      expect(fired, ['first']);
      expect(source.monotonicNow(), const Duration(milliseconds: 10));

      source.advance(const Duration(milliseconds: 10));
      expect(fired, ['first', 'second']);
      expect(source.monotonicNow(), const Duration(milliseconds: 20));
    });

    test('runs pending callbacks across repeated incremental advances', () {
      final source = ManualTimeSource();
      final fired = <int>[];
      source.schedule(const Duration(milliseconds: 5), () => fired.add(5));
      source.schedule(const Duration(milliseconds: 10), () => fired.add(10));
      source.schedule(const Duration(milliseconds: 15), () => fired.add(15));

      source.advance(const Duration(milliseconds: 7));
      expect(fired, [5]);
      expect(source.monotonicNow(), const Duration(milliseconds: 7));

      source.advance(const Duration(milliseconds: 3));
      expect(fired, [5, 10]);
      expect(source.monotonicNow(), const Duration(milliseconds: 10));

      source.advance(const Duration(milliseconds: 100));
      expect(fired, [5, 10, 15]);
      expect(source.monotonicNow(), const Duration(milliseconds: 110));
    });
  });

  group('ManualTimeSource cancellation', () {
    test('cancelling a pending callback prevents it from running', () {
      final source = ManualTimeSource();
      final fired = <String>[];
      final pending = source.schedule(
        const Duration(milliseconds: 10),
        () => fired.add('cancelled'),
      );
      source.schedule(
        const Duration(milliseconds: 10),
        () => fired.add('kept'),
      );

      pending.cancel();
      source.advance(const Duration(milliseconds: 20));

      expect(fired, ['kept']);
    });

    test('cancel is idempotent and harmless after the callback ran', () {
      final source = ManualTimeSource();
      var runs = 0;
      final handle = source.schedule(const Duration(milliseconds: 5), () {
        runs++;
      });

      handle.cancel();
      handle.cancel();
      source.advance(const Duration(milliseconds: 10));
      handle.cancel();

      expect(runs, 0);

      var completed = 0;
      final ran = source.schedule(const Duration(milliseconds: 5), () {
        completed++;
      });
      source.advance(const Duration(milliseconds: 5));
      ran.cancel();
      ran.cancel();
      source.advance(const Duration(milliseconds: 5));

      expect(completed, 1);
    });

    test('a callback can cancel another callback due at the same instant', () {
      final source = ManualTimeSource();
      final fired = <String>[];
      late final ScheduledCallback second;
      source.schedule(const Duration(milliseconds: 10), () {
        fired.add('first');
        second.cancel();
      });
      second = source.schedule(
        const Duration(milliseconds: 10),
        () => fired.add('second'),
      );
      source.schedule(
        const Duration(milliseconds: 10),
        () => fired.add('third'),
      );

      source.advance(const Duration(milliseconds: 10));

      expect(fired, ['first', 'third']);
    });

    test('cancelling a zero-delay callback before advancing suppresses it', () {
      final source = ManualTimeSource();
      final fired = <String>[];
      final handle = source.schedule(Duration.zero, () => fired.add('zero'));

      handle.cancel();
      source.advance(Duration.zero);

      expect(fired, isEmpty);
      expect(source.monotonicNow(), Duration.zero);
    });

    test('scheduling after a cancellation works normally', () {
      final source = ManualTimeSource();
      final fired = <String>[];
      final cancelled = source.schedule(
        const Duration(milliseconds: 10),
        () => fired.add('old'),
      );
      cancelled.cancel();

      final replacement = source.schedule(
        const Duration(milliseconds: 5),
        () => fired.add('new'),
      );
      source.advance(const Duration(milliseconds: 10));

      expect(fired, ['new']);

      replacement.cancel();
      source.schedule(const Duration(milliseconds: 5), () => fired.add('next'));
      source.advance(const Duration(milliseconds: 5));

      expect(fired, ['new', 'next']);
    });

    test('supports cancel-and-reschedule for a sliding coalescing window', () {
      final source = ManualTimeSource();
      final bursts = <String>[];
      ScheduledCallback? pending;

      void activity(String event) {
        pending?.cancel();
        pending = source.schedule(
          const Duration(milliseconds: 100),
          () => bursts.add('$event@${source.monotonicNow().inMilliseconds}'),
        );
      }

      activity('first');
      source.advance(const Duration(milliseconds: 60));
      activity('second');
      source.advance(const Duration(milliseconds: 60));
      activity('third');

      source.advance(const Duration(milliseconds: 99));
      expect(bursts, isEmpty);

      source.advance(const Duration(milliseconds: 1));
      expect(bursts, ['third@220']);

      source.advance(const Duration(seconds: 1));
      expect(bursts, ['third@220']);
    });
  });

  group('ManualTimeSource callback failures', () {
    test('runs remaining due callbacks and rethrows the first error', () {
      final source = ManualTimeSource();
      final fired = <String>[];
      source.schedule(const Duration(milliseconds: 10), () {
        fired.add('first');
        throw StateError('boom');
      });
      source.schedule(
        const Duration(milliseconds: 10),
        () => fired.add('second'),
      );
      source.schedule(
        const Duration(milliseconds: 20),
        () => fired.add('third'),
      );

      expect(
        () => source.advance(const Duration(milliseconds: 20)),
        throwsA(
          isA<StateError>().having((error) => error.message, 'message', 'boom'),
        ),
      );

      expect(fired, ['first', 'second', 'third']);
      expect(source.monotonicNow(), const Duration(milliseconds: 20));

      source.advance(const Duration(milliseconds: 10));
      expect(fired, ['first', 'second', 'third']);
      expect(source.monotonicNow(), const Duration(milliseconds: 30));
    });

    test('rejects re-entrant advancement with StateError', () {
      final source = ManualTimeSource();
      final fired = <String>[];
      source.schedule(const Duration(milliseconds: 10), () {
        fired.add('outer');
        source.advance(const Duration(milliseconds: 1));
      });
      source.schedule(
        const Duration(milliseconds: 10),
        () => fired.add('second'),
      );

      expect(
        () => source.advance(const Duration(milliseconds: 10)),
        throwsStateError,
      );

      expect(fired, ['outer', 'second']);
      expect(source.monotonicNow(), const Duration(milliseconds: 10));
    });
  });

  group('SystemTimeSource', () {
    test('reads monotonic elapsed time that never decreases', () async {
      final TimeSource source = SystemTimeSource();
      final start = source.monotonicNow();
      expect(start.isNegative, isFalse);
      expect(start, lessThan(const Duration(seconds: 5)));

      await Future<void>.delayed(const Duration(milliseconds: 5));

      final later = source.monotonicNow();
      expect(later, greaterThanOrEqualTo(start));
      expect(later, greaterThan(const Duration(milliseconds: 0)));
    });

    test('runs a scheduled callback with a platform timer', () async {
      final source = SystemTimeSource();
      final completed = Completer<void>();
      final before = source.monotonicNow();

      source.schedule(const Duration(milliseconds: 10), completed.complete);

      await completed.future.timeout(const Duration(seconds: 5));
      expect(source.monotonicNow(), greaterThanOrEqualTo(before));
    });

    test('treats zero and negative delays as immediately due', () async {
      final source = SystemTimeSource();
      final zero = Completer<void>();
      final negative = Completer<void>();

      source.schedule(Duration.zero, zero.complete);
      source.schedule(const Duration(milliseconds: -50), negative.complete);

      await Future.wait([zero.future, negative.future])
          .timeout(const Duration(seconds: 5));
      expect(zero.isCompleted, isTrue);
      expect(negative.isCompleted, isTrue);
    });

    test('cancelling a pending callback prevents it from running', () async {
      final source = SystemTimeSource();
      var runs = 0;
      final handle = source.schedule(const Duration(milliseconds: 100), () {
        runs++;
      });

      handle.cancel();
      handle.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(runs, 0);
    });
  });
}
