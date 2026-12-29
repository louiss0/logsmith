import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('integration recipe infrastructure', () {
    test('keeps integration dependencies out of core logsmith', () {
      final pubspec = loadYaml(File('pubspec.yaml').readAsStringSync());
      expect(pubspec, isA<YamlMap>());
      final root = pubspec as YamlMap;
      const integrationPackages = ['http', 'dio', 'bloc', 'riverpod', 'sentry'];

      for (final section in ['dependencies', 'dev_dependencies']) {
        final deps = root[section];
        if (deps is! YamlMap) continue;
        for (final package in integrationPackages) {
          expect(
            deps.containsKey(package),
            isFalse,
            reason: '$package must stay in example recipe lanes, not $section',
          );
        }
      }
    });

    test('documents the canonical recipe surface and dependency lanes', () {
      final readme = File('example/README.md').readAsStringSync();
      for (final phrase in [
        '## Integration recipes',
        'debug_payload_encoder.dart',
        'tool/run_recipe_lanes.dart',
        'http: 1.7.0',
        'dio: 5.11.1',
        'bloc: 9.2.2',
        'riverpod: 3.5.0',
        '^9.30.2',
        '^10.10.0',
        'example/recipes/shared/debug_payload_encoder_example.dart',
      ]) {
        expect(
          readme,
          contains(phrase),
          reason: 'example/README.md must document $phrase',
        );
      }

      expect(
        File('example/recipes/README.md').existsSync(),
        isTrue,
        reason: 'the recipe tree needs a discoverable README',
      );
      expect(
        File('tool/run_recipe_lanes.dart').existsSync(),
        isTrue,
        reason: 'the recipe lane runner must exist',
      );
    });

    test('keeps the shared encoder example-private', () {
      for (final entrypoint in [
        'lib/logsmith.dart',
        'lib/logsmith_core.dart',
        'lib/serialization.dart',
      ]) {
        final source = File(entrypoint).readAsStringSync();
        expect(
          source,
          isNot(contains('debug_payload_encoder')),
          reason: '$entrypoint must not export the example-private encoder',
        );
        expect(
          source,
          isNot(contains('DebugPayloadEncoder')),
          reason: '$entrypoint must not export the example-private encoder',
        );
      }
    });

    test('excludes recipe packages from root analysis only', () {
      final options = File('analysis_options.yaml').readAsStringSync();
      for (final recipe in ['http', 'dio', 'bloc', 'riverpod', 'sentry']) {
        expect(
          options,
          contains('- example/recipes/$recipe/**'),
          reason: '$recipe recipe package is a separate pub package',
        );
      }
      expect(
        options,
        isNot(contains('- example/recipes/shared/**')),
        reason: 'the shared encoder must stay covered by root analysis',
      );
    });

    test('recipe packages enable the recommended lint set', () {
      for (final recipe in ['http', 'dio', 'bloc', 'riverpod', 'sentry']) {
        final options = File('example/recipes/$recipe/analysis_options.yaml');
        expect(
          options.existsSync(),
          isTrue,
          reason: '$recipe needs an analysis_options.yaml for lane analysis',
        );
        expect(
          options.readAsStringSync(),
          contains('include: package:lints/recommended.yaml'),
          reason: '$recipe recipe analysis must enable recommended lints',
        );
        final pubspec = loadYaml(
          File('example/recipes/$recipe/pubspec.yaml').readAsStringSync(),
        ) as YamlMap;
        final devDependencies = pubspec['dev_dependencies'] as YamlMap;
        expect(
          devDependencies['lints'],
          '^6.0.0',
          reason: '$recipe recipe package must declare lints',
        );
      }
      for (final lane in ['v9', 'v10']) {
        final pubspec = loadYaml(
          File('example/recipes/sentry/lanes/$lane/pubspec.yaml')
              .readAsStringSync(),
        ) as YamlMap;
        final devDependencies = pubspec['dev_dependencies'] as YamlMap;
        expect(
          devDependencies['lints'],
          '^6.0.0',
          reason: 'sentry $lane lane must resolve the shared lint include',
        );
      }
    });

    test('debug recipe copies match the shared encoder verbatim', () {
      final shared = File('example/recipes/shared/debug_payload_encoder.dart')
          .readAsStringSync();
      final copies = Directory('example/recipes')
          .listSync()
          .whereType<Directory>()
          .map((dir) => File('${dir.path}/lib/debug_payload_encoder.dart'))
          .where((file) => file.existsSync())
          .toList();

      expect(
        copies,
        isNotEmpty,
        reason: 'debug recipes copy the shared encoder alongside their source',
      );
      for (final copy in copies) {
        expect(
          copy.readAsStringSync(),
          shared,
          reason:
              '${copy.path} must stay a verbatim copy of the shared encoder',
        );
      }
    });

    test(
      'compile-checked encoder example runs without network access',
      () async {
        final result = await Process.run('dart', [
          'run',
          'example/recipes/shared/debug_payload_encoder_example.dart',
        ]);
        expect(
          result.exitCode,
          0,
          reason: 'encoder example failed:\n${result.stdout}\n${result.stderr}',
        );
        final output = result.stdout.toString();
        expect(output, contains('<redacted>'));
        expect(output, contains('<truncated>'));
        expect(output, contains('<cycle>'));
        expect(output, contains('<_CustomObject>'));
        expect(output, contains('AQID'));
      },
    );
  });
}
