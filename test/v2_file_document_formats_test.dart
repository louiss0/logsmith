import 'dart:io';

import 'package:logsmith/logsmith.dart';
import 'package:mace_dart/mace_dart.dart' as mace;
import 'package:test/test.dart';
import 'package:toml/toml.dart';
import 'package:yaml/yaml.dart';

Object? plainYaml(Object? value) => switch (value) {
  YamlMap() => {
    for (final entry in value.entries) entry.key: plainYaml(entry.value),
  },
  YamlList() => [for (final item in value) plainYaml(item)],
  _ => value,
};

List<String> splitMaceDocuments(String source) {
  final documents = <String>[];
  var start = -1;
  var depth = 0;
  var inString = false;
  var inBlockString = false;
  var escaped = false;

  for (var index = 0; index < source.length; index++) {
    final char = source[index];
    if (inBlockString) {
      if (source.startsWith('"""', index)) {
        inBlockString = false;
        inString = false;
        index += 2;
      }
      continue;
    }
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (char == r'\') {
        escaped = true;
      } else if (char == '"') {
        inString = false;
      }
      continue;
    }
    if (char == '"') {
      if (source.startsWith('"""', index)) {
        inBlockString = true;
        index += 2;
      } else {
        inString = true;
      }
      continue;
    }
    if (char == '{') {
      if (depth == 0) start = index;
      depth++;
    } else if (char == '}') {
      depth--;
      if (depth == 0 && start >= 0) {
        documents.add(source.substring(start, index + 1));
        start = -1;
      }
    }
  }
  return documents;
}

final class ThrowingToString {
  @override
  String toString() => throw ThrowingToString();
}

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('logsmith_file_docs_v2_test');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  String path(String name) => '${dir.path}${Platform.pathSeparator}$name';

  group('FileLogger.yaml', () {
    test(
      'writes a valid multi-document stream with the shared schema',
      () async {
        final file = File(path('events.yaml'));
        final logger = FileLogger.yaml(
          file.path,
          name: 'worker',
          captureCaller: true,
          captureIsolate: true,
        );

        logger.info(
          'first\nline',
          attrs: {
            'nullValue': null,
            'nested': {'count': 2, 'ok': true},
            'items': [null, Uri.parse('https://example.test/')],
            'date': DateTime.utc(2026, 1, 2, 3, 4, 5),
            'elapsed': const Duration(microseconds: 42),
          },
          error: const FormatException('bad input'),
          stackTrace: StackTrace.fromString('frame\nnext'),
        );
        logger.warning('second');
        await logger.close();

        final text = file.readAsStringSync();
        expect(text, startsWith('---\n'));
        expect(text.split('\n---\n'), hasLength(2));
        expect(text, contains('message: |-'));
        expect(text, isNot(contains('\x1b[')));

        final documents = loadYamlStream(text)
            .map((document) => plainYaml(document)! as Map)
            .toList();
        expect(documents, hasLength(2));
        final first = documents.first;
        expect(first['level'], 'INFO');
        expect(first['levelValue'], 0);
        expect(DateTime.parse(first['time']! as String).isUtc, isTrue);
        expect(first['message'], 'first\nline');
        expect(first['name'], 'worker');
        expect(first['attrs'], {
          'nullValue': null,
          'nested': {'count': 2, 'ok': true},
          'items': [null, 'https://example.test/'],
          'date': '2026-01-02T03:04:05.000Z',
          'elapsed': 42,
        });
        expect(first['error'], contains('bad input'));
        expect(first['stackTrace'], 'frame\nnext');
        expect(first['caller'], isA<String>());
        expect(first['isolate'], isA<Map>());
        expect(documents[1]['message'], 'second');
      },
    );
  });

  group('FileLogger.toml', () {
    test('appends array-of-tables entries in one valid document', () async {
      final file = File(path('events.toml'));
      final logger = FileLogger.toml(
        file.path,
        name: 'worker',
        captureCaller: true,
        captureIsolate: true,
      );

      logger.info(
        'first\nline',
        attrs: {
          'nullValue': null,
          'nested': {'count': 2, 'ok': true, 'missing': null},
          'items': [null, Uri.parse('https://example.test/')],
          'date': DateTime.utc(2026, 1, 2, 3, 4, 5),
          'elapsed': const Duration(microseconds: 42),
        },
        error: const FormatException('bad input'),
        stackTrace: StackTrace.fromString('frame\nnext'),
      );
      logger.warning(
        'second',
        attrs: {
          'nested': {'other': 'value'},
        },
      );
      logger.error('third');
      await logger.close();

      final text = file.readAsStringSync();
      expect(text, startsWith('[[event]]\n'));
      expect(text, contains("message = '''"));
      expect(text, isNot(contains('\x1b[')));

      final decoded = TomlDocument.parse(text).toMap();
      final events = decoded['event']! as List;
      expect(events, hasLength(3));
      final first = events.first! as Map;
      expect(first['level'], 'INFO');
      expect(first['levelValue'], 0);
      expect(DateTime.parse(first['time']! as String).isUtc, isTrue);
      expect(first['message'], 'first\nline');
      expect(first['name'], 'worker');
      expect(first['attrs'], {
        'nested': {'count': 2, 'ok': true},
        'items': ['https://example.test/'],
        'date': '2026-01-02T03:04:05.000Z',
        'elapsed': 42,
      });
      expect(first['error'], contains('bad input'));
      expect(first['stackTrace'], 'frame\nnext');
      expect(first['caller'], isA<String>());
      expect(first['isolate'], isA<Map>());
      expect(events[1], containsPair('message', 'second'));
      expect((events[1]! as Map)['attrs'], {
        'nested': {'other': 'value'},
      });
      expect(events[2], containsPair('message', 'third'));
      expect((events[2]! as Map)['attrs'], isEmpty);
    });
  });

  group('FileLogger.mace', () {
    test(
      'writes canonical multiline documents in a balanced sequence',
      () async {
        final file = File(path('events.mace'));
        final logger = FileLogger.mace(
          file.path,
          name: 'worker',
          captureCaller: true,
          captureIsolate: true,
        );

        logger.info(
          'first\nline',
          attrs: {
            'nullValue': null,
            'nested': {'count': 2, 'ok': true, 'missing': null},
            'items': [null, Uri.parse('https://example.test/')],
            'date': DateTime.utc(2026, 1, 2, 3, 4, 5),
            'elapsed': const Duration(microseconds: 42),
          },
          error: const FormatException('bad input'),
          stackTrace: StackTrace.fromString('frame\nnext'),
        );
        logger.warning(
          'second',
          attrs: {
            'nested': {'other': 'value'},
          },
        );
        logger.error('third');
        await logger.close();

        final text = file.readAsStringSync();
        expect(text, startsWith('{\n'));
        expect(text, contains('message: """'));
        expect(text, isNot(contains('\x1b[')));
        expect(text, isNot(contains(',\n}\n')));

        final sources = splitMaceDocuments(text);
        expect(sources, hasLength(3));
        final events = [
          for (final source in sources) await mace.transform(source),
        ];
        final first = events.first;
        expect(first['level'], 'INFO');
        expect(first['levelValue'], 0);
        expect(DateTime.parse(first['time']! as String).isUtc, isTrue);
        expect(first['message'], 'first\nline');
        expect(first['name'], 'worker');
        expect(first['attrs'], {
          'nested': {'count': 2, 'ok': true},
          'items': ['https://example.test/'],
          'date': '2026-01-02T03:04:05.000Z',
          'elapsed': 42,
        });
        expect(first['error'], contains('bad input'));
        expect(first['stackTrace'], 'frame\nnext');
        expect(first['caller'], isA<String>());
        expect(first['isolate'], isA<Map<String, Object?>>());
        expect(events[1]['message'], 'second');
        expect(events[1]['attrs'], {
          'nested': {'other': 'value'},
        });
        expect(events[2]['message'], 'third');

        const sortedRootKeys = [
          'attrs',
          'caller',
          'error',
          'isolate',
          'level',
          'levelValue',
          'message',
          'name',
          'stackTrace',
          'time',
        ];
        final positions = [
          for (final key in sortedRootKeys) text.indexOf('\n  $key: '),
        ];
        expect(positions, everyElement(greaterThanOrEqualTo(0)));
        for (var index = 1; index < positions.length; index++) {
          expect(positions[index], greaterThan(positions[index - 1]));
        }
      },
    );
  });

  group('document format constructors preserve file-core behavior', () {
    final factories =
        <
          String,
          FileLogger Function(
            String path, {
            bool append,
            FileErrorHandler? onError,
          })
        >{
          'yaml': (path, {append = true, onError}) =>
              FileLogger.yaml(path, append: append, onError: onError),
          'toml': (path, {append = true, onError}) =>
              FileLogger.toml(path, append: append, onError: onError),
          'mace': (path, {append = true, onError}) =>
              FileLogger.mace(path, append: append, onError: onError),
        };

    test('append true appends and append false truncates at open', () async {
      for (final entry in factories.entries) {
        final file = File(path('${entry.key}-append.out'));
        file.writeAsStringSync('sentinel\n');

        var logger = entry.value(file.path);
        logger.info('appended');
        await logger.close();
        expect(file.readAsStringSync(), startsWith('sentinel\n'));

        logger = entry.value(file.path, append: false);
        expect(file.readAsStringSync(), isEmpty);
        logger.info('replacement');
        await logger.close();
        expect(file.readAsStringSync(), isNot(contains('sentinel')));
        expect(file.readAsStringSync(), contains('replacement'));
      }
    });

    test('withAttrs shares lifecycle and closing one closes all', () async {
      for (final entry in factories.entries) {
        final file = File(path('${entry.key}-shared.out'));
        final base = entry.value(file.path);
        final derived = base.withAttrs({'request_id': 'r-1'});

        base.info('base');
        derived.info('derived');
        await derived.close();

        expect(() => base.info('base after close'), throwsStateError);
        expect(() => derived.info('derived after close'), throwsStateError);
        final text = file.readAsStringSync();
        expect(text, contains('base'));
        expect(text, contains('derived'));
        expect(text, contains('request_id'));
      }
    });

    test(
      'open and serialization failures are reported without escaping',
      () async {
        for (final entry in factories.entries) {
          final errors = <Object>[];
          final missingParent = Directory(path('${entry.key}-missing'));
          var logger = entry.value(
            '${missingParent.path}${Platform.pathSeparator}events.out',
            onError: (error, stackTrace) => errors.add(error),
          );

          expect(missingParent.existsSync(), isFalse);
          expect(errors, hasLength(1));
          expect(errors.single, isA<FileSystemException>());
          expect(() => logger.info('undeliverable'), returnsNormally);
          await logger.close();

          errors.clear();
          final file = File(path('${entry.key}-serialization.out'));
          logger = entry.value(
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
        }
      },
    );
  });
}
