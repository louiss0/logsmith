import 'dart:convert';
import 'dart:io';

import 'package:logsmith/logsmith.dart';
import 'package:test/test.dart';
import 'package:toml/toml.dart';
import 'package:yaml/yaml.dart';

// To regenerate, set UPDATE_GOLDENS=1 in the environment and run
// dart test test/golden_test.dart. Review the resulting git diff.
const emitter = Emitter();

Record fixture(LoggerKind kind) => Record(
  time: DateTime.utc(2026, 2, 3, 4, 5, 6),
  level: Level.success,
  name: 'billing',
  message: 'charged\nreceipt ready',
  attrs: {
    'amount': 19.99,
    'paid': true,
    'customer': {'id': 42, 'note': 'hello\nworld'},
    'tags': ['api', 'priority'],
    'quote': 'a="b"',
    'elapsed': const Duration(microseconds: 1500),
    'url': Uri.parse('https://example.com/receipt'),
  },
  caller: 'checkout.dart:12',
  kind: kind,
);

final formats = <String, String Function(Record)>{
  'text': emitter.text,
  'json': emitter.json,
  'yaml': emitter.yaml,
  'toml': emitter.toml,
  'mace': emitter.mace,
  'logfmt': emitter.logfmt,
};

void golden(String name, String actual) {
  final file = File('test/goldens/$name.golden');
  if (Platform.environment['UPDATE_GOLDENS'] == '1') {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(actual);
  }
  expect(file.existsSync(), isTrue, reason: 'Missing ${file.path}');
  // Normalize checkout line endings, not whitespace or record terminators.
  expect(actual, file.readAsStringSync().replaceAll('\r\n', '\n'));
}

void main() {
  for (final kind in LoggerKind.values) {
    for (final format in formats.entries) {
      test('${format.key}/${kind.name} golden', () {
        ColorPolicy.run(const ColorPolicy(forceColor: true), () {
          golden(
            '${format.key}_${kind.name}',
            stripAnsi(format.value(fixture(kind))),
          );
        });
      });
    }

    test('${kind.name} structured parse-back', () {
      final record = fixture(kind);
      final expected = jsonDecode(emitter.json(record)) as Map;
      // YAML/TOML single-line kinds intentionally encode literal \\n.
      Object? escaped(Object? value) => switch (value) {
        String() => value.replaceAll('\n', r'\n'),
        Map() => value.map((k, v) => MapEntry(k, escaped(v))),
        List() => value.map(escaped).toList(),
        _ => value,
      };
      final kindExpected = kind == LoggerKind.singleLine
          ? escaped(expected)
          : expected;
      expect(loadYaml(emitter.yaml(record)), kindExpected);
      expect(TomlDocument.parse(emitter.toml(record)).toMap(), kindExpected);
      expect(jsonDecode(emitter.json(record)), expected);
    });

    test('${kind.name} theme slots stay on their tokens', () {
      const theme = Theme(
        timestamp: Style(italic: true, dim: false),
        message: Style(underline: true, bold: false),
        attrKey: Style(bold: true),
        perKey: {'customer.note': Style(inverse: true)},
      );
      ColorPolicy.run(const ColorPolicy(forceColor: true), () {
        final output = emitter.text(fixture(kind), theme: theme);
        expect(output, contains('\x1b[3m2026-02-03T04:05:06.000Z\x1b[0m'));
        expect(output, contains('\x1b[1mcustomer.note\x1b[0m'));
        expect(output, contains('\x1b[4mcharged\x1b[0m'));
        expect(output, contains('\x1b[7mhello\x1b[0m'));
        if (kind == LoggerKind.singleLine) {
          expect(
            output,
            contains(
              r'\n'
              '\x1b[4mreceipt ready\x1b[0m',
            ),
          );
          expect(
            output,
            contains(
              r'\n'
              '\x1b[7mworld\x1b[0m',
            ),
          );
        }
        golden('text_${kind.name}', stripAnsi(output));
      });
    });
  }

  for (final format in ['json', 'yaml', 'toml', 'mace']) {
    test('$format boxed is frame-free multiline', () {
      expect(
        formats[format]!(fixture(LoggerKind.boxed)),
        formats[format]!(fixture(LoggerKind.multiline)),
      );
    });
  }

  // This is a syntax regression fixture; native parse-back conformance lives
  // in tool/mace_conformance/test/mace_conformance_test.dart.
  test('Mace hazardous values fixture', () {
    golden(
      'mace_hazards',
      emitter.mace(
        Record(
          time: DateTime.utc(2026),
          level: Level.warning,
          message: r'cost $(amount)',
          kind: LoggerKind.singleLine,
          attrs: {
            'user.id': 1,
            'user id': 2,
            'absent': null,
            'items': [1, null, 2],
            'nan': double.nan,
            'infinity': double.infinity,
            'tiny': 1.5e-7,
            'quote': 'a"b\\c\t',
          },
        ),
      ),
    );
  });
}
