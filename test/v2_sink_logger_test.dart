import 'dart:convert';

import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith/serialization.dart' show JsonRecordSerializer;
import 'package:logsmith/src/v2/fallback_diagnostics.dart';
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

final class ThrowingSink implements StringSink {
  @override
  void write(Object? obj) => throw StateError('sink write failed');

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      throw StateError('sink write failed');

  @override
  void writeCharCode(int charCode) => throw StateError('sink write failed');

  @override
  void writeln([Object? obj = '']) => throw StateError('sink write failed');
}

final class LineSerializer implements RecordSerializer {
  const LineSerializer();

  @override
  String encode(Record record) => '${record.level.name} ${record.message}\n';
}

final class ThrowingSerializer implements RecordSerializer {
  const ThrowingSerializer();

  @override
  String encode(Record record) => throw StateError('serializer failed');
}

void main() {
  group('SinkLogger output', () {
    test('writes one complete compact JSON frame per record', () {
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
      expect(line, startsWith('{"level":'));

      final decoded = jsonDecode(line) as Map<String, Object?>;
      expect(decoded['level'], 'INFO');
      expect(decoded['levelValue'], 0);
      expect(decoded['message'], 'invoice charged');
      expect(decoded['name'], 'audit');
      expect(decoded['attrs'], {'amount': 19.99});
      expect(DateTime.parse(decoded['time']! as String).isUtc, isTrue);
    });

    test('uses a caller-supplied serializer for complete frames', () {
      final primary = RecordingSink();
      final log = SinkLogger(
        primary,
        serializer: const LineSerializer(),
        name: 'custom',
      );

      log.warning('slow request');

      expect(primary.writes, ['WARN slow request\n']);
    });
  });

  group('SinkLogger routing', () {
    test('routes warning and above to the error sink by default', () {
      final primary = RecordingSink();
      final error = RecordingSink();
      final log = SinkLogger(
        primary,
        errorSink: error,
        serializer: const LineSerializer(),
      );

      log.trace('trace');
      log.debug('debug');
      log.info('info');
      log.success('success');
      log.warning('warning');
      log.error('error');
      log.fatal('fatal');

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

    test('routes custom levels numerically around the threshold', () {
      final primary = RecordingSink();
      final error = RecordingSink();
      final log = SinkLogger(
        primary,
        errorSink: error,
        errorThreshold: Level.warning,
        serializer: const LineSerializer(),
      );

      log.log(const Level.custom(3, 'NOTICE'), 'below warning');
      log.log(const Level.custom(4, 'WARNISH'), 'at warning');

      expect(primary.writes, ['NOTICE below warning\n']);
      expect(error.writes, ['WARNISH at warning\n']);
    });

    test('honors a configured threshold', () {
      final primary = RecordingSink();
      final error = RecordingSink();
      final log = SinkLogger(
        primary,
        errorSink: error,
        errorThreshold: Level.error,
        serializer: const LineSerializer(),
      );

      log.warning('warning stays primary');
      log.error('error goes to error sink');

      expect(primary.writes, ['WARN warning stays primary\n']);
      expect(error.writes, ['ERROR error goes to error sink\n']);
    });

    test('treats an explicit null threshold as all-primary', () {
      final primary = RecordingSink();
      final error = RecordingSink();
      final log = SinkLogger(
        primary,
        errorSink: error,
        errorThreshold: null,
        serializer: const LineSerializer(),
      );

      log.warning('warning');
      log.fatal('fatal');

      expect(primary.writes, ['WARN warning\n', 'FATAL fatal\n']);
      expect(error.writes, isEmpty);
    });

    test('falls back to the primary sink when no error sink is given', () {
      final primary = RecordingSink();
      final log = SinkLogger(primary, serializer: const LineSerializer());

      log.info('info');
      log.warning('warning');
      log.fatal('fatal');

      expect(primary.writes, [
        'INFO info\n',
        'WARN warning\n',
        'FATAL fatal\n',
      ]);
    });
  });

  group('SinkLogger failure containment', () {
    test('contains primary sink write failures and reports a diagnostic', () {
      final diagnostics = RecordingSink();

      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () {
          final log = SinkLogger(ThrowingSink());
          expect(() => log.info('dropped'), returnsNormally);
        },
      );

      expect(diagnostics.text, contains('logsmith: sink output failed'));
      expect(diagnostics.text, contains('sink write failed'));
    });

    test('contains error sink write failures and reports a diagnostic', () {
      final primary = RecordingSink();
      final diagnostics = RecordingSink();

      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () {
          final log = SinkLogger(primary, errorSink: ThrowingSink());
          expect(() => log.error('dropped'), returnsNormally);
        },
      );

      expect(primary.writes, isEmpty);
      expect(diagnostics.text, contains('logsmith: sink output failed'));
      expect(diagnostics.text, contains('sink write failed'));
    });

    test('contains serializer failures and reports a diagnostic', () {
      final primary = RecordingSink();
      final diagnostics = RecordingSink();

      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () {
          final log = SinkLogger(
            primary,
            serializer: const ThrowingSerializer(),
          );
          expect(() => log.info('dropped'), returnsNormally);
        },
      );

      expect(primary.writes, isEmpty);
      expect(diagnostics.text, contains('logsmith: sink output failed'));
      expect(diagnostics.text, contains('serializer failed'));
    });

    test('reports failures through an error hook when configured', () {
      final failure = StateError('sink write failed');
      final reported = <(Object, StackTrace)>[];
      final diagnostics = RecordingSink();
      final log = SinkLogger(
        _FailingSink(failure),
        onError: (error, stackTrace) => reported.add((error, stackTrace)),
      );

      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () => expect(() => log.info('dropped'), returnsNormally),
      );

      expect(reported, hasLength(1));
      expect(reported.single.$1, same(failure));
      expect(reported.single.$2, isA<StackTrace>());
      expect(diagnostics.text, isEmpty);
    });

    test('contains error-hook failures with a fallback diagnostic', () {
      final diagnostics = RecordingSink();
      final log = SinkLogger(
        ThrowingSink(),
        onError: (error, stackTrace) => throw StateError('hook failed'),
      );

      runWithAdapterDiagnosticSink(
        diagnosticSink: diagnostics,
        body: () => expect(() => log.info('dropped'), returnsNormally),
      );

      expect(diagnostics.text, contains('sink write failed'));
      expect(diagnostics.text, contains('hook failed'));
    });
  });

  group('SinkLogger derivation and validation', () {
    test('withAttrs preserves sinks, routing, serializer, hook, and name', () {
      final primary = RecordingSink();
      final error = RecordingSink();
      final reported = <Object>[];
      final base = SinkLogger(
        primary,
        errorSink: error,
        errorThreshold: Level.error,
        serializer: const LineSerializer(),
        onError: (failure, stackTrace) => reported.add(failure),
        name: 'billing',
      );
      final derived = base.withAttrs({'service': 'billing'});

      expect(derived, isA<SinkLogger>());
      expect(derived.name, 'billing');
      base.warning('base warning');
      derived.warning('derived warning');
      derived.error('derived error');
      expect(primary.writes, ['WARN base warning\n', 'WARN derived warning\n']);
      expect(error.writes, ['ERROR derived error\n']);

      final failingDerived = SinkLogger(
        ThrowingSink(),
        onError: (failure, stackTrace) => reported.add(failure),
      ).withAttrs({'service': 'billing'});
      expect(() => failingDerived.info('dropped'), returnsNormally);
      expect(reported, hasLength(1));
    });

    test('withAttrs snapshots attrs and preserves precedence', () {
      final primary = RecordingSink();
      final base = SinkLogger(
        primary,
        serializer: const _AttributesSerializer(),
        name: 'billing',
      );
      final mutable = <String, Object?>{
        'nested': {'count': 1},
        'shared': 'persistent',
      };
      final derived = base.withAttrs(mutable);
      mutable['nested'] = {'count': 2};
      mutable['shared'] = 'mutated';

      base.info('base');
      derived.info('derived', attrs: {'shared': 'call-site'});

      expect(primary.writes, [
        'base {}\n',
        'derived {nested: {count: 1}, shared: call-site}\n',
      ]);
    });

    test('invalid attrs remain programmer errors and produce no output', () {
      final primary = RecordingSink();
      final log = SinkLogger(primary);

      expect(
        () => log.info('bad', attrs: {'bad': Object()}),
        throwsArgumentError,
      );
      expect(() => log.withAttrs({'bad': Object()}), throwsArgumentError);
      expect(primary.writes, isEmpty);
    });

    test('preserves explicit null attrs and captures error diagnostics', () {
      final primary = RecordingSink();
      final error = RecordingSink();
      final log = SinkLogger(primary, errorSink: error);

      log.error(
        'failed',
        attrs: {'nothing': null},
        error: StateError('bad input'),
      );

      expect(primary.writes, isEmpty);
      final decoded = jsonDecode(error.writes.single) as Map<String, Object?>;
      expect(decoded['attrs'], {'nothing': null});
      expect(decoded['error'], contains('bad input'));
      expect(decoded['stackTrace'], isA<String>());
      expect(decoded['stackTrace'], isNotEmpty);
    });

    test('default JSON frames match JsonRecordSerializer output', () {
      final primary = RecordingSink();
      final error = RecordingSink();
      final log = SinkLogger(
        primary,
        errorSink: error,
        name: 'audit',
        serializer: null,
      );
      final stackTrace = StackTrace.fromString('trace');

      log.error(
        'equivalent',
        attrs: {'amount': 19.99, 'nothing': null},
        error: StateError('bad input'),
        stackTrace: stackTrace,
      );

      final record = Record(
        time: DateTime.now(),
        level: Level.error,
        message: 'equivalent',
        attrs: {'amount': 19.99, 'nothing': null},
        name: 'audit',
        error: StateError('bad input'),
        stackTrace: stackTrace,
      );
      final expected = JsonRecordSerializer().encode(record);
      final actual = error.writes.single;
      final normalizeTime = RegExp(r'"time":"[^"]*"');
      expect(
        actual.replaceFirst(normalizeTime, '"time":"<time>"'),
        expected.replaceFirst(normalizeTime, '"time":"<time>"'),
      );
    });
  });
}

final class _AttributesSerializer implements RecordSerializer {
  const _AttributesSerializer();

  @override
  String encode(Record record) => '${record.message} ${record.attrs}\n';
}

final class _FailingSink implements StringSink {
  _FailingSink(this.failure);

  final Object failure;

  @override
  void write(Object? obj) => throw failure;

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      throw failure;

  @override
  void writeCharCode(int charCode) => throw failure;

  @override
  void writeln([Object? obj = '']) => throw failure;
}
