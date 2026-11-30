import 'dart:convert';
import 'dart:io';

import 'package:logsmith/logsmith.dart';
import 'package:mace_dart/mace_dart.dart' as mace;
import 'package:test/test.dart';

import 'mace_test.dart' show maceSample;

void main() {
  const emitter = Emitter();

  for (final kind in LoggerKind.values) {
    test('native Mace parse-back for ${kind.name}', () async {
      final record = maceSample(kind);
      expect(
        await mace.transform(emitter.mace(record)),
        jsonDecode(emitter.json(record)),
      );
    });

    test('native Mace preserves escaped strings for ${kind.name}', () async {
      final record = Record(
        time: DateTime.utc(2026),
        level: Level.info,
        kind: kind,
        message: 'hello\nworld "quoted" \\ tab\t dollar \$(literal)',
        attrs: {'unicode': 'café 日本語', 'negative': -2.5, 'small': 0.00000015},
      );
      expect(
        await mace.transform(emitter.mace(record)),
        jsonDecode(emitter.json(record)),
      );
    });
  }

  for (final name in ['singleLine', 'multiline', 'boxed', 'hazards']) {
    test('native Mace validates $name golden', () async {
      final source = await File(
        'test/goldens/mace_$name.golden',
      ).readAsString();
      final value = await mace.transform(source);
      expect(value, contains('message'));
    });
  }
}
