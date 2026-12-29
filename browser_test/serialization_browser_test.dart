@TestOn('browser')
library;

import 'dart:convert';

import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith/serialization.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  final record = Record(
    time: DateTime.utc(2026, 1, 2, 3, 4, 5),
    level: Level.info,
    message: 'invoice charged',
    name: 'billing',
    attrs: {'amount': 19.99},
  );
  final multiline = record.copyWith(
    message: 'first\nsecond',
    attrs: {
      'nothing': null,
      'nested': {'count': 2, 'missing': null},
    },
  );

  group('JsonRecordSerializer in browser runtimes', () {
    test('emits one compact newline-terminated JSON frame', () {
      expect(
        JsonRecordSerializer().encode(record),
        '{"level":"INFO","levelValue":0,'
        '"time":"2026-01-02T03:04:05.000Z",'
        '"message":"invoice charged","name":"billing",'
        '"attrs":{"amount":19.99}}\n',
      );
    });

    test(
      'supports explicit pretty-print indentation and rejects negatives',
      () {
        expect(() => JsonRecordSerializer(indent: -1), throwsArgumentError);

        final frame = JsonRecordSerializer(indent: 2).encode(record);

        expect(frame, contains('\n  "level"'));
        expect(frame, endsWith('\n'));
        final decoded = jsonDecode(frame) as Map<String, Object?>;
        expect(decoded['message'], 'invoice charged');
      },
    );

    test('serializes IsolateIdentity as structured data', () {
      final withIsolate = record.copyWith(
        isolate: const IsolateIdentity(
          id: 7,
          vmId: 'isolates/7',
          name: 'worker',
        ),
      );

      final decoded = jsonDecode(
        JsonRecordSerializer().encode(withIsolate),
      ) as Map<String, Object?>;

      expect(decoded['isolate'], {
        'id': 7,
        'vmId': 'isolates/7',
        'name': 'worker',
      });
    });
  });

  group('LogfmtRecordSerializer in browser runtimes', () {
    test('emits visual logfmt frames with dotted flattening', () {
      final frame = const LogfmtRecordSerializer().encode(multiline);

      expect(frame, startsWith('level=INFO levelValue=0 '));
      expect(frame, contains('message="first\n  │ second"'));
      expect(frame, contains('attrs.nested.count=2'));
      expect(frame, contains('attrs.nothing=null'));
      expect(frame, contains('attrs.nested.missing=null'));
      expect(frame, endsWith('\n'));
    });

    test('supports escaped and raw newline modes', () {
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
  });

  group('TextRecordSerializer in browser runtimes', () {
    test('emits plain single-line text without control sequences', () {
      final frame = const TextRecordSerializer().encode(
        multiline.copyWith(
          attrs: {
            'note': 'a\nb',
            'link': Uri.parse('https://example.test/receipt'),
          },
        ),
      );

      expect(frame, startsWith(' INFO  in billing 2026-01-02T03:04:05.000Z '));
      expect(frame, contains(r'first\nsecond'));
      expect(frame, contains(r'note=a\nb'));
      expect(frame, contains('link=https://example.test/receipt'));
      expect(frame, isNot(contains('\x1b')));
      expect(frame, endsWith('\n'));
      expect(frame.substring(0, frame.length - 1), isNot(contains('\n')));
    });

    test('supports multiline layout with visual continuations', () {
      final frame = const TextRecordSerializer(layout: FileTextLayout.multiline)
          .encode(multiline);

      expect(frame, contains('first\n  │ second'));
      expect(frame, contains('\n  │ with\n  │ nothing=null'));
      expect(frame, contains('\n  │ nested.count=2'));
      expect(frame, isNot(contains('\x1b')));
      expect(frame, endsWith('\n'));
    });
  });

  group('YamlRecordSerializer in browser runtimes', () {
    test('emits concatenable multi-document YAML frames', () {
      final serializer = const YamlRecordSerializer();
      final source = serializer.encode(multiline) + serializer.encode(record);

      expect(source, startsWith('---\n'));
      expect(source.split('\n---\n'), hasLength(2));

      final first = serializer.encode(multiline);
      expect(first, startsWith('---\n'));
      expect(first, contains('message: |-\n  first\n  second'));
      expect(first, contains('nothing: null'));
      expect(first, contains('nested:\n    count: 2\n    missing: null'));
      expect(first, endsWith('\n'));
    });
  });

  group('TomlRecordSerializer in browser runtimes', () {
    test('emits array-of-tables frames and omits nulls recursively', () {
      final serializer = const TomlRecordSerializer();
      final source = serializer.encode(multiline) + serializer.encode(record);

      expect(source, startsWith('[[event]]\n'));
      expect(source.split('[[event]]'), hasLength(3));
      expect(source, isNot(contains('nothing')));
      expect(source, isNot(contains('missing')));

      final first = serializer.encode(multiline);
      expect(first, startsWith('[[event]]\n'));
      expect(first, contains('level = \'INFO\''));
      expect(first, contains('levelValue = 0'));
      expect(first, contains("message = '''\nfirst\nsecond'''"));
      expect(first, contains('[event.attrs.nested]\ncount = 2'));
      expect(first, endsWith('\n'));
    });
  });

  group('MaceRecordSerializer in browser runtimes', () {
    test('emits canonical multiline balanced document frames', () {
      final serializer = const MaceRecordSerializer();
      final source = serializer.encode(multiline) + serializer.encode(record);

      expect(source, startsWith('{\n'));
      expect(source, contains('message: """first\nsecond"""'));
      expect(source, isNot(contains('nothing')));
      expect(source, isNot(contains('missing')));
      expect(
        source.split('\n}\n').where((part) => part.trim().isNotEmpty),
        hasLength(2),
      );

      final first = serializer.encode(multiline);
      expect(first, startsWith('{\n'));
      expect(
        first,
        contains('attrs: {\n    nested: {\n      count: 2\n    }\n  }'),
      );
      expect(first, contains('level: "INFO"'));
      expect(first, endsWith('\n}\n'));
    });
  });

  group('serialization utilities in browser runtimes', () {
    test('machineRecordToValueTree normalizes closed-set values', () {
      final tree = machineRecordToValueTree(
        record.copyWith(
          attrs: {
            'date': DateTime.utc(2026, 1, 2),
            'duration': const Duration(microseconds: 42),
            'uri': Uri.parse('https://example.test/'),
            'nan': double.nan,
            'nothing': null,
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
        'nothing': null,
      });
    });

    test('RecordSerializer seam works with SinkLogger in browser runtimes', () {
      final primary = RecordingSink();
      final errors = RecordingSink();
      final log = SinkLogger(
        primary,
        errorSink: errors,
        serializer: JsonRecordSerializer(),
        name: 'sink',
      );

      log.info('accepted', attrs: {'ok': true});
      log.warning('routed');

      expect(primary.writes, hasLength(1));
      expect(errors.writes, hasLength(1));
      final accepted =
          jsonDecode(primary.writes.single) as Map<String, Object?>;
      final routed = jsonDecode(errors.writes.single) as Map<String, Object?>;
      expect(accepted['message'], 'accepted');
      expect(accepted['attrs'], {'ok': true});
      expect(routed['level'], 'WARN');
      expect(routed['message'], 'routed');
    });

    test('portable core RecordSerializer seam accepts any implementation', () {
      final primary = RecordingSink();
      final log = SinkLogger(primary, serializer: const LineSerializer());

      log.info('seam');

      expect(primary.writes, ['INFO seam\n']);
    });
  });
}
