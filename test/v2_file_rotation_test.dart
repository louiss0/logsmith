import 'dart:convert';
import 'dart:io';

import 'package:logsmith/src/v2/file_logger.dart';
import 'package:logsmith/logsmith.dart';
import 'package:mace_dart/mace_dart.dart' as mace;
import 'package:test/test.dart';
import 'package:toml/toml.dart';
import 'package:yaml/yaml.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('logsmith_rotation_v2_test');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  String path(String name) => '${dir.path}${Platform.pathSeparator}$name';

  group('FileRotation time validation', () {
    test('rejects non-positive time periods and maxFiles', () {
      expect(
        () => FileRotation.time(period: Duration.zero),
        throwsArgumentError,
      );
      expect(
        () => FileRotation.time(period: const Duration(microseconds: -1)),
        throwsArgumentError,
      );
      expect(
        () => FileRotation.time(
          period: const Duration(microseconds: 1),
          maxFiles: 0,
        ),
        throwsArgumentError,
      );
    });

    test('rejects non-positive sizeAndTime inputs', () {
      expect(
        () => FileRotation.sizeAndTime(
          maxBytes: 0,
          period: const Duration(seconds: 1),
        ),
        throwsArgumentError,
      );
      expect(
        () => FileRotation.sizeAndTime(maxBytes: 1, period: Duration.zero),
        throwsArgumentError,
      );
      expect(
        () => FileRotation.sizeAndTime(
          maxBytes: 1,
          period: const Duration(seconds: 1),
          maxFiles: 0,
        ),
        throwsArgumentError,
      );
    });
  });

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

  group('time-based rotation', () {
    test(
      'aligned mode rotates at UTC epoch-aligned period boundaries',
      () async {
        final file = File(path('aligned.jsonl'));
        var now = DateTime.utc(2026, 1, 1, 0, 0, 10);
        late FileLogger logger;
        runWithFileLoggerClock(
          clock: () => now,
          body: () {
            logger = FileLogger(
              file.path,
              rotation: FileRotation.time(period: const Duration(minutes: 1)),
            );
          },
        );

        logger.info('before boundary');
        now = DateTime.utc(2026, 1, 1, 0, 0, 59, 999, 999);
        logger.info('still before boundary');

        final backup = File(path('aligned.20260101T000100Z.1.jsonl'));
        expect(backup.existsSync(), isFalse);

        now = DateTime.utc(2026, 1, 1, 0, 1);
        logger.info('at boundary');
        await logger.close();

        expect(backup.existsSync(), isTrue);
        final backupMessages = backup
            .readAsLinesSync()
            .map(
              (line) => (jsonDecode(line) as Map<String, Object?>)['message'],
            )
            .toList();
        final activeMessages = file
            .readAsLinesSync()
            .map(
              (line) => (jsonDecode(line) as Map<String, Object?>)['message'],
            )
            .toList();
        expect(backupMessages, ['before boundary', 'still before boundary']);
        expect(activeMessages, ['at boundary']);
      },
    );

    test(
      'rolling mode anchors at open and re-anchors after rotation',
      () async {
        final file = File(path('rolling.jsonl'));
        var now = DateTime.utc(2026, 1, 1, 0, 0, 10);
        late FileLogger logger;
        runWithFileLoggerClock(
          clock: () => now,
          body: () {
            logger = FileLogger(
              file.path,
              rotation: FileRotation.time(
                period: const Duration(minutes: 1),
                mode: FileTimeRotationMode.rolling,
              ),
            );
          },
        );

        logger.info('first event');
        now = DateTime.utc(2026, 1, 1, 0, 1, 9, 999, 999);
        logger.info('before first rollover');

        final firstBackup = File(path('rolling.20260101T000110Z.1.jsonl'));
        expect(firstBackup.existsSync(), isFalse);

        now = DateTime.utc(2026, 1, 1, 0, 1, 10);
        logger.info('first rollover');
        expect(firstBackup.existsSync(), isTrue);

        now = DateTime.utc(2026, 1, 1, 0, 2, 9, 999, 999);
        logger.info('before second rollover');

        final secondBackup = File(path('rolling.20260101T000210Z.1.jsonl'));
        expect(secondBackup.existsSync(), isFalse);

        now = DateTime.utc(2026, 1, 1, 0, 2, 10);
        logger.info('second rollover');
        await logger.close();

        List<Object?> messages(File artifact) => artifact
            .readAsLinesSync()
            .map(
              (line) => (jsonDecode(line) as Map<String, Object?>)['message'],
            )
            .toList();
        expect(messages(firstBackup), ['first event', 'before first rollover']);
        expect(messages(secondBackup), [
          'first rollover',
          'before second rollover',
        ]);
        expect(messages(file), ['second rollover']);
      },
    );

    test('hybrid backup sequences disambiguate rotations and retention removes oldest backups', () async {
      final file = File(path('sequence.jsonl'));
      var now = DateTime.utc(2026, 1, 1);
      late FileLogger logger;
      runWithFileLoggerClock(
        clock: () => now,
        body: () {
          logger = FileLogger(
            file.path,
            rotation: FileRotation.time(
              period: const Duration(microseconds: 1),
              mode: FileTimeRotationMode.rolling,
              maxFiles: 2,
            ),
          );
        },
      );

      logger.info('rotation 0');
      for (var index = 1; index <= 5; index++) {
        now = now.add(const Duration(microseconds: 1));
        logger.info('rotation $index');
      }
      await logger.close();

      const prefix = 'sequence.20260101T000000Z.';
      expect(File(path('${prefix}1.jsonl')).existsSync(), isFalse);
      expect(File(path('${prefix}2.jsonl')).existsSync(), isFalse);
      expect(File(path('${prefix}3.jsonl')).existsSync(), isFalse);
      final oldestRetained = File(path('${prefix}4.jsonl'));
      final newestRetained = File(path('${prefix}5.jsonl'));
      expect(oldestRetained.existsSync(), isTrue);
      expect(newestRetained.existsSync(), isTrue);

      Object? message(File artifact) =>
          (jsonDecode(artifact.readAsLinesSync().single)
              as Map<String, Object?>)['message'];
      expect(message(oldestRetained), 'rotation 3');
      expect(message(newestRetained), 'rotation 4');
      expect(message(file), 'rotation 5');
    });

    test(
      'time backup retention removes older timestamps before newer ones',
      () async {
        final file = File(path('timestamp-retention.jsonl'));
        var now = DateTime.utc(2026, 1, 1);
        late FileLogger logger;
        runWithFileLoggerClock(
          clock: () => now,
          body: () {
            logger = FileLogger(
              file.path,
              rotation: FileRotation.time(
                period: const Duration(microseconds: 1),
                mode: FileTimeRotationMode.rolling,
                maxFiles: 2,
              ),
            );
          },
        );

        logger.info('timestamp 0');
        for (var index = 1; index <= 4; index++) {
          now = now.add(const Duration(seconds: 1));
          logger.info('timestamp $index');
        }
        await logger.close();

        expect(
          File(path('timestamp-retention.20260101T000001Z.1.jsonl'))
              .existsSync(),
          isFalse,
        );
        expect(
          File(path('timestamp-retention.20260101T000002Z.1.jsonl'))
              .existsSync(),
          isFalse,
        );
        final oldestRetained = File(
          path('timestamp-retention.20260101T000003Z.1.jsonl'),
        );
        final newestRetained = File(
          path('timestamp-retention.20260101T000004Z.1.jsonl'),
        );
        expect(oldestRetained.existsSync(), isTrue);
        expect(newestRetained.existsSync(), isTrue);
        expect(oldestRetained.readAsStringSync(), contains('timestamp 2'));
        expect(newestRetained.readAsStringSync(), contains('timestamp 3'));
        expect(file.readAsStringSync(), contains('timestamp 4'));
      },
    );

    test('time passing alone does not rotate before the next write', () async {
      final file = File(path('write-triggered.jsonl'));
      var now = DateTime.utc(2026, 1, 1);
      late FileLogger logger;
      runWithFileLoggerClock(
        clock: () => now,
        body: () {
          logger = FileLogger(
            file.path,
            rotation: FileRotation.time(
              period: const Duration(seconds: 1),
              mode: FileTimeRotationMode.rolling,
            ),
          );
        },
      );

      logger.info('before rollover');
      now = now.add(const Duration(seconds: 2));

      final backup = File(path('write-triggered.20260101T000002Z.1.jsonl'));
      expect(backup.existsSync(), isFalse);

      logger.info('after rollover');
      await logger.close();

      expect(backup.existsSync(), isTrue);
      expect(backup.readAsStringSync(), contains('before rollover'));
      expect(file.readAsStringSync(), contains('after rollover'));
    });

    test('sizeAndTime rotates for size using hybrid backup names', () async {
      final file = File(path('hybrid-size.jsonl'));
      var now = DateTime.utc(2026, 1, 1);
      late FileLogger logger;
      runWithFileLoggerClock(
        clock: () => now,
        body: () {
          logger = FileLogger(
            file.path,
            rotation: FileRotation.sizeAndTime(
              maxBytes: 150,
              period: const Duration(hours: 1),
              mode: FileTimeRotationMode.rolling,
            ),
          );
        },
      );

      logger.info('first event');
      logger.info('second event');
      await logger.close();

      final backup = File(path('hybrid-size.20260101T000000Z.1.jsonl'));
      expect(backup.existsSync(), isTrue);
      expect(File(path('hybrid-size.1.jsonl')).existsSync(), isFalse);
      expect(backup.readAsStringSync(), contains('first event'));
      expect(backup.readAsStringSync(), isNot(contains('second event')));
      expect(file.readAsStringSync(), contains('second event'));
      expect(file.readAsStringSync(), isNot(contains('first event')));
    });

    test(
      'sizeAndTime checks time before dropping an oversized event',
      () async {
        final file = File(path('time-first.jsonl'));
        final errors = <Object>[];
        var now = DateTime.utc(2026, 1, 1);
        late FileLogger logger;
        runWithFileLoggerClock(
          clock: () => now,
          body: () {
            logger = FileLogger(
              file.path,
              rotation: FileRotation.sizeAndTime(
                maxBytes: 200,
                period: const Duration(seconds: 1),
                mode: FileTimeRotationMode.rolling,
              ),
              onError: (error, stackTrace) => errors.add(error),
            );
          },
        );

        logger.info('small enough');
        now = now.add(const Duration(seconds: 2));
        logger.info('x' * 500);
        await logger.close();

        final backup = File(path('time-first.20260101T000002Z.1.jsonl'));
        expect(errors, hasLength(1));
        expect(errors.single.toString(), contains('exceeding'));
        expect(backup.existsSync(), isTrue);
        expect(backup.readAsStringSync(), contains('small enough'));
        expect(file.readAsStringSync(), isEmpty);
      },
    );

    test(
      'time rotation keeps complete pretty JSON values in both artifacts',
      () async {
        final file = File(path('time-pretty.json'));
        var now = DateTime.utc(2026, 1, 1);
        late FileLogger logger;
        runWithFileLoggerClock(
          clock: () => now,
          body: () {
            logger = FileLogger(
              file.path,
              jsonIndent: 2,
              rotation: FileRotation.time(
                period: const Duration(seconds: 1),
                mode: FileTimeRotationMode.rolling,
              ),
            );
          },
        );

        logger.info('pretty before');
        now = now.add(const Duration(seconds: 2));
        logger.info('pretty after');
        await logger.close();

        final backupText = File(path('time-pretty.20260101T000002Z.1.json'))
            .readAsStringSync();
        final activeText = file.readAsStringSync();
        expect(backupText, endsWith('\n}\n'));
        expect(activeText, endsWith('\n}\n'));
        expect(backupText, contains('pretty before'));
        expect(backupText, isNot(contains('pretty after')));
        expect(activeText, contains('pretty after'));
        expect(activeText, isNot(contains('pretty before')));
      },
    );

    test(
      'time rotation preserves valid artifacts for every file format',
      () async {
        final factories = <String, FileLogger Function(String, FileRotation)>{
          'text': (filePath, rotation) =>
              FileLogger.text(filePath, rotation: rotation),
          'logfmt': (filePath, rotation) =>
              FileLogger.logfmt(filePath, rotation: rotation),
          'yaml': (filePath, rotation) =>
              FileLogger.yaml(filePath, rotation: rotation),
          'toml': (filePath, rotation) =>
              FileLogger.toml(filePath, rotation: rotation),
          'mace': (filePath, rotation) =>
              FileLogger.mace(filePath, rotation: rotation),
        };

        for (final entry in factories.entries) {
          final format = entry.key;
          final file = File(path('time-$format.out'));
          var now = DateTime.utc(2026, 1, 1);
          late FileLogger logger;
          runWithFileLoggerClock(
            clock: () => now,
            body: () {
              logger = entry.value(
                file.path,
                FileRotation.time(
                  period: const Duration(seconds: 1),
                  mode: FileTimeRotationMode.rolling,
                ),
              );
            },
          );

          logger.info('$format before');
          now = now.add(const Duration(seconds: 1));
          logger.info('$format after');
          await logger.close();

          final backup = File(path('time-$format.20260101T000001Z.1.out'));
          expect(backup.existsSync(), isTrue, reason: format);
          final backupText = backup.readAsStringSync();
          final activeText = file.readAsStringSync();
          expect(backupText, contains('$format before'), reason: format);
          expect(backupText, isNot(contains('$format after')), reason: format);
          expect(activeText, contains('$format after'), reason: format);
          expect(activeText, isNot(contains('$format before')), reason: format);

          if (format == 'yaml') {
            expect(loadYamlStream(backupText), hasLength(1));
            expect(loadYamlStream(activeText), hasLength(1));
          } else if (format == 'toml') {
            for (final text in [backupText, activeText]) {
              final events = TomlDocument.parse(text).toMap()['event']! as List;
              expect(events, hasLength(1));
            }
          } else if (format == 'mace') {
            expect(
              (await mace.transform(backupText))['message'],
              'mace before',
            );
            expect((await mace.transform(activeText))['message'], 'mace after');
          }
        }
      },
    );

    test(
      'time rotation names extensionless backups before the sequence suffix',
      () async {
        final file = File(path('applog'));
        var now = DateTime.utc(2026, 1, 1);
        late FileLogger logger;
        runWithFileLoggerClock(
          clock: () => now,
          body: () {
            logger = FileLogger(
              file.path,
              rotation: FileRotation.time(
                period: const Duration(seconds: 1),
                mode: FileTimeRotationMode.rolling,
              ),
            );
          },
        );

        logger.info('before');
        now = now.add(const Duration(seconds: 1));
        logger.info('after');
        await logger.close();

        final backup = File(path('applog.20260101T000001Z.1'));
        expect(backup.existsSync(), isTrue);
        expect(backup.readAsStringSync(), contains('before'));
        expect(file.readAsStringSync(), contains('after'));
      },
    );
  });
}
