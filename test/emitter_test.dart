import 'dart:convert';

import 'package:logsmith/logsmith.dart';
import 'package:test/test.dart';

Record sample(LoggerKind kind) => Record(
  time: DateTime.utc(2026),
  level: Level.info,
  message: 'hello\nworld',
  name: 'service',
  attrs: {
    'nested': {'count': 2, 'ok': true},
    'items': [null, Uri.parse('https://example.com')],
    'date': DateTime.utc(2025),
    'elapsed': const Duration(microseconds: 1500),
    'quote': 'a="b"',
  },
  error: 'bad thing',
  stackTrace: StackTrace.fromString('frame\nnext'),
  caller: 'main:1',
  kind: kind,
);

void main() {
  const emitter = Emitter();
  for (final kind in LoggerKind.values) {
    test('JSON compact golden for $kind', () {
      final String Function(Record) format = emitter.json;
      expect(
        format(sample(kind)),
        r'{"level":"INFO","time":"2026-01-01T00:00:00.000Z","message":"hello\nworld","name":"service","attrs":{"nested":{"count":2,"ok":true},"items":[null,"https://example.com"],"date":"2025-01-01T00:00:00.000Z","elapsed":1500,"quote":"a=\"b\""},"error":"bad thing","stackTrace":"frame\nnext","caller":"main:1"}',
      );
    });
  }

  test('JSON indent golden and absent optional metadata', () {
    final record = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: 'ok',
      kind: LoggerKind.singleLine,
    );
    expect(emitter.json(record, indent: 2), '''{
  "level": "INFO",
  "time": "2026-01-01T00:00:00.000Z",
  "message": "ok",
  "attrs": {}
}''');
    expect(jsonDecode(emitter.json(record)), isA<Map<String, dynamic>>());
    expect(() => emitter.json(record, indent: -1), throwsArgumentError);
  });

  for (final kind in [LoggerKind.singleLine, LoggerKind.multiline]) {
    test('logfmt golden for $kind', () {
      final String Function(Record) format = emitter.logfmt;
      final expected =
          r'level=INFO time=2026-01-01T00:00:00.000Z message="hello\nworld" name=service attrs.nested.count=2 attrs.nested.ok=true attrs.items="[null,\"https://example.com\"]" attrs.date=2025-01-01T00:00:00.000Z attrs.elapsed=1500 attrs.quote="a=\"b\"" error="bad thing" stackTrace="frame\nnext" caller=main:1';
      expect(
        format(sample(kind)),
        kind == LoggerKind.multiline
            ? expected.replaceAll(r'\n', '\n  │ ')
            : expected,
      );
    });
  }

  test(
    'logfmt quotes empty, whitespace, slash and control characters safely',
    () {
      final record = Record(
        time: DateTime.utc(2026),
        level: Level.info,
        message: '',
        kind: LoggerKind.singleLine,
        attrs: {
          'tab': 'a\tb',
          'path': r'C:\tmp',
          'line': 'a\rb',
          'empty': <String, Object?>{},
        },
      );
      expect(
        emitter.logfmt(record),
        r'level=INFO time=2026-01-01T00:00:00.000Z message="" attrs.tab="a\tb" attrs.path="C:\\tmp" attrs.line="a\rb" attrs.empty={}',
      );
    },
  );

  test('multiline preserves literal backslash-n without continuation', () {
    final record = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: r'literal\nvalue',
      kind: LoggerKind.multiline,
    );
    expect(
      emitter.logfmt(record),
      r'level=INFO time=2026-01-01T00:00:00.000Z message="literal\\nvalue"',
    );
  });

  test(
    'recursive normalization preserves nulls and handles nonfinite numbers',
    () {
      final record = Record(
        time: DateTime.utc(2026),
        level: const Level.custom(3, 'NOTICE'),
        message: 'ok',
        kind: LoggerKind.singleLine,
        attrs: {
          'list': [
            {'duration': const Duration(seconds: 1)},
            double.nan,
            double.infinity,
            double.negativeInfinity,
            null,
          ],
          'level': 'not metadata',
        },
      );
      final decoded = jsonDecode(emitter.json(record)) as Map<String, dynamic>;
      expect(decoded['level'], 'NOTICE');
      expect(decoded['attrs'], {
        'list': [
          {'duration': 1000000},
          'NaN',
          'Infinity',
          '-Infinity',
          null,
        ],
        'level': 'not metadata',
      });
    },
  );

  test('structured output normalizes local DateTimes to UTC', () {
    final localTime = DateTime(2026, 3, 4, 5, 6, 7);
    final localAttr = DateTime(2025, 2, 3, 4, 5, 6);
    final record = Record(
      time: localTime,
      level: Level.info,
      message: 'time',
      attrs: {'local': localAttr},
      kind: LoggerKind.singleLine,
    );

    final decoded = jsonDecode(emitter.json(record)) as Map<String, dynamic>;

    expect(decoded['time'], endsWith('Z'));
    expect(decoded['attrs'], {'local': endsWith('Z')});
    expect(
      DateTime.parse(decoded['time']! as String).toUtc(),
      localTime.toUtc(),
    );
    expect(
      DateTime.parse((decoded['attrs']! as Map)['local']! as String).toUtc(),
      localAttr.toUtc(),
    );
  });

  test('supported kinds include boxed', () {
    expect(JsonRecordEncoder.supportedKinds, LoggerKind.values.toSet());
    expect(LogfmtRecordEncoder.supportedKinds, LoggerKind.values.toSet());
  });
}
