import 'dart:convert';
import 'dart:io';

import 'package:logsmith/logsmith.dart';
import 'package:mace_dart/mace_dart.dart' as mace;
import 'package:test/test.dart';

import '../example/showcase/generate.dart';
import '../example/showcase/samples.dart';

void main() {
  test(
    'every generated Mace theme example uses the real emitter API',
    () async {
      final directory = await Directory.systemTemp.createTemp('mace-showcase-');
      addTearDown(() => directory.delete(recursive: true));
      expect(
        await generateExamples(directory),
        Themes.all.length * 4 +
            BorderTheme.values.length +
            LoggerKind.values.length +
            2,
      );

      final examples = Directory.fromUri(directory.uri.resolve('mace/'));
      final files = examples.listSync().whereType<File>().toList();
      expect(files, hasLength(Themes.all.length));
      expect(files.every((file) => file.path.endsWith('.dart')), isTrue);
      for (final theme in Themes.all) {
        final file = File.fromUri(
          examples.uri.resolve('${dartName(theme.name)}.dart'),
        );
        final source = await file.readAsString();
        expect(source, contains("import 'package:logsmith/logsmith.dart';"));
        expect(source, contains('Themes.${dartIdentifier(theme.name)}'));
        expect(source, contains('emitter.mace(record)'));
        expect(source, contains("highlightConfig(data, 'mace', theme)"));
        expect(source, contains('Record showcaseRecord()'));
      }
    },
  );

  test('the Mace showcase data remains native-parseable', () async {
    final expected = jsonDecode(emitter.json(sample()));
    expect(await mace.transform(emitter.mace(sample())), expected);
  });
}
