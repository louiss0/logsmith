import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('Sentry recipe infrastructure', () {
    test('declares the broad recipe package and floating v9/v10 lanes', () {
      final root = loadYaml(
        File('example/recipes/sentry/pubspec.yaml').readAsStringSync(),
      ) as YamlMap;
      expect(root['name'], 'logsmith_recipe_sentry');
      expect((root['environment'] as YamlMap)['sdk'], '^3.13.2');
      final dependencies = root['dependencies'] as YamlMap;
      expect(dependencies['sentry'], '>=9.30.2 <11.0.0');
      expect((dependencies['logsmith'] as YamlMap)['path'], '../../..');
      expect((root['dev_dependencies'] as YamlMap)['test'], '^1.25.6');

      final v9 = loadYaml(
        File('example/recipes/sentry/lanes/v9/pubspec.yaml').readAsStringSync(),
      ) as YamlMap;
      expect(v9['name'], 'logsmith_recipe_sentry_v9');
      final v9Deps = v9['dependencies'] as YamlMap;
      expect(v9Deps['sentry'], '^9.30.2');
      expect((v9Deps['logsmith'] as YamlMap)['path'], '../../../../..');
      expect((v9Deps['logsmith_recipe_sentry'] as YamlMap)['path'], '../..');
      expect((v9['dev_dependencies'] as YamlMap)['test'], '^1.25.6');

      final v10 = loadYaml(
        File('example/recipes/sentry/lanes/v10/pubspec.yaml')
            .readAsStringSync(),
      ) as YamlMap;
      expect(v10['name'], 'logsmith_recipe_sentry_v10');
      final v10Deps = v10['dependencies'] as YamlMap;
      expect(v10Deps['sentry'], '^10.10.0');
      expect((v10Deps['logsmith'] as YamlMap)['path'], '../../../../..');
      expect((v10Deps['logsmith_recipe_sentry'] as YamlMap)['path'], '../..');
      expect((v10['dev_dependencies'] as YamlMap)['test'], '^1.25.6');
    });

    test('keeps one shared source and behavior tests in both lanes', () {
      final libDir = Directory('example/recipes/sentry/lib');
      final sources = libDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))
          .toList();
      expect(sources.map((file) => file.uri.pathSegments.last).toSet(), {
        'logsmith_recipe_sentry.dart',
        'sentry_recipe.dart',
      });
      expect(
        File('example/recipes/sentry/lanes/v9/lib').existsSync(),
        isFalse,
        reason: 'v9 lane must compile the shared recipe source, not a copy',
      );
      expect(
        File('example/recipes/sentry/lanes/v10/lib').existsSync(),
        isFalse,
        reason: 'v10 lane must compile the shared recipe source, not a copy',
      );

      for (final lane in ['v9', 'v10']) {
        final testFile = File(
          'example/recipes/sentry/lanes/$lane/test/sentry_recipe_test.dart',
        );
        expect(
          testFile.existsSync(),
          isTrue,
          reason: '$lane lane needs controlled behavior tests',
        );
        final source = testFile.readAsStringSync();
        expect(
          source,
          contains(
            "import 'package:logsmith_recipe_sentry/"
            "logsmith_recipe_sentry.dart'",
          ),
        );
        expect(source, contains('FakeStructuredLogSink'));
        expect(source, contains('FakeEventSink'));
        expect(source, contains('FakeBreadcrumbSink'));
      }
    });

    test('keeps both lane behavior test files identical', () {
      final v9 = File(
        'example/recipes/sentry/lanes/v9/test/sentry_recipe_test.dart',
      ).readAsStringSync();
      final v10 = File(
        'example/recipes/sentry/lanes/v10/test/sentry_recipe_test.dart',
      ).readAsStringSync();
      expect(
        v10,
        v9,
        reason:
            'the v9 and v10 lanes must run identical behavior tests so '
            'version-specific drift is caught',
      );
    });

    test('keeps the recipe copyable, portable, and lifecycle-free', () {
      final sources = Directory('example/recipes/sentry/lib')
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
          isNot(contains('Sentry.init(')),
          reason: '${file.path} must not initialize Sentry',
        );
        expect(
          source,
          isNot(contains('Sentry.close(')),
          reason: '${file.path} must not close Sentry',
        );
        expect(
          source,
          isNot(contains('Sentry.flush')),
          reason: '${file.path} must not flush Sentry',
        );
        expect(
          source,
          isNot(contains('extends Integration')),
          reason: '${file.path} must omit canonical Sentry Integration glue',
        );
        expect(
          source,
          isNot(contains('implements Integration')),
          reason: '${file.path} must omit canonical Sentry Integration glue',
        );
      }
      final recipe = File('example/recipes/sentry/lib/sentry_recipe.dart')
          .readAsStringSync();
      expect(recipe, contains("import 'package:logsmith/logsmith_core.dart'"));
      expect(recipe, contains("import 'package:sentry/sentry.dart'"));
      expect(recipe, isNot(contains('package:logsmith/logsmith.dart')));
    });

    test(
      'documents the Sentry recipe and version-aware initialization notes',
      () {
        final readme = File('example/README.md').readAsStringSync();
        for (final phrase in [
          'recipes/sentry/README.md',
          'createSentryLogger',
          'SentryRecipeConfig',
          'Sentry.logger',
          'Sentry.captureEvent',
          'Sentry.addBreadcrumb',
          'logsmith.null_attrs',
          'logsmith.collision_attrs',
          'logsmith.error_type',
          '^9.30.2',
          '^10.10.0',
          'enableLogs',
          'beforeSendLog',
        ]) {
          expect(
            readme,
            contains(phrase),
            reason: 'example/README.md must document $phrase',
          );
        }

        final recipeReadme = File('example/recipes/sentry/README.md');
        expect(recipeReadme.existsSync(), isTrue);
        final content = recipeReadme.readAsStringSync();
        for (final phrase in [
          'createSentryLogger',
          'SentryRecipeConfig',
          'SentryRecipeBridge',
          'StaticSentryStructuredLogSink',
          'StaticSentryEventSink',
          'StaticSentryBreadcrumbSink',
          'sentry 9.30.2',
          'sentry 10.10.0',
          'enableLogs',
          'beforeSendLog',
          'Sentry.close',
          'Sentry.init',
          'logsmith.record',
          'logsmith.null_attrs',
          'logsmith.collision_attrs',
          'logsmith.error_type',
          '<truncated>',
          '<redacted>',
        ]) {
          expect(
            content,
            contains(phrase),
            reason: 'example/recipes/sentry/README.md must document $phrase',
          );
        }

        final recipesReadme = File('example/recipes/README.md')
            .readAsStringSync();
        expect(recipesReadme, contains('sentry/README.md'));
        expect(recipesReadme, contains('lanes/v9/'));
        expect(recipesReadme, contains('lanes/v10/'));
      },
    );
  });
}
