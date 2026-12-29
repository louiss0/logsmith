import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('package:http recipe infrastructure', () {
    test('declares the exact tested dependency lane', () {
      final pubspec = loadYaml(
        File('example/recipes/http/pubspec.yaml').readAsStringSync(),
      );
      expect(pubspec, isA<YamlMap>());
      final root = pubspec as YamlMap;
      expect(root['name'], 'logsmith_recipe_http');
      final environment = root['environment'] as YamlMap;
      expect(environment['sdk'], '^3.13.2');
      final dependencies = root['dependencies'] as YamlMap;
      expect(dependencies['http'], '1.7.0');
      final logsmith = dependencies['logsmith'] as YamlMap;
      expect(logsmith['path'], '../../..');
      final devDependencies = root['dev_dependencies'] as YamlMap;
      expect(devDependencies['test'], '^1.25.6');
    });

    test('keeps copied shared files identical to their canonical source', () {
      for (final file in [
        'debug_payload_encoder.dart',
        'http_recipe_support.dart',
      ]) {
        final canonical = File('example/recipes/shared/$file')
            .readAsStringSync();
        final copy = File('example/recipes/http/lib/$file').readAsStringSync();
        expect(
          copy,
          canonical,
          reason: 'example/recipes/http/lib/$file must match the shared copy',
        );
      }
    });

    test('keeps the HTTP adapter portable and free of native imports', () {
      final sources = Directory('example/recipes/http/lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))
          .toList();
      expect(sources, isNotEmpty);
      for (final file in sources) {
        final source = file.readAsStringSync();
        expect(
          source,
          isNot(contains("import 'dart:io'")),
          reason: '${file.path} must stay portable',
        );
        expect(
          source,
          isNot(contains('runWithClient')),
          reason: '${file.path} must compose explicitly, not via runWithClient',
        );
      }
      final support = File('example/recipes/http/lib/http_recipe_support.dart')
          .readAsStringSync();
      expect(support, isNot(contains('package:http')));
      expect(support, isNot(contains('package:dio')));
    });

    test('links the HTTP recipe from the canonical recipe documentation', () {
      final readme = File('example/README.md').readAsStringSync();
      for (final phrase in [
        'recipes/http/README.md',
        'LoggingHttpClient',
        'DebugLoggingHttpClient',
        'http_recipe_support.dart',
      ]) {
        expect(
          readme,
          contains(phrase),
          reason: 'example/README.md must document $phrase',
        );
      }
      final recipeReadme = File('example/recipes/http/README.md');
      expect(recipeReadme.existsSync(), isTrue);
      final content = recipeReadme.readAsStringSync();
      for (final phrase in [
        'LoggingHttpClient',
        'DebugLoggingHttpClient',
        'http_recipe_support.dart',
        'debug_payload_encoder.dart',
        'http: 1.7.0',
      ]) {
        expect(
          content,
          contains(phrase),
          reason: 'example/recipes/http/README.md must document $phrase',
        );
      }
    });
  });
}
