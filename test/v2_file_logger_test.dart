import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logsmith/logsmith.dart';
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
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.name,
            'name',
            'jsonIndent',
          ),
        ),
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

  group('FileLogger text output', () {
    test(
      'singleLine escapes embedded newlines and emits one physical line',
      () async {
        final file = File(path('text-single.log'));
        final logger = FileLogger.text(file.path, name: 'billing');

        logger.info('first\nsecond', attrs: {'note': 'a\nb', 'plain': 'value'});
        await logger.close();

        final text = file.readAsStringSync();
        expect(text, endsWith('\n'));
        final line = text.substring(0, text.length - 1);
        expect(line, isNot(contains('\n')));
        expect(line, startsWith(' INFO  in billing '));
        expect(line, contains(r'first\nsecond'));
        expect(line, contains(r'note=a\nb'));
        expect(line, contains('plain=value'));
      },
    );

    test(
      'multiline preserves multiline content with visual continuations',
      () async {
        final file = File(path('text-multiline.log'));
        final logger = FileLogger.text(
          file.path,
          name: 'billing',
          layout: FileTextLayout.multiline,
        );

        logger.info(
          'first\nsecond',
          attrs: {
            'note': 'a\nb',
            'link': Uri.parse('https://example.test/receipt'),
          },
        );
        await logger.close();

        final lines = file.readAsLinesSync();
        expect(lines, hasLength(6));
        expect(lines[0], startsWith(' INFO  in billing '));
        expect(lines[0], endsWith(' first'));
        expect(lines[1], '  │ second');
        expect(lines[2], '  │ with');
        expect(lines[3], '  │ note=a');
        expect(lines[4], '  │ b');
        expect(lines[5], '  │ link=https://example.test/receipt');
        expect(file.readAsStringSync(), isNot(contains('\x1b')));
      },
    );

    test(
      'preserves metadata, errors, attrs, and shared lifecycle behavior',
      () async {
        final file = File(path('text-metadata.log'));
        final logger = FileLogger.text(
          file.path,
          name: 'worker',
          captureCaller: true,
          captureIsolate: true,
          zoneAttrs: {'request_id': #requestId},
        );
        final derived = logger.withAttrs({'service': 'billing'});

        runZoned(() {
          derived.error(
            'failed',
            attrs: {'shared': 'call-site'},
            error: const FormatException('bad input'),
          );
        }, zoneValues: {#requestId: 'r-1'});
        await derived.close();

        final frame = file.readAsStringSync();
        for (final fragment in [
          ' ERROR  in worker ',
          'with',
          'request_id=r-1',
          'service=billing',
          'shared=call-site',
          'on ',
          'FormatException',
          'bad input',
          '#0',
          'at ',
        ]) {
          expect(frame, contains(fragment));
        }
        expect(() => logger.info('after close'), throwsStateError);
      },
    );
  });

  group('FileLogger logfmt output', () {
    test(
      'visual mode uses machine-compatible continuations by default',
      () async {
        final file = File(path('visual.logfmt'));
        final newline = String.fromCharCode(10);
        final backslash = String.fromCharCode(92);
        final logger = FileLogger.logfmt(file.path, name: 'billing');

        logger.info(
          'first${newline}second',
          attrs: {
            'newline': 'a${newline}b',
            'literalBackslashN': 'literal${backslash}nvalue',
            'nested': {'count': 2},
            'nothing': null,
          },
        );
        await logger.close();

        final frame = file.readAsStringSync();
        expect(frame, endsWith('\n'));
        for (final fragment in [
          'level=INFO levelValue=0',
          'name=billing',
          'message="first$newline  │ second"',
          'attrs.newline="a$newline  │ b"',
          'attrs.literalBackslashN="literal$backslash$backslash'
              'nvalue"',
          'attrs.nested.count=2',
          'attrs.nothing=null',
        ]) {
          expect(frame, contains(fragment));
        }
      },
    );

    test('flattens deeply merged nested attrs in logfmt frames', () async {
      final file = File(path('merged.logfmt'));
      final logger = FileLogger.logfmt(file.path).withAttrs({
        'db': {'host': 'db.internal', 'port': 5432},
      });

      logger.info(
        'query',
        attrs: {
          'db': {'port': 6000},
        },
      );
      await logger.close();

      final frame = file.readAsStringSync();
      expect(frame, contains('attrs.db.host=db.internal'));
      expect(frame, contains('attrs.db.port=6000'));
      expect(frame, isNot(contains('attrs.db.port=5432')));
    });

    test(
      'escaped newline mode keeps each event on one physical line',
      () async {
        final file = File(path('escaped.logfmt'));
        final logger = FileLogger.logfmt(
          file.path,
          newlineMode: LogfmtNewlineMode.escaped,
        );

        logger.info('first\nsecond', attrs: {'newline': 'a\nb'});
        await logger.close();

        final frame = file.readAsStringSync();
        expect(frame, endsWith('\n'));
        final line = frame.substring(0, frame.length - 1);
        expect(line, isNot(contains('\n')));
        expect(line, contains(r'message="first\nsecond"'));
        expect(line, contains(r'attrs.newline="a\nb"'));
        expect(line, isNot(contains('  │ ')));
      },
    );

    test(
      'raw newline mode emits literal newlines without visual markers',
      () async {
        final file = File(path('raw.logfmt'));
        final newline = String.fromCharCode(10);
        final logger = FileLogger.logfmt(
          file.path,
          newlineMode: LogfmtNewlineMode.raw,
        );

        logger.info('first\nsecond', attrs: {'newline': 'a\nb'});
        await logger.close();

        final frame = file.readAsStringSync();
        expect(frame, contains('message="first${newline}second"'));
        expect(frame, contains('attrs.newline="a${newline}b"'));
        expect(frame, isNot(contains('$newline  │ ')));
        expect(file.readAsLinesSync(), hasLength(3));
      },
    );

    test(
      'uses the machine schema for metadata, errors, and derived attrs',
      () async {
        final file = File(path('metadata.logfmt'));
        final logger = FileLogger.logfmt(
          file.path,
          name: 'worker',
          newlineMode: LogfmtNewlineMode.escaped,
          captureCaller: true,
          captureIsolate: true,
          zoneAttrs: {'request_id': #requestId},
        );
        final derived = logger.withAttrs({
          'service': 'billing',
          'shared': 'persistent',
        });

        runZoned(() {
          derived.error(
            'failed',
            attrs: {'shared': 'call-site'},
            error: const FormatException('bad input'),
          );
        }, zoneValues: {#requestId: 'r-1'});
        await derived.close();

        final frame = file.readAsStringSync();
        for (final fragment in [
          'level=ERROR levelValue=8',
          'message=failed',
          'name=worker',
          'attrs.request_id=r-1',
          'attrs.service=billing',
          'attrs.shared=call-site',
          'error="FormatException: bad input"',
          'stackTrace="',
          'caller=',
          'isolate.id=',
        ]) {
          expect(frame, contains(fragment));
        }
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

    test(
      'text and logfmt constructors preserve append and truncate behavior',
      () async {
        final textFile = File(path('text-append.log'));
        textFile.writeAsStringSync('pre-existing\n');
        final appendingText = FileLogger.text(textFile.path);
        appendingText.info('appended');
        await appendingText.close();
        expect(textFile.readAsStringSync(), startsWith('pre-existing\n'));

        final logfmtFile = File(path('logfmt-truncate.logfmt'));
        logfmtFile.writeAsStringSync('pre-existing\n');
        final truncatingLogfmt = FileLogger.logfmt(
          logfmtFile.path,
          append: false,
        );
        expect(logfmtFile.readAsStringSync(), isEmpty);
        truncatingLogfmt.info('replacement');
        await truncatingLogfmt.close();
        expect(logfmtFile.readAsStringSync(), startsWith('level=INFO '));
        expect(logfmtFile.readAsStringSync(), contains('message=replacement'));
      },
    );

    test('text and logfmt constructors compose with size rotation', () async {
      Future<void> verifyRotation({
        required File file,
        required FileLogger Function() createProbe,
        required FileLogger Function(FileRotation rotation) createRotating,
        required String backupName,
      }) async {
        final probe = createProbe();
        probe.info('rotation probe');
        await probe.close();
        final eventBytes = file.lengthSync();

        final rotating = createRotating(
          FileRotation.size(maxBytes: eventBytes + eventBytes ~/ 2),
        );
        rotating.info('rotation probe');
        rotating.info('rotated probe');
        await rotating.close();

        final backup = File(
          '${file.parent.path}${Platform.pathSeparator}$backupName',
        );
        expect(backup.existsSync(), isTrue);
        expect(backup.readAsStringSync(), contains('rotation probe'));
        expect(file.readAsStringSync(), contains('rotated probe'));
        expect(file.readAsStringSync(), isNot(contains('rotation probe')));
      }

      final textFile = File(path('rotating-text.log'));
      await verifyRotation(
        file: textFile,
        createProbe: () => FileLogger.text(textFile.path),
        createRotating: (rotation) =>
            FileLogger.text(textFile.path, append: false, rotation: rotation),
        backupName: 'rotating-text.1.log',
      );

      final logfmtFile = File(path('rotating.logfmt'));
      await verifyRotation(
        file: logfmtFile,
        createProbe: () => FileLogger.logfmt(logfmtFile.path),
        createRotating: (rotation) => FileLogger.logfmt(
          logfmtFile.path,
          append: false,
          rotation: rotation,
        ),
        backupName: 'rotating.1.logfmt',
      );
    });

    test('withAttrs preserves text layout and logfmt newline mode', () async {
      final textFile = File(path('derived-text.log'));
      final textBase = FileLogger.text(
        textFile.path,
        layout: FileTextLayout.multiline,
      );
      final textDerived = textBase.withAttrs({'derived': true});
      textDerived.info('first\nsecond');
      await textDerived.close();
      expect(textFile.readAsStringSync(), contains('\n  │ second'));
      expect(() => textBase.info('closed'), throwsStateError);

      final logfmtFile = File(path('derived.logfmt'));
      final logfmtBase = FileLogger.logfmt(
        logfmtFile.path,
        newlineMode: LogfmtNewlineMode.raw,
      );
      final logfmtDerived = logfmtBase.withAttrs({'derived': true});
      logfmtDerived.info('first\nsecond');
      await logfmtDerived.close();
      expect(logfmtFile.readAsStringSync(), contains('first\nsecond'));
      expect(logfmtFile.readAsStringSync(), isNot(contains('\n  │ ')));
      expect(() => logfmtBase.info('closed'), throwsStateError);
    });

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
      'text and logfmt serialization failures are contained and reported',
      () async {
        final textFile = File(path('text-serialization-error.log'));
        final logfmtFile = File(path('logfmt-serialization-error.logfmt'));
        final textErrors = <Object>[];
        final logfmtErrors = <Object>[];
        final textLogger = FileLogger.text(
          textFile.path,
          onError: (error, stackTrace) => textErrors.add(error),
        );
        final logfmtLogger = FileLogger.logfmt(
          logfmtFile.path,
          onError: (error, stackTrace) => logfmtErrors.add(error),
        );

        expect(
          () => textLogger.info('dropped', error: ThrowingToString()),
          returnsNormally,
        );
        expect(
          () => logfmtLogger.info('dropped', error: ThrowingToString()),
          returnsNormally,
        );
        await textLogger.close();
        await logfmtLogger.close();

        expect(textErrors, isNotEmpty);
        expect(logfmtErrors, isNotEmpty);
        expect(textFile.readAsStringSync(), isEmpty);
        expect(logfmtFile.readAsStringSync(), isEmpty);
      },
    );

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
