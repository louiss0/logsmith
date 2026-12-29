import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

/// Runs every discovered integration recipe package or dependency lane.
///
/// A recipe package under `example/recipes/<family>/` is its own lane when it
/// has no `lanes/` directory. When it has `lanes/<lane>/pubspec.yaml` packages,
/// those lane packages are run instead so one copyable recipe source can be
/// verified against multiple dependency constraints.
Future<void> main(List<String> args) async {
  final listOnly = args.contains('--list');
  final lanes = _discoverLanes(Directory('example/recipes'));

  if (lanes.isEmpty) {
    stdout.writeln('No integration recipe lanes found under example/recipes.');
    return;
  }

  stdout.writeln('Discovered ${lanes.length} recipe lane(s):');
  for (final lane in lanes) {
    stdout.writeln('  - ${lane.relativePath} (${lane.name})');
  }
  if (listOnly) return;

  var failures = 0;
  for (final lane in lanes) {
    stdout.writeln('\n=== ${lane.relativePath} ===');
    if (!await _runLane(lane)) failures++;
  }

  if (failures > 0) {
    stderr.writeln('$failures recipe lane(s) failed.');
    exitCode = 1;
  } else {
    stdout.writeln('\nAll ${lanes.length} recipe lane(s) passed.');
  }
}

final class RecipeLane {
  RecipeLane({
    required this.directory,
    required this.name,
    required this.dependencies,
  });

  final Directory directory;
  final String name;
  final Map<String, String> dependencies;

  String get relativePath =>
      directory.path.replaceAll('\\', '/').replaceAll(RegExp(r'^\./'), '');
}

List<RecipeLane> _discoverLanes(Directory recipesRoot) {
  if (!recipesRoot.existsSync()) return const [];

  final lanes = <RecipeLane>[];
  final packages = recipesRoot.listSync().whereType<Directory>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  for (final packageDir in packages) {
    final pubspec = File('${packageDir.path}/pubspec.yaml');
    if (!pubspec.existsSync()) continue;

    final laneDirs = _laneDirectories(packageDir);
    if (laneDirs.isEmpty) {
      lanes.add(_laneFrom(packageDir, pubspec));
    } else {
      for (final laneDir in laneDirs) {
        lanes.add(_laneFrom(laneDir, File('${laneDir.path}/pubspec.yaml')));
      }
    }
  }
  return lanes;
}

List<Directory> _laneDirectories(Directory packageDir) {
  final lanesDir = Directory('${packageDir.path}/lanes');
  if (!lanesDir.existsSync()) return const [];
  final dirs = lanesDir.listSync().whereType<Directory>().where((dir) {
    return File('${dir.path}/pubspec.yaml').existsSync();
  }).toList()..sort((a, b) => a.path.compareTo(b.path));
  return dirs;
}

RecipeLane _laneFrom(Directory directory, File pubspec) {
  final yaml = loadYaml(pubspec.readAsStringSync());
  if (yaml is! YamlMap) {
    throw FormatException('${pubspec.path} is not a YAML mapping');
  }
  final name = yaml['name']?.toString() ?? directory.path;
  final dependencies = <String, String>{};
  final rawDependencies = yaml['dependencies'];
  if (rawDependencies is YamlMap) {
    for (final MapEntry(:key, :value) in rawDependencies.entries) {
      final dependencyName = key.toString();
      if (dependencyName == 'logsmith') continue;
      if (value is YamlMap && value.containsKey('path')) continue;
      dependencies[dependencyName] = value.toString();
    }
  }
  return RecipeLane(
    directory: directory,
    name: name,
    dependencies: dependencies,
  );
}

Future<bool> _runLane(RecipeLane lane) async {
  if (!await _runStep(lane, const ['pub', 'get'])) return false;

  final resolved = _resolvedVersions(lane);
  if (resolved.isNotEmpty) {
    final summary = resolved.entries
        .map((entry) => '${entry.key} ${entry.value}')
        .join(', ');
    stdout.writeln('Resolved versions: $summary');
  }

  if (!await _runStep(lane, const ['analyze'])) return false;
  if (!await _runStep(lane, const ['test'])) return false;
  return true;
}

Future<bool> _runStep(RecipeLane lane, List<String> arguments) async {
  stdout.writeln('> dart ${arguments.join(' ')}');
  final result = await Process.run(
    'dart',
    arguments,
    workingDirectory: lane.directory.path,
    runInShell: Platform.isWindows,
  );
  final out = result.stdout.toString();
  final err = result.stderr.toString();
  if (out.isNotEmpty) stdout.write(out);
  if (err.isNotEmpty) stderr.write(err);
  return result.exitCode == 0;
}

Map<String, String> _resolvedVersions(RecipeLane lane) {
  final lockFile = File('${lane.directory.path}/pubspec.lock');
  if (lockFile.existsSync()) {
    final yaml = loadYaml(lockFile.readAsStringSync());
    if (yaml is YamlMap) {
      final packages = yaml['packages'];
      if (packages is YamlMap) {
        final versions = <String, String>{};
        for (final name in lane.dependencies.keys) {
          final entry = packages[name];
          if (entry is YamlMap) {
            final version = entry['version'];
            if (version is String) versions[name] = version;
          }
        }
        if (versions.isNotEmpty) return versions;
      }
    }
  }

  final configFile = File(
    '${lane.directory.path}/.dart_tool/package_config.json',
  );
  if (!configFile.existsSync()) return const {};

  final decoded = jsonDecode(configFile.readAsStringSync());
  if (decoded is! Map<String, Object?>) return const {};
  final packages = decoded['packages'];
  if (packages is! List<Object?>) return const {};

  final versions = <String, String>{};
  for (final package in packages) {
    if (package is! Map<String, Object?>) continue;
    final name = package['name'];
    if (name is! String || !lane.dependencies.containsKey(name)) continue;
    final version = package['version'];
    if (version is String) {
      versions[name] = version;
      continue;
    }
    final rootUri = package['rootUri'];
    if (rootUri is String) {
      final derived = _versionFromRootUri(rootUri);
      if (derived != null) versions[name] = derived;
    }
  }
  return versions;
}

String? _versionFromRootUri(String rootUri) {
  final normalized = rootUri.endsWith('/')
      ? rootUri.substring(0, rootUri.length - 1)
      : rootUri;
  final segment = normalized.split('/').last;
  final match = RegExp(r'-(\d+\.\d+\.\d+.*)$').firstMatch(segment);
  return match?.group(1);
}
