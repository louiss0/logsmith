import 'dart:convert';
import 'dart:io';

import 'package:logsmith/serialization.dart';
import 'package:mace_dart/mace_dart.dart' as mace;
import 'package:test/test.dart';
import 'package:toml/toml.dart';
import 'package:yaml/yaml.dart';

Object? plainYamlValue(Object? value) => switch (value) {
  YamlMap() => {
    for (final entry in value.entries) entry.key: plainYamlValue(entry.value),
  },
  YamlList() => [for (final item in value) plainYamlValue(item)],
  _ => value,
};

void main() {
  final record = Record(
    time: DateTime.utc(2026, 1, 2, 3, 4, 5),
    level: Level.info,
    message: 'invoice charged',
    name: 'billing',
    attrs: {'amount': 19.99},
  );

  group('JsonRecordSerializer', () {
    test(
      'serializes a compact JSON event frame through the advanced import',
      () {
        final serializer = JsonRecordSerializer();

        expect(
          serializer.encode(record),
          '{"level":"INFO","levelValue":0,'
          '"time":"2026-01-02T03:04:05.000Z",'
          '"message":"invoice charged","name":"billing",'
          '"attrs":{"amount":19.99}}\n',
        );
      },
    );
  });

  group('LogfmtRecordSerializer', () {
    test('serializes visual logfmt event frames by default', () {
      final serializer = LogfmtRecordSerializer();
      final newlineRecord = record.copyWith(
        message: 'first\nsecond',
        attrs: {
          'nested': {'count': 2},
          'nothing': null,
        },
      );

      final frame = serializer.encode(newlineRecord);

      expect(frame, startsWith('level=INFO levelValue=0 '));
      expect(frame, contains('message="first\n  │ second"'));
      expect(frame, contains('attrs.nested.count=2'));
      expect(frame, contains('attrs.nothing=null'));
      expect(frame, endsWith('\n'));
    });
  });

  group('TextRecordSerializer', () {
    test('serializes plain single-line text without control sequences', () {
      final serializer = TextRecordSerializer();
      final newlineRecord = record.copyWith(
        message: 'first\nsecond',
        attrs: {
          'note': 'a\nb',
          'link': Uri.parse('https://example.test/receipt'),
        },
      );

      final frame = serializer.encode(newlineRecord);

      expect(frame, startsWith(' INFO  in billing 2026-01-02T03:04:05.000Z '));
      expect(frame, contains(r'first\nsecond'));
      expect(frame, contains(r'note=a\nb'));
      expect(frame, contains('link=https://example.test/receipt'));
      expect(frame, isNot(contains('\x1b')));
      expect(frame, endsWith('\n'));
      expect(frame.substring(0, frame.length - 1), isNot(contains('\n')));
    });
  });

  group('YamlRecordSerializer', () {
    test('serializes concatenable multi-document YAML frames', () {
      final serializer = YamlRecordSerializer();
      final multiline = record.copyWith(
        message: 'first\nsecond',
        attrs: {
          'nothing': null,
          'nested': {'count': 2},
        },
      );

      final source = serializer.encode(multiline) + serializer.encode(record);

      expect(source, startsWith('---\n'));
      expect(source.split('\n---\n'), hasLength(2));
      final documents = loadYamlStream(source)
          .map((document) => plainYamlValue(document)! as Map)
          .toList();
      expect(documents, hasLength(2));
      expect(documents.first['message'], 'first\nsecond');
      expect(documents.first['attrs'], {
        'nothing': null,
        'nested': {'count': 2},
      });
      expect(documents.first['levelValue'], 0);
      expect(documents.last['message'], 'invoice charged');
    });
  });

  group('TomlRecordSerializer', () {
    test('serializes array-of-tables frames into one valid TOML document', () {
      final serializer = TomlRecordSerializer();
      final multiline = record.copyWith(
        message: 'first\nsecond',
        attrs: {
          'nothing': null,
          'nested': {'count': 2, 'missing': null},
        },
      );

      final source = serializer.encode(multiline) + serializer.encode(record);

      expect(source, startsWith('[[event]]\n'));
      final decoded = TomlDocument.parse(source).toMap();
      final events = decoded['event']! as List;
      expect(events, hasLength(2));
      final first = events.first! as Map;
      expect(first['message'], 'first\nsecond');
      expect(first['levelValue'], 0);
      expect(first['attrs'], {
        'nested': {'count': 2},
      });
      expect(events.last, containsPair('message', 'invoice charged'));
    });
  });

  group('MaceRecordSerializer', () {
    test('serializes canonical balanced Mace document frames', () async {
      final serializer = MaceRecordSerializer();
      final multiline = record.copyWith(
        message: 'first\nsecond',
        attrs: {
          'nothing': null,
          'nested': {'count': 2, 'missing': null},
        },
      );

      final source = serializer.encode(multiline) + serializer.encode(record);

      expect(source, startsWith('{\n'));
      expect(source, contains('message: """first\nsecond"""'));
      expect(source, isNot(contains('nothing')));
      final documents = source
          .split('\n}\n')
          .where((part) => part.trim().isNotEmpty)
          .map((part) => '$part\n}')
          .toList();
      expect(documents, hasLength(2));
      final first = await mace.transform(documents.first);
      expect(first['message'], 'first\nsecond');
      expect(first['levelValue'], 0);
      expect(first['attrs'], {
        'nested': {'count': 2},
      });
      final second = await mace.transform(documents.last);
      expect(second['message'], 'invoice charged');
    });
  });

  group('format-specific options', () {
    test('JSON indentation is explicit and nonnegative', () {
      expect(() => JsonRecordSerializer(indent: -1), throwsArgumentError);

      final frame = JsonRecordSerializer(indent: 2).encode(record);

      expect(frame, contains('\n  "level"'));
      expect(frame, endsWith('\n'));
      expect(jsonDecode(frame), isA<Map<String, Object?>>());
    });

    test('logfmt newline modes expose escaped and raw physical framing', () {
      final newlineRecord = record.copyWith(message: 'first\nsecond');

      final escaped = const LogfmtRecordSerializer(
        newlineMode: LogfmtNewlineMode.escaped,
      ).encode(newlineRecord);
      final raw = const LogfmtRecordSerializer(
        newlineMode: LogfmtNewlineMode.raw,
      ).encode(newlineRecord);

      expect(escaped, contains(r'message="first\nsecond"'));
      expect(escaped.substring(0, escaped.length - 1), isNot(contains('\n')));
      expect(raw, contains('message="first\nsecond"'));
      expect(raw, isNot(contains('\n  │ ')));
    });

    test('plain text multiline layout uses visual continuations', () {
      final frame = const TextRecordSerializer(layout: FileTextLayout.multiline)
          .encode(record.copyWith(message: 'first\nsecond'));

      expect(frame, contains('first\n  │ second'));
      expect(frame, contains('\n  │ with\n  │ amount=19.99'));
      expect(frame, isNot(contains('\x1b')));
    });
  });

  group('advanced import surface', () {
    test(
      'exposes the normalized machine schema as a serialization utility',
      () {
        final tree = machineRecordToValueTree(
          record.copyWith(
            attrs: {
              'date': DateTime.utc(2026, 1, 2),
              'duration': const Duration(microseconds: 42),
              'uri': Uri.parse('https://example.test/'),
              'nan': double.nan,
            },
          ),
        );

        expect(tree['level'], 'INFO');
        expect(tree['levelValue'], 0);
        expect(tree['attrs'], {
          'date': '2026-01-02T00:00:00.000Z',
          'duration': 42,
          'uri': 'https://example.test/',
          'nan': 'NaN',
        });
      },
    );

    test(
      'does not export pipeline, sink, routing, probe, or delivery machinery',
      () async {
        final dir = Directory('.serialization_export_probe_$pid')..createSync();
        try {
          final file = File(
            '${dir.path}${Platform.pathSeparator}forbidden.dart',
          );
          file.writeAsStringSync("""
import 'package:logsmith/serialization.dart';

void main() {
  Handler? handler;
  StreamPolicy? policy;
  FileSink? fileSink;
  RotatingFileSink? rotatingFileSink;
  AnsiSink? ansiSink;
  RecordAwareSink? recordAwareSink;
  AsyncHandler? asyncHandler;
  Emitter? emitter;
  TerminalLogger? terminalLogger;
  MachineLogger? machineLogger;
  FileLogger? fileLogger;
  CallbackLogger? callbackLogger;
  CompositeLogger? compositeLogger;
  AsyncLogger? asyncLogger;
  final terminalProbe = runWithTerminalLoggerSinks;
  final machineDelivery = runWithMachineLoggerSinks;
  final fileClock = runWithFileLoggerClock;
  print('\$handler\$policy\$fileSink\$rotatingFileSink\$ansiSink'
      '\$recordAwareSink\$asyncHandler\$emitter'
      '\$terminalLogger\$machineLogger\$fileLogger\$callbackLogger'
      '\$compositeLogger\$asyncLogger'
      '\$terminalProbe\$machineDelivery\$fileClock');
}
""");

          final result = await Process.run('dart', ['analyze', file.path]);
          final output = '${result.stdout}\n${result.stderr}';

          expect(result.exitCode, isNot(0));
          for (final symbol in [
            'Handler',
            'StreamPolicy',
            'FileSink',
            'RotatingFileSink',
            'AnsiSink',
            'RecordAwareSink',
            'AsyncHandler',
            'Emitter',
            'TerminalLogger',
            'MachineLogger',
            'FileLogger',
            'CallbackLogger',
            'CompositeLogger',
            'AsyncLogger',
          ]) {
            expect(output, contains("Undefined class '$symbol'"));
          }
          for (final symbol in [
            'runWithTerminalLoggerSinks',
            'runWithMachineLoggerSinks',
            'runWithFileLoggerClock',
          ]) {
            expect(output, contains("Undefined name '$symbol'"));
          }
        } finally {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        }
      },
    );
  });
}
