import 'dart:convert';

import 'package:logsmith/logsmith.dart';
import 'package:mace_dart/mace_dart.dart' as mace;
import 'package:test/test.dart';

void main() {
  test('showcase-shaped Mace data remains native-parseable', () async {
    const emitter = Emitter();
    final record = Record(
      time: DateTime.utc(2026, 11, 25, 14, 30),
      name: 'showcase',
      kind: LoggerKind.boxed,
      level: Level.success,
      message: 'Deployment complete\nAll health checks passed',
      attrs: {
        'version': '1.0.0',
        'status': 200,
        'healthy': true,
        'elapsed': const Duration(milliseconds: 42),
        'regions': ['eu-west', 'us-east'],
        'service': {'name': 'api', 'replicas': 3},
      },
    );

    final expected = jsonDecode(emitter.json(record));
    expect(await mace.transform(emitter.mace(record)), expected);
  });
}
