import 'dart:async';
import 'dart:io';

import 'package:logsmith/logsmith.dart';
import 'package:test/test.dart';

/// A fake [StringSink] capturing everything written to it.
class FakeSink implements StringSink {
  final StringBuffer _buffer = StringBuffer();
  Object? errorToThrow;

  String get output => _buffer.toString();
  List<String> get lines =>
      output.split('\n').where((l) => l.isNotEmpty).toList();

  @override
  void write(Object? obj) {
    final e = errorToThrow;
    if (e != null) throw e;
    _buffer.write(obj);
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {
    var first = true;
    for (final o in objects) {
      if (!first) write(separator);
      write(o);
      first = false;
    }
  }

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));

  @override
  void writeln([Object? obj = '']) {
    write(obj);
    write('\n');
  }
}

Record rec(Level level, {String message = 'msg'}) => Record(
  time: DateTime.utc(2026, 1, 1),
  level: level,
  message: message,
  kind: LoggerKind.singleLine,
  zone: Zone.current,
);

String fmt(Record r) => '${r.level.name}: ${r.message}';

Handler handlerTo(StringSink sink) =>
    Handler(format: fmt, policy: StreamPolicy.always(sink), sink: sink);

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('logsmith_sinks_test');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  String p(String name) => '${dir.path}${Platform.pathSeparator}$name';

  group('FileSink', () {
    test('writes formatted records to the file', () async {
      final sink = FileSink(p('app.log'));
      final h = handlerTo(sink);
      h.handle(rec(Level.info, message: 'hello'));
      h.handle(rec(Level.warning, message: 'careful'));
      await sink.close();

      expect(
        await File(p('app.log')).readAsString(),
        'INFO: hello\nWARN: careful\n',
      );
    });

    test('append: true appends to an existing file', () async {
      await File(p('app.log')).writeAsString('pre-existing\n');
      final sink = FileSink(p('app.log'));
      handlerTo(sink).handle(rec(Level.info, message: 'more'));
      await sink.close();

      expect(
        await File(p('app.log')).readAsString(),
        'pre-existing\nINFO: more\n',
      );
    });

    test('append: false truncates the file', () async {
      await File(p('app.log')).writeAsString('stale\n');
      final sink = FileSink(p('app.log'), append: false);
      handlerTo(sink).handle(rec(Level.info, message: 'fresh'));
      await sink.close();

      expect(await File(p('app.log')).readAsString(), 'INFO: fresh\n');
    });

    test('flushes buffered output on an error-level record', () async {
      final sink = FileSink(p('app.log'));
      final h = handlerTo(sink);
      h.handle(rec(Level.info, message: 'buffered'));
      h.handle(rec(Level.error, message: 'flusher'));

      // The error record triggers an async flush; let the event loop
      // finish pending I/O, then read while the sink is still open.
      await pumpEventQueue();
      await sink.flush();

      final content = await File(p('app.log')).readAsString();
      expect(content, contains('ERROR: flusher'));
      await sink.close();
    });

    test('honours a custom flushOn threshold', () async {
      final sink = FileSink(p('app.log'), flushOn: Level.trace);
      handlerTo(sink).handle(rec(Level.trace, message: 'low'));
      await pumpEventQueue();
      await sink.flush();

      expect(await File(p('app.log')).readAsString(), contains('TRACE: low'));
      await sink.close();
    });

    test('errors never throw; onSinkError observes failures', () async {
      final errors = <Object>[];
      final sink = FileSink(
        p(
          'no${Platform.pathSeparator}such${Platform.pathSeparator}dir${Platform.pathSeparator}x.log',
        ),
        onSinkError: (e, st) => errors.add(e),
      );
      handlerTo(sink).handle(rec(Level.info, message: 'lost'));
      await expectLater(sink.flush(), completes);
      await expectLater(sink.close(), completes);
      expect(errors, isNotEmpty);
    });
  });

  test('closeSink unwraps AnsiSink and closes the wrapped file sink', () async {
    final file = FileSink(p('wrapped.log'));
    final ansi = AnsiSink(file, policy: const ColorPolicy(forceColor: false));
    final h = handlerTo(ansi);

    h.handle(rec(Level.info, message: 'before close'));
    await closeSink(ansi);
    h.handle(rec(Level.info, message: 'after close'));
    await file
        .close(); // Usually a no-op; guarantees cleanup if closeSink fails.

    final content = await File(p('wrapped.log')).readAsString();
    expect(content, contains('before close'));
    expect(content, isNot(contains('after close')));
  });

  group('RotatingFileSink', () {
    Handler wire(RotatingFileSink sink) => handlerTo(sink);

    test('writes to the active file without rotation under the cap', () async {
      final sink = RotatingFileSink(p('app.log'), maxBytes: 1024);
      wire(sink).handle(rec(Level.info, message: 'one'));
      sink.close();

      expect(await File(p('app.log')).readAsString(), 'INFO: one\n');
      expect(File(p('app.1.log')).existsSync(), isFalse);
    });

    test(
      'rotates app.log to app.1.log when a write exceeds maxBytes',
      () async {
        final sink = RotatingFileSink(p('app.log'), maxBytes: 20);
        final h = wire(sink);
        h.handle(rec(Level.info, message: 'first')); // 12 bytes
        h.handle(rec(Level.info, message: 'second')); // would exceed → rotate
        sink.close();

        expect(File(p('app.log')).existsSync(), isTrue);
        expect(File(p('app.1.log')).existsSync(), isTrue);
        expect(await File(p('app.1.log')).readAsString(), contains('first'));
        expect(await File(p('app.log')).readAsString(), contains('second'));
      },
    );

    test('shifts backups: newest rotation becomes app.1.log', () async {
      final sink = RotatingFileSink(p('app.log'), maxBytes: 12);
      final h = wire(sink);
      h.handle(rec(Level.info, message: 'aaaa')); // 10+1 = 11
      h.handle(rec(Level.info, message: 'bbbb')); // rotate
      h.handle(rec(Level.info, message: 'cccc')); // rotate
      sink.close();

      expect(await File(p('app.2.log')).readAsString(), contains('aaaa'));
      expect(await File(p('app.1.log')).readAsString(), contains('bbbb'));
      expect(await File(p('app.log')).readAsString(), contains('cccc'));
    });

    test('retains at most maxFiles backups', () async {
      final sink = RotatingFileSink(p('app.log'), maxBytes: 12, maxFiles: 2);
      final h = wire(sink);
      for (var i = 0; i < 6; i++) {
        h.handle(rec(Level.info, message: 'line$i'));
      }
      sink.close();

      expect(File(p('app.log')).existsSync(), isTrue);
      expect(File(p('app.1.log')).existsSync(), isTrue);
      expect(File(p('app.2.log')).existsSync(), isTrue);
      expect(File(p('app.3.log')).existsSync(), isFalse);
      // Oldest rotated-out lines are gone.
      final surviving =
          await File(p('app.1.log')).readAsString() +
          await File(p('app.2.log')).readAsString();
      expect(surviving, isNot(contains('line0')));
    });

    test('handles extensionless paths', () async {
      final sink = RotatingFileSink(p('applog'), maxBytes: 12);
      final h = wire(sink);
      h.handle(rec(Level.info, message: 'aaaa'));
      h.handle(rec(Level.info, message: 'bbbb'));
      sink.close();

      expect(File(p('applog.1')).existsSync(), isTrue);
    });

    test('rejects non-positive maxBytes / maxFiles', () {
      expect(
        () => RotatingFileSink(p('x.log'), maxBytes: 0),
        throwsArgumentError,
      );
      expect(
        () => RotatingFileSink(p('x.log'), maxBytes: 1, maxFiles: 0),
        throwsArgumentError,
      );
    });
  });

  group('AsyncHandler', () {
    test(
      'delivers queued records to the inner handler off the call path',
      () async {
        final out = FakeSink();
        final async = AsyncHandler(handlerTo(out));
        async.handle(rec(Level.info, message: 'a'));
        expect(out.output, isEmpty); // not yet drained
        await async.flush();
        expect(out.lines, ['INFO: a']);
        await async.close();
      },
    );

    test(
      'drops the oldest record when the queue is full and reports it',
      () async {
        final out = FakeSink();
        final errors = <Object>[];
        final async = AsyncHandler(
          handlerTo(out),
          capacity: 2,
          onSinkError: (e, st) => errors.add(e),
        );
        // Enqueue 4 without yielding — the two oldest are dropped.
        for (var i = 0; i < 4; i++) {
          async.handle(rec(Level.info, message: 'm$i'));
        }
        await async.flush();

        expect(out.lines, ['INFO: m2', 'INFO: m3']);
        expect(errors, hasLength(2));
        expect(errors.every((e) => e is StateError), isTrue);
        await async.close();
      },
    );

    test('a fatal record drains the queue synchronously', () {
      final out = FakeSink();
      final async = AsyncHandler(handlerTo(out));
      async.handle(rec(Level.info, message: 'queued'));
      async.handle(rec(Level.fatal, message: 'dying'));
      // Synchronous drain — no flush() needed.
      expect(out.lines, ['INFO: queued', 'FATAL: dying']);
    });

    test(
      'close() drains remaining records and rejects later enqueues',
      () async {
        final out = FakeSink();
        final errors = <Object>[];
        final async = AsyncHandler(
          handlerTo(out),
          onSinkError: (e, st) => errors.add(e),
        );
        async.handle(rec(Level.info, message: 'last'));
        await async.close();
        expect(out.lines, ['INFO: last']);

        async.handle(rec(Level.info, message: 'after-close'));
        expect(out.lines, ['INFO: last']);
        expect(errors, isNotEmpty);
      },
    );

    test('rejects a non-positive capacity', () {
      expect(
        () => AsyncHandler(handlerTo(FakeSink()), capacity: 0),
        throwsArgumentError,
      );
    });

    test('kind mismatch still fails fast via the inner handler kinds', () {
      final async = AsyncHandler(
        Handler(
          format: fmt,
          kinds: {LoggerKind.multiline},
          sink: FakeSink(),
          policy: StreamPolicy.always(FakeSink()),
        ),
      );
      expect(() => async.handle(rec(Level.info)), throwsArgumentError);
    });

    test('plugs into Logger via .handler', () async {
      final out = FakeSink();
      final async = AsyncHandler(handlerTo(out));
      final log = Logger.singleLine(name: 'svc', handlers: [async.handler]);

      log.info('from logger');
      await async.flush();
      expect(out.lines, ['INFO: from logger']);
      await async.close();
    });

    test('close() drains the queue and flushes/closes inner sinks', () async {
      final file = FileSink(p('async.log'));
      final async = AsyncHandler(
        Handler(format: fmt, policy: StreamPolicy.always(file), sink: file),
      );
      async.handle(rec(Level.info, message: 'buffered'));
      await async.close();
      // The buffered FileSink must be flushed on shutdown, not lose the
      // still-queued write (spec §5).
      expect(File(p('async.log')).readAsStringSync(), 'INFO: buffered\n');
    });

    test('inner sink errors surface through hooks, never throw', () async {
      final errors = <Object>[];
      final async = AsyncHandler(
        Handler(
          format: fmt,
          policy: StreamPolicy.always(
            FakeSink()..errorToThrow = StateError('inner boom'),
          ),
          onSinkError: (e, st) => errors.add(e),
        ),
      );
      async.handle(rec(Level.info));
      await expectLater(async.flush(), completes);
      expect(errors, isNotEmpty);
      await async.close();
    });
  });
}
