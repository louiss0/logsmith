import 'dart:io';
import 'dart:math';

import 'package:logsmith/logsmith.dart';
import 'package:test/test.dart';

import '../example/showcase/border_content.dart';
import '../example/showcase/generate.dart';

void main() {
  test('border sizes cover a sentence and one through five paragraphs', () {
    final sizes = borderSizes(Random(42), 25);
    expect(sizes, hasLength(25));
    expect(sizes.toSet(), {0, 1, 2, 3, 4, 5});
    expect(sizes, isNot(orderedEquals(List.generate(25, (i) => i % 6))));
  });

  test('border messages have the requested paragraphs and bounded lines', () {
    final random = Random(42);
    final sentence = borderMessage(random, 0);
    expect(sentence, isNot(contains('\n')));
    expect(sentence.split('.').where((part) => part.isNotEmpty), hasLength(1));
    for (var count = 1; count <= 5; count++) {
      final message = borderMessage(random, count);
      expect(message.split('\n\n'), hasLength(count));
      expect(message.split('\n').every((line) => line.length <= 64), isTrue);
    }
  });

  test(
    'generator emits runnable Dart examples that use the real API',
    () async {
      final directory = await Directory.systemTemp.createTemp('showcase-dart-');
      addTearDown(() => directory.delete(recursive: true));

      final expected =
          Themes.all.length * 4 +
          BorderTheme.values.length +
          LoggerKind.values.length +
          2;
      expect(await generateExamples(directory), expected);

      final border = File.fromUri(
        directory.uri.resolve('borders/rounded.dart'),
      );
      final borderSource = await border.readAsString();
      expect(
        borderSource,
        contains("import 'package:logsmith/logsmith.dart';"),
      );
      expect(borderSource, contains('BorderTheme.rounded'));
      expect(borderSource, contains('Logger.boxed'));
      expect(borderSource, contains('emitter.text(record, theme: theme)'));
      expect(borderSource, isNot(contains('writeln(\'╭')));

      final json = File.fromUri(
        directory.uri.resolve('json/catppuccin_mocha.dart'),
      );
      final jsonSource = await json.readAsString();
      expect(jsonSource, contains('Themes.catppuccinMocha'));
      expect(jsonSource, contains('emitter.json(record, indent: 2)'));
      expect(jsonSource, contains("import '../../syntax_highlight.dart';"));
      expect(jsonSource, contains("highlightConfig(data, 'json', theme)"));
      expect(jsonSource, contains('Record showcaseRecord()'));

      final index = File.fromUri(directory.uri.resolve('index.dart'));
      final indexSource = await index.readAsString();
      expect(indexSource, contains("import 'borders/rounded.dart'"));
      expect(indexSource, contains("'json/catppuccin-mocha'"));

      final ansiFiles = directory
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.ansi'));
      expect(ansiFiles, isEmpty);
    },
  );

  test('generated Dart filenames are lower-case with underscores', () {
    expect(dartName('singleLine'), 'single_line');
    expect(
      dartName('base16-gruvbox-dark-medium'),
      'base16_gruvbox_dark_medium',
    );
  });
}
