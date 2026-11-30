import 'dart:async';

import 'package:logsmith/logsmith.dart';
import 'package:logsmith/src/attr.dart';
import 'package:test/test.dart';

void main() {
  group('Level', () {
    test('has slog-compatible values', () {
      expect(Level.trace.value, -8);
      expect(Level.debug.value, -4);
      expect(Level.info.value, 0);
      expect(Level.success.value, 0);
      expect(Level.warning.value, 4);
      expect(Level.error.value, 8);
      expect(Level.fatal.value, 12);
    });

    test('has names', () {
      expect(Level.trace.name, 'TRACE');
      expect(Level.debug.name, 'DEBUG');
      expect(Level.info.name, 'INFO');
      expect(Level.success.name, 'SUCCESS');
      expect(Level.warning.name, 'WARN');
      expect(Level.error.name, 'ERROR');
      expect(Level.fatal.name, 'FATAL');
    });

    test('success shares info severity but has a distinct identity', () {
      expect(Level.success.value, Level.info.value);
      expect(identical(Level.success, Level.info), isFalse);
      expect(Level.success, isNot(same(Level.info)));
      expect(Level.success == Level.info, isFalse);
    });

    test('compares by int', () {
      expect(Level.trace < Level.debug, isTrue);
      expect(Level.debug < Level.info, isTrue);
      expect(Level.info < Level.warning, isTrue);
      expect(Level.warning < Level.error, isTrue);
      expect(Level.error < Level.fatal, isTrue);
      expect(Level.fatal > Level.error, isTrue);
      expect(Level.info >= Level.success, isTrue);
      expect(Level.info <= Level.success, isTrue);
      expect(Level.warning.compareTo(Level.error), lessThan(0));
    });

    test('custom levels route and filter by int', () {
      const notice = Level.custom(2, 'NOTICE');
      expect(notice.value, 2);
      expect(notice.name, 'NOTICE');
      expect(notice > Level.info, isTrue);
      expect(notice < Level.warning, isTrue);
      expect(notice >= Level.warning, isFalse);
    });
  });

  group('attr normalization', () {
    test('normalizes closed-set scalars to themselves', () {
      final dt = DateTime.utc(2024, 1, 2);
      final uri = Uri.parse('https://x.dev');
      expect(normalizeAttrValue('s'), 's');
      expect(normalizeAttrValue(1.5), 1.5);
      expect(normalizeAttrValue(true), isTrue);
      expect(normalizeAttrValue(null), isNull);
      expect(normalizeAttrValue(dt), same(dt));
      expect(
        normalizeAttrValue(const Duration(seconds: 2)),
        const Duration(seconds: 2),
      );
      expect(normalizeAttrValue(uri), same(uri));
    });

    test('normalizes iterables and maps recursively', () {
      final normalized = normalizeAttrValue({
        'list': [1, 'two', true],
        'nested': {'d': const Duration(milliseconds: 5)},
      });
      expect(normalized, {
        'list': [1, 'two', true],
        'nested': {'d': const Duration(milliseconds: 5)},
      });
    });

    test('rejects values outside the closed set', () {
      expect(() => normalizeAttrValue(Object()), throwsArgumentError);
      expect(() => normalizeAttrValue({'k': Object()}), throwsArgumentError);
    });
  });

  group('Record', () {
    test('is immutable with required fields', () {
      final now = DateTime.utc(2024);
      final r = Record(
        time: now,
        level: Level.info,
        message: 'hello',
        kind: LoggerKind.singleLine,
      );
      expect(r.time, same(now));
      expect(r.level, Level.info);
      expect(r.message, 'hello');
      expect(r.attrs, isEmpty);
      expect(r.name, isNull);
      expect(r.error, isNull);
      expect(r.stackTrace, isNull);
      expect(r.caller, isNull);
      expect(r.zone, same(Zone.current));
      expect(() => r.attrs['x'] = 1, throwsUnsupportedError);
    });

    test('deeply freezes normalized collection attrs', () {
      final r = Record(
        time: DateTime.utc(2024),
        level: Level.info,
        message: 'hello',
        attrs: {
          'tags': ['a', 'b'],
          'ctx': {
            'ids': [1, 2],
          },
        },
        kind: LoggerKind.singleLine,
      );

      final tags = r.attrs['tags']! as List<Object?>;
      final ctx = r.attrs['ctx']! as Map<String, Object?>;
      final ids = ctx['ids']! as List<Object?>;
      expect(() => tags.add('c'), throwsUnsupportedError);
      expect(() => ctx['request_id'] = 'r1', throwsUnsupportedError);
      expect(() => ids.add(3), throwsUnsupportedError);
    });

    test('normalizes attrs and stores optional fields', () {
      final st = StackTrace.current;
      final r = Record(
        time: DateTime.utc(2024),
        level: Level.error,
        message: 'boom',
        attrs: {
          'amount': 19.99,
          'tags': ['a', 'b'],
          'ctx': {'request_id': 'r1'},
        },
        name: 'my.service',
        error: 'oops',
        stackTrace: st,
        kind: LoggerKind.multiline,
        caller: 'main.dart:10',
        isolate: const IsolateIdentity(
          id: 7,
          vmId: 'isolates/7',
          name: 'worker',
        ),
      );
      expect(r.attrs, {
        'amount': 19.99,
        'tags': ['a', 'b'],
        'ctx': {'request_id': 'r1'},
      });
      expect(r.name, 'my.service');
      expect(r.error, 'oops');
      expect(r.stackTrace, same(st));
      expect(r.kind, LoggerKind.multiline);
      expect(r.caller, 'main.dart:10');
      expect(r.isolate?.displayName, 'worker#7');
    });

    test('copyWith can explicitly clear nullable fields', () {
      final st = StackTrace.current;
      final r = Record(
        time: DateTime.utc(2024),
        level: Level.error,
        message: 'boom',
        name: 'svc',
        error: 'oops',
        stackTrace: st,
        caller: 'main.dart:10',
        isolate: const IsolateIdentity(
          id: 7,
          vmId: 'isolates/7',
          name: 'worker',
        ),
        kind: LoggerKind.singleLine,
      );

      final cleared = r.copyWith(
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
      expect(cleared.message, r.message);
    });

    test('captures an explicit zone', () {
      final z = Zone.current.fork();
      final r = Record(
        time: DateTime.utc(2024),
        level: Level.info,
        message: 'm',
        kind: LoggerKind.boxed,
        zone: z,
      );
      expect(r.zone, same(z));
    });
  });

  group('LoggerKind', () {
    test('has the three kinds', () {
      expect(
        LoggerKind.values,
        containsAll([
          LoggerKind.singleLine,
          LoggerKind.multiline,
          LoggerKind.boxed,
        ]),
      );
    });
  });
}
