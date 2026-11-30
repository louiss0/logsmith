import 'dart:convert';

import 'package:logsmith/logsmith.dart';
import 'package:test/test.dart';
import 'package:toml/toml.dart';
import 'package:yaml/yaml.dart';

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

/// Normalizes YAML-decoded nodes (YamlMap/YamlList) to plain Dart values.
Object? plain(Object? value) => switch (value) {
  YamlMap() => {
    for (final entry in value.entries) entry.key: plain(entry.value),
  },
  YamlList() => [for (final item in value) plain(item)],
  _ => value,
};

void main() {
  const emitter = Emitter();

  group('yaml', () {
    test('singleLine golden escapes newlines as quoted scalars', () {
      expect(
        emitter.yaml(sample(LoggerKind.singleLine)),
        'level: "INFO"\n'
        'time: "2026-01-01T00:00:00.000Z"\n'
        r'message: "hello\\nworld"'
        '\n'
        'name: "service"\n'
        'attrs:\n'
        '  nested:\n'
        '    count: 2\n'
        '    ok: true\n'
        '  items:\n'
        '    - null\n'
        '    - "https://example.com"\n'
        '  date: "2025-01-01T00:00:00.000Z"\n'
        '  elapsed: 1500\n'
        r'  quote: "a=\"b\""'
        '\n'
        'error: "bad thing"\n'
        r'stackTrace: "frame\\nnext"'
        '\n'
        'caller: "main:1"\n',
      );
    });

    for (final kind in [LoggerKind.multiline, LoggerKind.boxed]) {
      test('$kind golden uses block scalars', () {
        expect(
          emitter.yaml(sample(kind)),
          'level: "INFO"\n'
          'time: "2026-01-01T00:00:00.000Z"\n'
          'message: |-\n'
          '  hello\n'
          '  world\n'
          'name: "service"\n'
          'attrs:\n'
          '  nested:\n'
          '    count: 2\n'
          '    ok: true\n'
          '  items:\n'
          '    - null\n'
          '    - "https://example.com"\n'
          '  date: "2025-01-01T00:00:00.000Z"\n'
          '  elapsed: 1500\n'
          r'  quote: "a=\"b\""'
          '\n'
          'error: "bad thing"\n'
          'stackTrace: |-\n'
          '  frame\n'
          '  next\n'
          'caller: "main:1"\n',
        );
      });
    }

    for (final kind in LoggerKind.values) {
      test('parse-back for $kind', () {
        final decoded = plain(loadYaml(emitter.yaml(sample(kind))))! as Map;
        final escaped = kind == LoggerKind.singleLine;
        expect(decoded['level'], 'INFO');
        expect(decoded['time'], '2026-01-01T00:00:00.000Z');
        expect(decoded['message'], escaped ? r'hello\nworld' : 'hello\nworld');
        expect(decoded['name'], 'service');
        expect(decoded['stackTrace'], escaped ? r'frame\nnext' : 'frame\nnext');
        expect(decoded['caller'], 'main:1');
        expect(decoded['error'], 'bad thing');
        expect(decoded['attrs'], {
          'nested': {'count': 2, 'ok': true},
          'items': [null, 'https://example.com'],
          'date': '2025-01-01T00:00:00.000Z',
          'elapsed': 1500,
          'quote': 'a="b"',
        });
      });
    }

    test('minimal record emits only present fields', () {
      final record = Record(
        time: DateTime.utc(2026),
        level: Level.info,
        message: 'ok',
        kind: LoggerKind.multiline,
      );
      final decoded = plain(loadYaml(emitter.yaml(record)));
      expect(decoded, {
        'level': 'INFO',
        'time': '2026-01-01T00:00:00.000Z',
        'message': 'ok',
        'attrs': <String, Object?>{},
      });
    });

    test('parse-back preserves multiline string edge cases', () {
      const values = [
        'line\n',
        'line\n\n',
        '\nleading',
        'space  \n  indented',
        'bell\u0007',
        'quotes "and" \\ slashes\nnext',
      ];
      for (final value in values) {
        final record = Record(
          time: DateTime.utc(2026),
          level: Level.info,
          message: value,
          kind: LoggerKind.multiline,
        );
        final decoded = plain(loadYaml(emitter.yaml(record)))! as Map;
        expect(
          decoded['message'],
          value,
          reason: 'value: ${jsonEncode(value)}',
        );
      }
    });

    test('parse-back preserves YAML line-break and control characters', () {
      const values = [
        'a\r\nb',
        'x\u0085y\nz',
        'x\u2028y\nz',
        'x\u2029y\nz',
        'delete\u007f\nnext',
        'c1\u009f\nnext',
      ];
      for (final value in values) {
        final record = Record(
          time: DateTime.utc(2026),
          level: Level.info,
          message: value,
          kind: LoggerKind.multiline,
        );
        final decoded = plain(loadYaml(emitter.yaml(record)))! as Map;
        expect(
          decoded['message'],
          value,
          reason: 'value code units: ${value.codeUnits}',
        );
      }
    });

    test('parse-back preserves string keys requiring YAML quoting', () {
      final attrs = {
        'true': 1,
        'null': 2,
        '123': 3,
        '#hash': 4,
        '': 5,
        'sp ace': 6,
        'a:b': 7,
        'line\nkey': 8,
        'nel\u0085key': 9,
        'control\u0001key': 10,
      };
      final record = Record(
        time: DateTime.utc(2026),
        level: Level.info,
        message: 'keys',
        attrs: attrs,
        kind: LoggerKind.singleLine,
      );

      final decoded = plain(loadYaml(emitter.yaml(record)))! as Map;

      expect(decoded['attrs'], attrs);
    });

    test('parse-back preserves nested collection shapes', () {
      final attrs = {
        'nestedLists': [
          ['a', 'b'],
          ['c'],
        ],
        'mapsInList': [
          {'a': 1, 'b': 2},
          {'c': 3},
        ],
        'multilineItems': ['a\nb', 'c'],
        'empty': {'map': <String, Object?>{}, 'list': <Object?>[]},
      };
      final record = Record(
        time: DateTime.utc(2026),
        level: Level.info,
        message: 'shapes',
        attrs: attrs,
        kind: LoggerKind.multiline,
      );

      final decoded = plain(loadYaml(emitter.yaml(record)))! as Map;

      expect(decoded['attrs'], attrs);
    });
  });

  group('toml', () {
    test('singleLine golden escapes newlines in literal strings', () {
      expect(
        emitter.toml(sample(LoggerKind.singleLine)),
        "level = 'INFO'\n"
        "time = '2026-01-01T00:00:00.000Z'\n"
        r"message = 'hello\nworld'"
        '\n'
        "name = 'service'\n"
        "error = 'bad thing'\n"
        r"stackTrace = 'frame\nnext'"
        '\n'
        "caller = 'main:1'\n"
        '\n'
        '[attrs]\n'
        "items = ['https://example.com']\n"
        "date = '2025-01-01T00:00:00.000Z'\n"
        'elapsed = 1500\n'
        'quote = \'a="b"\'\n'
        '\n'
        '[attrs.nested]\n'
        'count = 2\n'
        'ok = true\n',
      );
    });

    for (final kind in [LoggerKind.multiline, LoggerKind.boxed]) {
      test('$kind golden uses multiline strings', () {
        expect(
          emitter.toml(sample(kind)),
          "level = 'INFO'\n"
          "time = '2026-01-01T00:00:00.000Z'\n"
          "message = '''\n"
          'hello\n'
          "world'''\n"
          "name = 'service'\n"
          "error = 'bad thing'\n"
          "stackTrace = '''\n"
          'frame\n'
          "next'''\n"
          "caller = 'main:1'\n"
          '\n'
          '[attrs]\n'
          "items = ['https://example.com']\n"
          "date = '2025-01-01T00:00:00.000Z'\n"
          'elapsed = 1500\n'
          'quote = \'a="b"\'\n'
          '\n'
          '[attrs.nested]\n'
          'count = 2\n'
          'ok = true\n',
        );
      });
    }

    for (final kind in LoggerKind.values) {
      test('parse-back for $kind', () {
        final decoded = TomlDocument.parse(emitter.toml(sample(kind))).toMap();
        final escaped = kind == LoggerKind.singleLine;
        expect(decoded['level'], 'INFO');
        expect(decoded['time'], '2026-01-01T00:00:00.000Z');
        expect(decoded['message'], escaped ? r'hello\nworld' : 'hello\nworld');
        expect(decoded['name'], 'service');
        expect(decoded['stackTrace'], escaped ? r'frame\nnext' : 'frame\nnext');
        expect(decoded['caller'], 'main:1');
        expect(decoded['error'], 'bad thing');
        // TOML has no null literal; the null list element is omitted.
        expect(decoded['attrs'], {
          'nested': {'count': 2, 'ok': true},
          'items': ['https://example.com'],
          'date': '2025-01-01T00:00:00.000Z',
          'elapsed': 1500,
          'quote': 'a="b"',
        });
      });
    }

    test('minimal record emits only present fields', () {
      final record = Record(
        time: DateTime.utc(2026),
        level: Level.info,
        message: 'ok',
        kind: LoggerKind.singleLine,
      );
      final decoded = TomlDocument.parse(emitter.toml(record)).toMap();
      expect(decoded, {
        'level': 'INFO',
        'time': '2026-01-01T00:00:00.000Z',
        'message': 'ok',
        'attrs': <String, Object?>{},
      });
    });
  });
}
