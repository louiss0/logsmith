import 'dart:convert';
import 'dart:io';

import 'package:logsmith/v2.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('logsmith_rotation_v2_test');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  String path(String name) => '${dir.path}${Platform.pathSeparator}$name';

  group('FileRotation.size validation', () {
    test('rejects non-positive maxBytes and maxFiles', () {
      expect(() => FileRotation.size(maxBytes: 0), throwsArgumentError);
      expect(
        () => FileRotation.size(maxBytes: 1, maxFiles: 0),
        throwsArgumentError,
      );
    });
  });

  group('size-based rotation', () {
    test('rotates before a write that would exceed the byte cap', () async {
      final file = File(path('app.jsonl'));
      final logger = FileLogger(
        file.path,
        rotation: FileRotation.size(maxBytes: 150),
      );

      logger.info('first event');
      logger.info('second event');
      await logger.close();

      final backup = File(path('app.1.jsonl'));
      expect(backup.existsSync(), isTrue);
      expect(file.existsSync(), isTrue);
      expect(backup.lengthSync(), lessThanOrEqualTo(150));
      expect(file.lengthSync(), lessThanOrEqualTo(150));

      final backupEvent =
          jsonDecode(backup.readAsLinesSync().single) as Map<String, Object?>;
      final activeEvent =
          jsonDecode(file.readAsLinesSync().single) as Map<String, Object?>;
      expect(backupEvent['message'], 'first event');
      expect(activeEvent['message'], 'second event');
    });

    test('counts complete event frames as UTF-8 bytes', () async {
      final file = File(path('utf8.jsonl'));
      final probeMessage = 'a' * 100;
      final seed = FileLogger(file.path);
      seed.info(probeMessage);
      await seed.close();

      final probeBytes = file.lengthSync();
      final rotating = FileLogger(
        file.path,
        rotation: FileRotation.size(maxBytes: probeBytes * 2 + 50),
      );
      rotating.info('é' * 100);
      await rotating.close();

      final backup = File(path('utf8.1.jsonl'));
      expect(backup.existsSync(), isTrue);
      expect(
        (jsonDecode(backup.readAsLinesSync().single)
            as Map<String, Object?>)['message'],
        probeMessage,
      );
      expect(
        (jsonDecode(file.readAsLinesSync().single)
            as Map<String, Object?>)['message'],
        'é' * 100,
      );
    });

    test('drops and reports an event too large for an empty file without truncating it', () async {
      final file = File(path('oversized.jsonl'));
      final errors = <Object>[];
      final logger = FileLogger(
        file.path,
        rotation: FileRotation.size(maxBytes: 150),
        onError: (error, stackTrace) => errors.add(error),
      );

      logger.info('x' * 500);
      logger.info('small enough');
      await logger.close();

      expect(errors, hasLength(1));
      expect(errors.single.toString(), contains('exceeding'));
      expect(File(path('oversized.1.jsonl')).existsSync(), isFalse);
      final lines = file.readAsLinesSync();
      expect(lines, hasLength(1));
      expect(
        (jsonDecode(lines.single) as Map<String, Object?>)['message'],
        'small enough',
      );
      expect(file.readAsStringSync(), isNot(contains('xxxxx')));
    });

    test('shifts numbered backups and retains only maxFiles backups', () async {
      final file = File(path('retained.jsonl'));
      final logger = FileLogger(
        file.path,
        rotation: FileRotation.size(maxBytes: 150, maxFiles: 2),
      );

      for (var index = 0; index < 6; index++) {
        logger.info('retained event $index');
      }
      await logger.close();

      expect(File(path('retained.3.jsonl')).existsSync(), isFalse);
      final activeMessages = file
          .readAsLinesSync()
          .map((line) => (jsonDecode(line) as Map<String, Object?>)['message'])
          .toList();
      final newestMessages = File(path('retained.1.jsonl'))
          .readAsLinesSync()
          .map((line) => (jsonDecode(line) as Map<String, Object?>)['message'])
          .toList();
      final oldestMessages = File(path('retained.2.jsonl'))
          .readAsLinesSync()
          .map((line) => (jsonDecode(line) as Map<String, Object?>)['message'])
          .toList();

      expect(activeMessages, ['retained event 5']);
      expect(newestMessages, ['retained event 4']);
      expect(oldestMessages, ['retained event 3']);
      for (final artifact in [
        file,
        File(path('retained.1.jsonl')),
        File(path('retained.2.jsonl')),
      ]) {
        expect(artifact.lengthSync(), lessThanOrEqualTo(150));
      }
    });

    test(
      'append false truncates only the active file and preserves backups',
      () async {
        final file = File(path('truncate.jsonl'));
        final backup = File(path('truncate.1.jsonl'));
        file.writeAsStringSync('old active\n');
        backup.writeAsStringSync('old backup\n');

        final logger = FileLogger(
          file.path,
          append: false,
          rotation: FileRotation.size(maxBytes: 150),
        );
        expect(file.readAsStringSync(), isEmpty);
        expect(backup.readAsStringSync(), 'old backup\n');

        logger.info('replacement');
        await logger.close();

        expect(backup.readAsStringSync(), 'old backup\n');
        expect(
          (jsonDecode(file.readAsLinesSync().single)
              as Map<String, Object?>)['message'],
          'replacement',
        );
      },
    );

    test(
      'rotates complete multiline pretty JSON values without splitting them',
      () async {
        final file = File(path('pretty.json'));
        final logger = FileLogger(
          file.path,
          jsonIndent: 2,
          rotation: FileRotation.size(maxBytes: 200),
        );

        logger.info('pretty one');
        logger.info('pretty two');
        await logger.close();

        final backupText = File(path('pretty.1.json')).readAsStringSync();
        final activeText = file.readAsStringSync();
        expect(backupText, endsWith('\n}\n'));
        expect(activeText, endsWith('\n}\n'));
        expect(backupText, contains('pretty one'));
        expect(backupText, isNot(contains('pretty two')));
        expect(activeText, contains('pretty two'));
        expect(activeText, isNot(contains('pretty one')));
      },
    );
  });
}
