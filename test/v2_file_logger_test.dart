import 'dart:convert';
import 'dart:io';

import 'package:logsmith/v2.dart';
import 'package:test/test.dart';

final class ThrowingToString {
  @override
  String toString() => throw ThrowingToString();
}

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('logsmith_file_v2_test');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  String path(String name) => '${dir.path}${Platform.pathSeparator}$name';

  group('FileLogger JSON output', () {
    test(
      'creates a missing file eagerly and writes compact JSON Lines',
      () async {
        final file = File(path('app.jsonl'));
        final logger = FileLogger(file.path, name: 'billing');

        expect(file.existsSync(), isTrue);

        logger.info('invoice charged', attrs: {'amount': 19.99});
        await logger.close();

        final lines = file.readAsLinesSync();
        expect(lines, hasLength(1));
        expect(lines.single, isNot(contains('\n')));
        final decoded = jsonDecode(lines.single) as Map<String, Object?>;
        expect(decoded['level'], 'INFO');
        expect(decoded['levelValue'], 0);
        expect(decoded['time'], isA<String>());
        expect(DateTime.parse(decoded['time']! as String).isUtc, isTrue);
        expect(decoded['message'], 'invoice charged');
        expect(decoded['name'], 'billing');
        expect(decoded['attrs'], {'amount': 19.99});
      },
    );

    test(
      'does not create a missing parent and reports the open failure',
      () async {
        final parent = Directory(path('missing'));
        final errors = <Object>[];
        final stacks = <StackTrace>[];

        final logger = FileLogger(
          '${parent.path}${Platform.pathSeparator}app.jsonl',
          onError: (error, stackTrace) {
            errors.add(error);
            stacks.add(stackTrace);
          },
        );

        expect(parent.existsSync(), isFalse);
        expect(errors, hasLength(1));
        expect(errors.single, isA<FileSystemException>());
        expect(stacks.single, isA<StackTrace>());
        expect(
          () => logger.info('accepted but undeliverable'),
          returnsNormally,
        );
        await logger.close();
      },
    );

    test(
      'append true appends and append false truncates the active file at open',
      () async {
        final file = File(path('append.jsonl'));
        file.writeAsStringSync('pre-existing\n');

        final appending = FileLogger(file.path);
        appending.info('appended');
        await appending.close();
        expect(file.readAsStringSync(), startsWith('pre-existing\n'));
        expect(file.readAsLinesSync(), hasLength(2));

        final truncating = FileLogger(file.path, append: false);
        expect(file.readAsStringSync(), isEmpty);
        truncating.info('replacement');
        await truncating.close();

        final lines = file.readAsLinesSync();
        expect(lines, hasLength(1));
        expect(
          (jsonDecode(lines.single) as Map<String, Object?>)['message'],
          'replacement',
        );
      },
    );

    test(
      'writes explicitly indented JSON as a sequence of complete values',
      () async {
        final file = File(path('pretty.json'));
        final logger = FileLogger(file.path, jsonIndent: 2);

        logger.info('first');
        logger.warning('second');
        await logger.close();

        final text = file.readAsStringSync();
        expect(text, contains('\n  "level"'));
        expect(text, endsWith('\n}\n'));
        expect(() => jsonDecode(text), throwsFormatException);

        final parts = text
            .split('\n}\n')
            .where((part) => part.isNotEmpty)
            .map((part) => jsonDecode('$part\n}') as Map<String, Object?>)
            .toList();
        expect(parts.map((event) => event['message']), ['first', 'second']);
        expect(parts.map((event) => event['level']), ['INFO', 'WARN']);
      },
    );

    test('rejects negative jsonIndent as a programmer error', () {
      expect(
        () => FileLogger(path('invalid-indent.jsonl'), jsonIndent: -1),
        throwsArgumentError,
      );
    });

    test(
      'uses the machine-compatible logical schema and normalization',
      () async {
        final file = File(path('schema.jsonl'));
        final date = DateTime.utc(2026, 1, 2, 3, 4, 5, 6, 7);
        final logger = FileLogger(
          file.path,
          name: 'worker',
          captureCaller: true,
          captureIsolate: true,
        );

        logger.error(
          'failed',
          attrs: {
            'nullValue': null,
            'date': date,
            'duration': const Duration(microseconds: 42),
            'uri': Uri.parse('https://example.test/'),
            'nan': double.nan,
          },
          error: const FormatException('bad input'),
        );
        await logger.close();

        final decoded =
            jsonDecode(file.readAsLinesSync().single) as Map<String, Object?>;
        expect(decoded['level'], 'ERROR');
        expect(decoded['levelValue'], 8);
        expect(decoded['message'], 'failed');
        expect(decoded['name'], 'worker');
        expect(decoded['attrs'], {
          'nullValue': null,
          'date': '2026-01-02T03:04:05.006007Z',
          'duration': 42,
          'uri': 'https://example.test/',
          'nan': 'NaN',
        });
        expect(decoded['error'], contains('bad input'));
        expect(decoded['stackTrace'], isA<String>());
        expect(decoded['caller'], isA<String>());
        expect(decoded['isolate'], isA<Map<String, Object?>>());
      },
    );
  });

  group('FileLogger lifecycle and ordering', () {
    test(
      'flush is awaitable before close and post-close flush is a no-op',
      () async {
        final file = File(path('flush.jsonl'));
        final logger = FileLogger(file.path);

        logger.info('before flush');
        await logger.flush();
        expect(file.readAsStringSync(), contains('before flush'));

        await logger.close();
        await logger.flush();
        expect(file.readAsLinesSync(), hasLength(1));
      },
    );

    test(
      'close is idempotent and logging after close throws StateError',
      () async {
        final logger = FileLogger(path('closed.jsonl'));

        logger.info('before close');
        await logger.close();
        await logger.close();

        expect(() => logger.info('after close'), throwsStateError);
      },
    );

    test('withAttrs shares the underlying file resource and closing one closes all', () async {
      final file = File(path('shared.jsonl'));
      final base = FileLogger(file.path);
      final derived = base.withAttrs({'request_id': 'r-1'});

      base.info('base');
      derived.info('derived');
      await derived.close();

      expect(() => base.info('base after close'), throwsStateError);
      expect(() => derived.info('derived after close'), throwsStateError);

      final events = file
          .readAsLinesSync()
          .map((line) => jsonDecode(line) as Map<String, Object?>)
          .toList();
      expect(events.map((event) => event['message']), ['base', 'derived']);
      expect(events[0]['attrs'], isEmpty);
      expect(events[1]['attrs'], {'request_id': 'r-1'});
    });

    test('writes events from one logger in accepted order', () async {
      final file = File(path('ordered.jsonl'));
      final logger = FileLogger(file.path, flushOn: null);

      for (var index = 0; index < 25; index++) {
        logger.info('event $index');
      }
      await logger.close();

      final messages = file
          .readAsLinesSync()
          .map((line) => (jsonDecode(line) as Map<String, Object?>)['message'])
          .toList();
      expect(messages, [
        for (var index = 0; index < 25; index++) 'event $index',
      ]);
    });

    test(
      'flushOn accepts a nullable opt-out and severity levels remain accepted',
      () async {
        final file = File(path('flush-on.jsonl'));
        final logger = FileLogger(file.path, flushOn: null);

        logger.error('error without severity flush');
        logger.fatal('fatal without severity flush');
        await logger.close();

        expect(file.readAsLinesSync(), hasLength(2));
      },
    );
  });

  group('FileLogger error containment', () {
    test(
      'invalid attrs remain programmer errors and produce no output',
      () async {
        final file = File(path('invalid.jsonl'));
        final logger = FileLogger(file.path);

        expect(
          () => logger.info('bad', attrs: {'bad': Object()}),
          throwsArgumentError,
        );
        await logger.close();

        expect(file.readAsStringSync(), isEmpty);
      },
    );

    test('serialization failures are reported and do not escape log', () async {
      final file = File(path('serialization-error.jsonl'));
      final errors = <Object>[];
      final logger = FileLogger(
        file.path,
        onError: (error, stackTrace) => errors.add(error),
      );

      expect(
        () => logger.info('dropped', error: ThrowingToString()),
        returnsNormally,
      );
      await logger.close();

      expect(errors, isNotEmpty);
      expect(file.readAsStringSync(), isEmpty);
    });

    test(
      'fallback diagnostics never throw even when error text conversion fails',
      () async {
        final logger = FileLogger(path('fallback-error.jsonl'));

        expect(
          () => logger.info('dropped', error: ThrowingToString()),
          returnsNormally,
        );
        await logger.close();
      },
    );

    test(
      'a throwing onError hook is contained by fallback diagnostics',
      () async {
        final logger = FileLogger(
          path('hook-error.jsonl'),
          onError: (error, stackTrace) => throw StateError('hook failed'),
        );

        expect(
          () => logger.info('dropped', error: ThrowingToString()),
          returnsNormally,
        );
        await logger.close();
      },
    );
  });
}
