import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('Dio recipe infrastructure', () {
    test('declares the exact tested dependency lane', () {
      final pubspec = loadYaml(
        File('example/recipes/dio/pubspec.yaml').readAsStringSync(),
      );
      expect(pubspec, isA<YamlMap>());
      final root = pubspec as YamlMap;
      expect(root['name'], 'logsmith_recipe_dio');
      final environment = root['environment'] as YamlMap;
      expect(environment['sdk'], '^3.13.2');
      final dependencies = root['dependencies'] as YamlMap;
      expect(dependencies['dio'], '5.11.1');
      final logsmith = dependencies['logsmith'] as YamlMap;
      expect(logsmith['path'], '../../..');
      final devDependencies = root['dev_dependencies'] as YamlMap;
      expect(devDependencies['test'], '^1.25.6');
    });

    test('keeps recipe dependencies out of the root package', () {
      final pubspec = loadYaml(File('pubspec.yaml').readAsStringSync());
      expect(pubspec, isA<YamlMap>());
      final root = pubspec as YamlMap;
      for (final section in ['dependencies', 'dev_dependencies']) {
        final dependencies = root[section];
        if (dependencies is YamlMap) {
          expect(
            dependencies.containsKey('dio'),
            isFalse,
            reason: 'root $section must not gain dio',
          );
        }
      }
      final analysisOptions = File('analysis_options.yaml').readAsStringSync();
      expect(analysisOptions, contains('example/recipes/dio/**'));
    });

    test('keeps copied shared files identical to their canonical source', () {
      for (final file in [
        'debug_payload_encoder.dart',
        'http_recipe_support.dart',
      ]) {
        final canonical = File('example/recipes/shared/$file')
            .readAsStringSync();
        final copy = File('example/recipes/dio/lib/$file').readAsStringSync();
        expect(
          copy,
          canonical,
          reason: 'example/recipes/dio/lib/$file must match the shared copy',
        );
      }
    });

    test('keeps the Dio adapter portable and free of native imports', () {
      final sources = Directory('example/recipes/dio/lib')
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
          isNot(contains("package:dio/io.dart")),
          reason: '${file.path} must not use the native Dio adapter import',
        );
        expect(
          source,
          isNot(contains("package:dio/browser.dart")),
          reason: '${file.path} must not use the browser Dio adapter import',
        );
      }
      final support = File('example/recipes/dio/lib/http_recipe_support.dart')
          .readAsStringSync();
      expect(support, isNot(contains('package:http')));
      expect(support, isNot(contains('package:dio')));
    });

    test('links the Dio recipe from the canonical recipe documentation', () {
      final readme = File('example/README.md').readAsStringSync();
      for (final phrase in [
        'recipes/dio/README.md',
        'LoggingDioInterceptor',
        'DebugLoggingDioInterceptor',
        'dioHttpExtraKey',
        'dio: 5.11.1',
      ]) {
        expect(
          readme,
          contains(phrase),
          reason: 'example/README.md must document $phrase',
        );
      }
      final recipesReadme = File('example/recipes/README.md')
          .readAsStringSync();
      expect(
        recipesReadme,
        contains('dio/README.md'),
        reason: 'example/recipes/README.md must link the Dio recipe',
      );
      final recipeReadme = File('example/recipes/dio/README.md');
      expect(recipeReadme.existsSync(), isTrue);
      final content = recipeReadme.readAsStringSync();
      for (final phrase in [
        'LoggingDioInterceptor',
        'DebugLoggingDioInterceptor',
        'DioHttpOperationControl',
        'dioHttpExtraKey',
        'http_recipe_support.dart',
        'debug_payload_encoder.dart',
        'dio: 5.11.1',
        'headers_ms',
        'body_ms',
        'before retry',
      ]) {
        expect(
          content,
          contains(phrase),
          reason: 'example/recipes/dio/README.md must document $phrase',
        );
      }
    });
  });
}
