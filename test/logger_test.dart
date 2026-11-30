import 'dart:async';
import 'dart:io';

import 'package:logsmith/logsmith.dart';
import 'package:test/test.dart';

/// A [Handler]-compatible recorder used until the full Handler lands.
/// Uses the shim Handler with a format that emits a stable line into a buffer.
({List<Record> records, Handler handler}) recorder({
  StringSink? sink,
  String Function(Record)? format,
}) {
  final records = <Record>[];
  final buf = sink ?? StringBuffer();
  final handler = Handler(
    format:
        format ??
        (r) {
          records.add(r);
          return '${r.level.name}:${r.name ?? '-'}:${r.message}';
        },
    sink: buf,
  );
  return (records: records, handler: handler);
}

void main() {
  group('Logger construction', () {
    test('named constructors set the kind', () {
      expect(Logger.singleLine().kind, LoggerKind.singleLine);
      expect(Logger.multiline().kind, LoggerKind.multiline);
      expect(Logger.boxed().kind, LoggerKind.boxed);
    });

    test('captureCaller and captureIsolate default to false', () {
      final logger = Logger.singleLine();
      expect(logger.captureCaller, isFalse);
      expect(logger.captureIsolate, isFalse);
    });

    test('name is stored', () {
      final log = Logger.multiline(name: 'billing');
      expect(log.name, 'billing');
    });

    test('a kind/format mismatch fails fast at wiring', () {
      final narrow = Handler(
        format: (r) => r.message,
        kinds: {LoggerKind.singleLine},
      );
      expect(() => Logger.multiline(handlers: [narrow]), throwsArgumentError);
      expect(() => Logger.boxed(handlers: [narrow]), throwsArgumentError);
      // A matching handler wires fine.
      expect(Logger.singleLine(handlers: [narrow]).handlers, [narrow]);
    });
  });

  group('dispatch', () {
    test('level methods produce records with the right level', () {
      final rec = recorder();
      final log = Logger.singleLine(name: 'svc', handlers: [rec.handler]);
      log.trace('t');
      log.debug('d');
      log.info('i');
      log.success('s');
      log.warning('w');
      log.error('e');
      log.fatal('f');
      expect(rec.records.map((r) => r.level), [
        Level.trace,
        Level.debug,
        Level.info,
        Level.success,
        Level.warning,
        Level.error,
        Level.fatal,
      ]);
      expect(rec.records.map((r) => r.message), [
        't',
        'd',
        'i',
        's',
        'w',
        'e',
        'f',
      ]);
      expect(rec.records.every((r) => r.name == 'svc'), isTrue);
      expect(rec.records.every((r) => r.kind == LoggerKind.singleLine), isTrue);
    });

    test('log() accepts attrs, error, and stackTrace', () {
      final rec = recorder();
      final log = Logger.multiline(handlers: [rec.handler]);
      final st = StackTrace.current;
      log.error(
        'charge failed',
        attrs: {'amount': 19.99},
        error: 'oops',
        stackTrace: st,
      );
      final r = rec.records.single;
      expect(r.attrs, {'amount': 19.99});
      expect(r.error, 'oops');
      expect(r.stackTrace, same(st));
    });

    test('log() dispatches custom levels', () {
      final rec = recorder();
      final logger = Logger.singleLine(handlers: [rec.handler]);
      logger.log(const Level.custom(2, 'NOTICE'), 'hey');
      expect(rec.records.single.level, const Level.custom(2, 'NOTICE'));
    });

    test('fans out to multiple handlers', () {
      final a = recorder();
      final b = recorder();
      final log = Logger.singleLine(handlers: [a.handler, b.handler]);
      log.info('hi');
      expect(a.records.single.message, 'hi');
      expect(b.records.single.message, 'hi');
    });

    test('handler format output reaches the sink', () {
      final buf = StringBuffer();
      final log = Logger.singleLine(
        handlers: [
          Handler(format: (r) => '${r.level} ${r.message}', sink: buf),
        ],
      );
      log.info('charged');
      expect(buf.toString(), 'INFO charged\n');
    });

    test('records carry the caller zone', () {
      final rec = recorder();
      final log = Logger.singleLine(handlers: [rec.handler]);
      final z = Zone.current.fork();
      z.run(() => log.info('zoned'));
      expect(rec.records.single.zone, same(z));
    });
  });

  group('withAttrs', () {
    test('persistent attrs merge into every record', () {
      final rec = recorder();
      final log = Logger.singleLine(
        handlers: [rec.handler],
      ).withAttrs({'request_id': 'r1'});
      log.info('a');
      log.info('b', attrs: {'extra': 1});
      expect(rec.records[0].attrs, {'request_id': 'r1'});
      expect(rec.records[1].attrs, {'request_id': 'r1', 'extra': 1});
    });

    test('call-site attrs override persistent attrs', () {
      final rec = recorder();
      final log = Logger.singleLine(
        handlers: [rec.handler],
      ).withAttrs({'k': 'base'});
      log.info('m', attrs: {'k': 'override'});
      expect(rec.records.single.attrs, {'k': 'override'});
    });

    test('withAttrs does not mutate the original logger', () {
      final rec = recorder();
      final base = Logger.singleLine(handlers: [rec.handler]);
      base.withAttrs({'a': 1});
      base.info('m');
      expect(rec.records.single.attrs, isEmpty);
    });

    test('withAttrs snapshots nested collections', () {
      final rec = recorder();
      final nested = {'count': 1};
      final log = Logger.singleLine(
        handlers: [rec.handler],
      ).withAttrs({'nested': nested});

      nested['count'] = 2;
      log.info('m');

      expect(rec.records.single.attrs['nested'], {'count': 1});
      expect(
        () => (rec.records.single.attrs['nested']! as Map)['count'] = 3,
        throwsUnsupportedError,
      );
    });

    test('withAttrs chains and preserves kind/name/captureCaller', () {
      final rec = recorder();
      final log = Logger.boxed(
        name: 'n',
        handlers: [rec.handler],
      ).withAttrs({'a': 1}).withAttrs({'b': 2});
      expect(log.kind, LoggerKind.boxed);
      expect(log.name, 'n');
      log.info('m');
      expect(rec.records.single.attrs, {'a': 1, 'b': 2});
    });
  });

  group('isolate capture', () {
    test('isolate is null unless captureIsolate is enabled', () {
      final rec = recorder();
      Logger.singleLine(handlers: [rec.handler]).info('m');
      expect(rec.records.single.isolate, isNull);
    });

    test('captureIsolate records structured current-isolate identity', () {
      final rec = recorder();
      final log = Logger.singleLine(
        handlers: [rec.handler],
        captureIsolate: true,
      );
      log.info('m');
      final isolate = rec.records.single.isolate;
      expect(isolate, isNotNull);
      expect(isolate!.id, isA<int>());
      expect(isolate.displayName, contains('#'));
    });

    test('withAttrs preserves captureIsolate', () {
      final rec = recorder();
      final log = Logger.singleLine(
        handlers: [rec.handler],
        captureIsolate: true,
      ).withAttrs({'a': 1});
      expect(log.captureIsolate, isTrue);
      log.info('m');
      expect(rec.records.single.isolate, isNotNull);
    });
  });

  group('caller capture', () {
    test('caller is null when captureCaller is false', () {
      final rec = recorder();
      final log = Logger.singleLine(handlers: [rec.handler]);
      log.info('m');
      expect(rec.records.single.caller, isNull);
    });

    test('caller identifies the call site when enabled', () {
      final rec = recorder();
      final log = Logger.singleLine(
        handlers: [rec.handler],
        captureCaller: true,
      );
      log.info('m');
      expect(
        rec.records.single.caller,
        matches(RegExp(r'logger_test\.dart:\d+')),
      );
    });
  });

  group('zone attrs', () {
    test('maps zone keys into record attrs', () {
      final rec = recorder();
      final log = Logger.singleLine(
        handlers: [rec.handler],
        zoneAttrs: {'request_id': #requestId},
      );
      runZoned(() => log.info('m'), zoneValues: {#requestId: 'r-9'});
      expect(rec.records.single.attrs, {'request_id': 'r-9'});
    });

    test('absent zone keys contribute no attr', () {
      final rec = recorder();
      final log = Logger.singleLine(
        handlers: [rec.handler],
        zoneAttrs: {'request_id': #requestId},
      );
      log.info('m');
      expect(rec.records.single.attrs, isEmpty);
    });

    test('call-site attrs override zone attrs', () {
      final rec = recorder();
      final log = Logger.singleLine(
        handlers: [rec.handler],
        zoneAttrs: {'k': #k},
      );
      runZoned(
        () => log.info('m', attrs: {'k': 'call'}),
        zoneValues: {#k: 'zone'},
      );
      expect(rec.records.single.attrs, {'k': 'call'});
    });
  });

  group('StreamPolicy shim', () {
    test('level() routes warning+ to stderr shape', () {
      const policy = StreamPolicy.level();
      // We can't intercept real stderr; assert via a level-routing contract.
      final info = Record(
        time: DateTime.now(),
        level: Level.info,
        message: 'm',
        kind: LoggerKind.singleLine,
      );
      final warn = Record(
        time: DateTime.now(),
        level: Level.warning,
        message: 'm',
        kind: LoggerKind.singleLine,
      );
      expect(policy.resolve(info, primary: stdout), same(stdout));
      expect(policy.resolve(warn, primary: stdout), same(stderr));
    });
  });

  group('global surface', () {
    late Logger saved;

    setUp(() => saved = defaultLogger);
    tearDown(() => defaultLogger = saved);

    test('defaultLogger exists', () {
      expect(defaultLogger, isA<Logger>());
    });

    test('top-level functions delegate to defaultLogger', () {
      final rec = recorder();
      defaultLogger = Logger.singleLine(name: 'g', handlers: [rec.handler]);
      trace('t');
      debug('d');
      info('i');
      success('s');
      warning('w');
      error('e');
      fatal('f');
      expect(rec.records.map((r) => r.level), [
        Level.trace,
        Level.debug,
        Level.info,
        Level.success,
        Level.warning,
        Level.error,
        Level.fatal,
      ]);
    });
  });
}
