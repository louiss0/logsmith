import 'dart:async';
import 'dart:io';

import 'package:logsmith/logsmith.dart';
import 'package:test/test.dart';

/// A fake [StringSink] capturing everything written to it.
class FakeSink implements StringSink {
  final StringBuffer _buffer = StringBuffer();
  final List<Object> errors = [];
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

class TerminalFakeSink extends FakeSink implements TerminalCapabilities {
  TerminalFakeSink({this.isTerminal = true, this.supportsAnsiEscapes = true});

  @override
  final bool isTerminal;

  @override
  final bool supportsAnsiEscapes;
}

class RecordAwareFakeSink extends FakeSink implements RecordAwareSink {
  final List<Record> writtenRecords = [];

  @override
  void afterWrite(Record record) => writtenRecords.add(record);
}

Record rec(
  Level level, {
  String message = 'msg',
  LoggerKind kind = LoggerKind.singleLine,
}) => Record(
  time: DateTime.utc(2026, 1, 1),
  level: level,
  message: message,
  kind: kind,
  zone: Zone.current,
);

String fmt(Record r) => '${r.level.name}: ${r.message}';

void main() {
  group('Handler', () {
    test('writes formatted record plus newline to the default-routed sink', () {
      final out = FakeSink();
      final err = FakeSink();
      final h = Handler(
        format: fmt,
        policy: StreamPolicy.level(errorSink: err),
        sink: out,
      );

      h.handle(rec(Level.info, message: 'hello'));

      expect(out.output, 'INFO: hello\n');
      expect(err.output, isEmpty);
    });

    test('applies per-target color policy while formatting', () {
      final terminal = TerminalFakeSink();
      final plain = FakeSink();
      final h = Handler(
        format: (r) => const Style(fg: Color.ansi(1)).apply('colored'),
        policy: StreamPolicy.custom(
          (r) => r.level == Level.info ? terminal : plain,
        ),
        sink: plain,
        colorEnvironment: const {},
      );

      h.handle(rec(Level.info));
      h.handle(rec(Level.error));

      expect(terminal.output, '\x1b[31mcolored\x1b[0m\n');
      expect(plain.output, 'colored\n');
    });

    test('AnsiSink policy remains authoritative for its target', () {
      final buffer = StringBuffer();
      final ansi = AnsiSink(
        buffer,
        policy: const ColorPolicy(forceColor: true),
      );
      final h = Handler(
        format: (r) => const Style(fg: Color.ansi(1)).apply('colored'),
        sink: ansi,
        colorEnvironment: const {},
      );

      h.handle(rec(Level.info));

      expect(buffer.toString(), '\x1b[31mcolored\x1b[0m\n');
    });

    test(
      'AnsiSink forwards record-aware notifications to its wrapped sink',
      () {
        final aware = RecordAwareFakeSink();
        final ansi = AnsiSink(
          aware,
          policy: const ColorPolicy(forceColor: false),
        );
        final h = Handler(
          format: fmt,
          policy: StreamPolicy.always(ansi),
          sink: ansi,
          colorEnvironment: const {},
        );

        h.handle(rec(Level.error, message: 'flush me'));

        expect(aware.writtenRecords, hasLength(1));
        expect(aware.writtenRecords.single.message, 'flush me');
      },
    );

    test('machine consumer detection applies even to terminal targets', () {
      final terminal = TerminalFakeSink();
      final h = Handler(
        format: (r) => const Style(fg: Color.ansi(1)).apply('colored'),
        sink: terminal,
        colorEnvironment: const {'MY_AGENT': '1'},
        machineConsumerEnvironmentKeys: const ['MY_AGENT'],
      );

      h.handle(rec(Level.info));

      expect(terminal.output, 'colored\n');
    });

    test('defaults sink to stdout', () {
      final h = Handler(format: fmt);
      expect(h.sink, same(stdout));
    });

    test('defaults kinds to all LoggerKind values', () {
      final h = Handler(format: fmt);
      expect(h.kinds, containsAll(LoggerKind.values));
    });

    test('rejects an empty kinds set at wiring', () {
      expect(() => Handler(format: fmt, kinds: {}), throwsArgumentError);
    });

    test('kind mismatch fails fast when handling', () {
      final h = Handler(
        format: fmt,
        kinds: {LoggerKind.singleLine},
        sink: FakeSink(),
      );
      expect(
        () => h.handle(rec(Level.info, kind: LoggerKind.multiline)),
        throwsArgumentError,
      );
    });

    test('supports() reports declared kinds', () {
      final h = Handler(format: fmt, kinds: {LoggerKind.boxed});
      expect(h.supports(LoggerKind.boxed), isTrue);
      expect(h.supports(LoggerKind.singleLine), isFalse);
    });

    test('sink error invokes onSinkError and does not throw', () {
      final out = FakeSink()..errorToThrow = StateError('boom');
      Object? seen;
      final h = Handler(
        format: fmt,
        sink: out,
        onSinkError: (e, st) => seen = e,
      );
      expect(() => h.handle(rec(Level.info)), returnsNormally);
      expect(seen, isA<StateError>());
    });

    test('sink error without hook writes fallback line to stderr', () {
      final out = FakeSink()..errorToThrow = StateError('boom');
      final h = Handler(format: fmt, sink: out);
      // stderr fallback should not throw either.
      expect(() => h.handle(rec(Level.info)), returnsNormally);
    });

    test('a throwing onSinkError hook does not escape into app code', () {
      final out = FakeSink()..errorToThrow = StateError('sink boom');
      final h = Handler(
        format: fmt,
        sink: out,
        onSinkError: (e, st) => throw StateError('hook boom'),
      );

      expect(() => h.handle(rec(Level.info)), returnsNormally);
    });

    test('zoneAttrs maps record.zone keys into attrs before formatting', () {
      final out = FakeSink();
      final h = Handler(
        format: (r) => '${r.attrs['request_id']}|${r.message}',
        sink: out,
        zoneAttrs: {'request_id': #requestId},
      );
      runZoned(
        () => h.handle(rec(Level.info, message: 'zoned')),
        zoneValues: {#requestId: 'r-9'},
      );
      expect(out.output, 'r-9|zoned\n');
    });

    test(
      'record attrs win over handler zoneAttrs; absent keys add nothing',
      () {
        final out = FakeSink();
        final h = Handler(
          format: (r) => '${r.attrs}',
          sink: out,
          zoneAttrs: {'k': #k, 'absent': #absent},
        );
        runZoned(
          () => h.handle(
            Record(
              time: DateTime.utc(2026, 1, 1),
              level: Level.info,
              message: 'm',
              attrs: {'k': 'record'},
              kind: LoggerKind.singleLine,
            ),
          ),
          zoneValues: {#k: 'zone'},
        );
        expect(out.output, '{k: record}\n');
      },
    );

    test('one record resolves to exactly one sink', () {
      final out = FakeSink();
      final err = FakeSink();
      final h = Handler(
        format: fmt,
        policy: StreamPolicy.level(errorSink: err),
        sink: out,
      );
      h.handle(rec(Level.error));
      expect(out.output, isEmpty);
      expect(err.output, 'ERROR: msg\n');
    });
  });

  group('StreamPolicy.level', () {
    test('is const with warning threshold by default', () {
      const p = StreamPolicy.level();
      expect(p.threshold, same(Level.warning));
    });

    test('routes below threshold to primary, at/above to error sink', () {
      final out = FakeSink();
      final err = FakeSink();
      final h = Handler(
        format: fmt,
        policy: StreamPolicy.level(errorSink: err),
        sink: out,
      );
      for (final l in [
        Level.trace,
        Level.debug,
        Level.info,
        Level.success,
        Level.warning,
        Level.error,
        Level.fatal,
      ]) {
        h.handle(rec(l));
      }
      expect(out.lines, [
        'TRACE: msg',
        'DEBUG: msg',
        'INFO: msg',
        'SUCCESS: msg',
      ]);
      expect(err.lines, ['WARN: msg', 'ERROR: msg', 'FATAL: msg']);
    });

    test('custom threshold and custom levels compare by int', () {
      final out = FakeSink();
      final err = FakeSink();
      const notice = Level.custom(2, 'NOTICE');
      final h = Handler(
        format: fmt,
        policy: StreamPolicy.level(threshold: notice, errorSink: err),
        sink: out,
      );
      h.handle(rec(Level.info)); // 0 < 2 → primary
      h.handle(rec(notice)); // 2 >= 2 → error
      h.handle(rec(Level.debug)); // -4 < 2 → primary
      expect(out.lines, ['INFO: msg', 'DEBUG: msg']);
      expect(err.lines, ['NOTICE: msg']);
    });
  });

  group('StreamPolicy.always', () {
    test('routes everything to the one sink', () {
      final target = FakeSink();
      final primary = FakeSink();
      final h = Handler(
        format: fmt,
        policy: StreamPolicy.always(target),
        sink: primary,
      );
      h.handle(rec(Level.trace));
      h.handle(rec(Level.fatal));
      expect(target.lines, ['TRACE: msg', 'FATAL: msg']);
      expect(primary.output, isEmpty);
    });
  });

  group('StreamPolicy.byLevel', () {
    test('mapped levels go to their sink; unmapped fall back to threshold', () {
      final file = FakeSink();
      final out = FakeSink();
      final err = FakeSink();
      final h = Handler(
        format: fmt,
        policy: StreamPolicy.byLevel({Level.fatal: file}, errorSink: err),
        sink: out,
      );
      h.handle(rec(Level.fatal)); // mapped → file
      h.handle(rec(Level.error)); // unmapped, ≥ warning → err
      h.handle(rec(Level.info)); // unmapped, < warning → out
      expect(file.lines, ['FATAL: msg']);
      expect(err.lines, ['ERROR: msg']);
      expect(out.lines, ['INFO: msg']);
    });

    test('honours a custom fallback threshold', () {
      final out = FakeSink();
      final err = FakeSink();
      final h = Handler(
        format: fmt,
        policy: StreamPolicy.byLevel(
          const {},
          threshold: Level.error,
          errorSink: err,
        ),
        sink: out,
      );
      h.handle(rec(Level.warning)); // < error → primary
      h.handle(rec(Level.error)); // ≥ error → err
      expect(out.lines, ['WARN: msg']);
      expect(err.lines, ['ERROR: msg']);
    });
  });

  group('StreamPolicy.custom', () {
    test('delegates routing to the function', () {
      final a = FakeSink();
      final b = FakeSink();
      final h = Handler(
        format: fmt,
        policy: StreamPolicy.custom((r) => r.level == Level.fatal ? b : a),
        sink: FakeSink(),
      );
      h.handle(rec(Level.info));
      h.handle(rec(Level.fatal));
      expect(a.lines, ['INFO: msg']);
      expect(b.lines, ['FATAL: msg']);
    });

    test('null result falls back to the threshold rule', () {
      final out = FakeSink();
      final err = FakeSink();
      final h = Handler(
        format: fmt,
        policy: StreamPolicy.custom((r) => null, errorSink: err),
        sink: out,
      );
      h.handle(rec(Level.info));
      h.handle(rec(Level.fatal));
      expect(out.lines, ['INFO: msg']);
      expect(err.lines, ['FATAL: msg']);
    });
  });
}
