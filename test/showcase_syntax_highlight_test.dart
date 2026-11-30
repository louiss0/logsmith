import 'package:logsmith/logsmith.dart';
import 'package:test/test.dart';

import '../example/showcase/samples.dart';
import '../example/showcase/syntax_highlight.dart';

void main() {
  const emitter = Emitter();
  final theme = Themes.catppuccinMocha;

  final sources = <String, String>{
    'json': emitter.json(sample(), indent: 2),
    'toml': emitter.toml(sample()),
    'yaml': emitter.yaml(sample()),
    'mace': emitter.mace(sample()),
  };

  for (final entry in sources.entries) {
    test('${entry.key} highlighter colors tokens without changing text', () {
      ColorPolicy.run(const ColorPolicy(forceColor: true), () {
        final highlighted = highlightConfig(entry.value, entry.key, theme);
        expect(stripAnsi(highlighted), entry.value);
        expect(highlighted, contains('\x1b['));
        expect(highlighted, isNot(entry.value));
      });
    });
  }

  test('highlighter uses theme key, string, number and boolean slots', () {
    ColorPolicy.run(const ColorPolicy(forceColor: true), () {
      final json = highlightConfig(sources['json']!, 'json', theme);
      expect(json, contains(theme.attrKey.apply('"level"')));
      expect(json, contains(theme.value.string.apply('"SUCCESS"')));

      final toml = highlightConfig(sources['toml']!, 'toml', theme);
      expect(toml, contains(theme.attrKey.apply('status')));
      expect(toml, contains(theme.value.number.apply('200')));
      expect(toml, contains(theme.value.boolean.apply('true')));
    });
  });
}
