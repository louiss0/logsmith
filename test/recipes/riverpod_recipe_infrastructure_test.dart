import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('Riverpod recipe infrastructure', () {
    test('declares the exact tested dependency lane', () {
      final pubspec = loadYaml(
        File('example/recipes/riverpod/pubspec.yaml').readAsStringSync(),
      );
      expect(pubspec, isA<YamlMap>());
      final root = pubspec as YamlMap;
      expect(root['name'], 'logsmith_recipe_riverpod');
      final environment = root['environment'] as YamlMap;
      expect(environment['sdk'], '^3.13.2');
      final dependencies = root['dependencies'] as YamlMap;
      expect(dependencies['riverpod'], '3.5.0');
      final logsmith = dependencies['logsmith'] as YamlMap;
      expect(logsmith['path'], '../../..');
      expect(dependencies.containsKey('flutter'), isFalse);
      expect(dependencies.containsKey('flutter_riverpod'), isFalse);
      final devDependencies = root['dev_dependencies'] as YamlMap;
      expect(devDependencies['test'], '^1.25.6');
    });

    test('keeps core logsmith free of riverpod dependencies', () {
      final pubspec = loadYaml(File('pubspec.yaml').readAsStringSync());
      expect(pubspec, isA<YamlMap>());
      final root = pubspec as YamlMap;
      for (final section in ['dependencies', 'dev_dependencies']) {
        final deps = root[section];
        if (deps is! YamlMap) continue;
        expect(
          deps.containsKey('riverpod'),
          isFalse,
          reason: 'riverpod must stay in example recipe lanes, not $section',
        );
      }
    });

    test('keeps the copied shared debug encoder identical', () {
      final canonical = File(
        'example/recipes/shared/debug_payload_encoder.dart',
      ).readAsStringSync();
      final copy = File(
        'example/recipes/riverpod/lib/debug_payload_encoder.dart',
      ).readAsStringSync();
      expect(
        copy,
        canonical,
        reason:
            'example/recipes/riverpod/lib/debug_payload_encoder.dart must '
            'match the shared copy',
      );
    });

    test('keeps stable recipe sources pure Dart and free of experimental mutation imports', () {
      final libDir = Directory('example/recipes/riverpod/lib');
      final sources = libDir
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
          reason: '${file.path} must stay pure Dart and portable',
        );
        expect(
          source,
          isNot(contains('package:flutter')),
          reason: '${file.path} must not depend on Flutter',
        );
        expect(
          source,
          isNot(contains('flutter_riverpod')),
          reason: '${file.path} must not depend on flutter_riverpod',
        );
        if (!file.path.endsWith(
          'experimental_mutation_logging_observer.dart',
        )) {
          expect(
            source,
            isNot(
              contains("import 'package:riverpod/experimental/mutation.dart'"),
            ),
            reason:
                '${file.path} must not import experimental mutation APIs; only '
                'the separate mutation variant may',
          );
        }
      }
    });

    test(
      'keeps the experimental mutation variant separate and risk-labeled',
      () {
        final barrel = File(
          'example/recipes/riverpod/lib/logsmith_recipe_riverpod.dart',
        ).readAsStringSync();
        expect(
          barrel,
          isNot(
            contains("export 'experimental_mutation_logging_observer.dart'"),
          ),
        );
        expect(
          barrel,
          isNot(
            contains("import 'experimental_mutation_logging_observer.dart'"),
          ),
        );
        expect(barrel, contains("export 'debug_payload_encoder.dart';"));
        expect(
          barrel,
          contains("export 'debug_riverpod_logging_observer.dart';"),
        );
        expect(barrel, contains("export 'riverpod_logging_observer.dart';"));
        expect(barrel, contains("export 'riverpod_recipe_support.dart';"));

        final mutationSource = File(
          'example/recipes/riverpod/lib/experimental_mutation_logging_observer.dart',
        ).readAsStringSync();
        expect(mutationSource, contains('EXPERIMENTAL'));
        expect(mutationSource, contains('breaking'));
        expect(mutationSource, contains('experimental/mutation.dart'));

        final files = Directory('example/recipes/riverpod/lib')
            .listSync(recursive: true)
            .whereType<File>()
            .map((file) => file.path.replaceAll('\\', '/'))
            .toList();
        expect(
          files.where((path) => path.contains('mutation_debug')),
          isEmpty,
          reason: 'there is no compile-checked mutation-debug variant',
        );
      },
    );

    test('links the Riverpod recipe from canonical recipe documentation', () {
      final readme = File('example/README.md').readAsStringSync();
      for (final phrase in [
        'recipes/riverpod/README.md',
        'RiverpodLoggingObserver',
        'DebugRiverpodLoggingObserver',
        'ExperimentalMutationLoggingObserver',
        'riverpod: 3.5.0',
        'ProviderContainer(observers: ...)',
        'ProviderScope(observers:',
        'debug_payload_encoder.dart',
        'experimental/mutation.dart',
        'RiverpodCategoryMask',
        'container_id',
        'provider_id',
        'family_argument_type',
        'AsyncValue',
        'providerDidFail',
        'minor-version breakage risk',
      ]) {
        expect(
          readme,
          contains(phrase),
          reason: 'example/README.md must document $phrase',
        );
      }

      final recipeReadme = File('example/recipes/riverpod/README.md');
      expect(recipeReadme.existsSync(), isTrue);
      final content = recipeReadme.readAsStringSync();
      for (final phrase in [
        'RiverpodLoggingObserver',
        'DebugRiverpodLoggingObserver',
        'ExperimentalMutationLoggingObserver',
        'debug_payload_encoder.dart',
        'riverpod: 3.5.0',
        'Riverpod 2.x is unsupported',
        'ProviderContainer(observers:',
        'ProviderScope(observers:',
        'minor-version breakage risk',
        'experimental/mutation.dart',
        'RiverpodCategoryMask',
        'RiverpodLogFacts',
        'container_id',
        'provider_id',
        'family_argument_type',
        'value_preview',
        'previous_preview',
        'new_preview',
        'AsyncValue',
        'providerDidFail',
        'dispose',
        'unmount',
        'no compile-checked mutation-debug variant',
      ]) {
        expect(
          content,
          contains(phrase),
          reason: 'example/recipes/riverpod/README.md must document $phrase',
        );
      }

      final recipesReadme = File('example/recipes/README.md')
          .readAsStringSync();
      expect(recipesReadme, contains('riverpod/README.md'));
    });
  });
}
