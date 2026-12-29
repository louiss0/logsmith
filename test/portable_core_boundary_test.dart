import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// Every module in the portable core's web-selected import graph.
const _portableCoreModules = [
  'lib/logsmith_core.dart',
  'lib/src/attr.dart',
  'lib/src/isolate_identity.dart',
  'lib/src/isolate_identity_capture_unsupported.dart',
  'lib/src/level.dart',
  'lib/src/v2/adapters.dart',
  'lib/src/v2/capture_support.dart',
  'lib/src/v2/fallback_diagnostics.dart',
  'lib/src/v2/fallback_diagnostics_print.dart',
  'lib/src/v2/grouping.dart',
  'lib/src/v2/lifecycle_outcome.dart',
  'lib/src/v2/logger.dart',
  'lib/src/v2/logger_core.dart',
  'lib/src/v2/print_capture.dart',
  'lib/src/v2/record.dart',
  'lib/src/v2/record_serializer.dart',
  'lib/src/v2/repeat_identity.dart',
  'lib/src/v2/reserved_attrs.dart',
  'lib/src/v2/runtime_control.dart',
  'lib/src/v2/scopes.dart',
  'lib/src/v2/sink_logger.dart',
  'lib/src/v2/time_source.dart',
  'lib/src/v2/timers.dart',
];

/// Every logsmith module in the serialization library's web-selected graph.
const _serializationModules = [
  'lib/serialization.dart',
  'lib/src/attr.dart',
  'lib/src/isolate_identity.dart',
  'lib/src/isolate_identity_capture_unsupported.dart',
  'lib/src/level.dart',
  'lib/src/value_tree.dart',
  'lib/src/v2/document_encoders.dart',
  'lib/src/v2/file_text_encoder.dart',
  'lib/src/v2/logfmt_encoder.dart',
  'lib/src/v2/mace_file_encoder.dart',
  'lib/src/v2/machine_schema.dart',
  'lib/src/v2/record.dart',
  'lib/src/v2/record_serializer.dart',
  'lib/src/v2/serialization.dart',
];

/// Compile-time flags as selected for browser JavaScript and Wasm targets.
const _webEnvironment = <String, bool>{
  'dart.library.io': false,
  'dart.library.isolate': false,
  'dart.library.ffi': false,
  'dart.library.mirrors': false,
  'dart.library.js_interop': true,
  'dart.library.html': true,
  'dart.library.js_util': true,
};

/// Compile-time flags as selected for the native Dart VM.
const _nativeEnvironment = <String, bool>{
  'dart.library.io': true,
  'dart.library.isolate': true,
  'dart.library.ffi': true,
  'dart.library.mirrors': true,
  'dart.library.js_interop': false,
  'dart.library.html': false,
  'dart.library.js_util': false,
};

void main() {
  group('portable core dependency boundary', () {
    test(
      'web-selected import graph avoids web-incompatible platform libraries',
      () {
        final graph = _collectGraph('lib/logsmith_core.dart', _webEnvironment);

        expect(graph.files, isNotEmpty);
        expect(
          graph.dartLibraries,
          isNot(contains('dart:io')),
          reason: 'portable core must not reach dart:io on web',
        );
        expect(
          graph.dartLibraries,
          isNot(contains('dart:isolate')),
          reason: 'portable core must not reach dart:isolate on web',
        );
        expect(graph.dartLibraries, isNot(contains('dart:ffi')));
        expect(graph.dartLibraries, isNot(contains('dart:mirrors')));
        expect(
          graph.externalPackages,
          isEmpty,
          reason: 'portable core must not depend on external packages',
        );

        expect(
          graph.files,
          containsAll(_portableCoreModules),
          reason: 'every portable core module must be covered on web',
        );
        expect(
          graph.files,
          contains('lib/src/isolate_identity_capture_unsupported.dart'),
        );
        expect(
          graph.files,
          contains('lib/src/v2/fallback_diagnostics_print.dart'),
        );
        expect(
          graph.files,
          isNot(contains('lib/src/isolate_identity_capture_io.dart')),
        );
        expect(
          graph.files,
          isNot(contains('lib/src/v2/fallback_diagnostics_io.dart')),
        );

        for (final nativeModule in [
          'lib/src/v2/terminal_logger.dart',
          'lib/src/v2/machine_logger.dart',
          'lib/src/v2/file_logger.dart',
          'lib/src/v2/stdio_capture.dart',
          'lib/src/color.dart',
          'lib/src/handler.dart',
        ]) {
          expect(
            graph.files,
            isNot(contains(nativeModule)),
            reason: '$nativeModule is native-only',
          );
        }

        expect(
          graph.conditionalFiles,
          unorderedEquals([
            'lib/src/isolate_identity.dart',
            'lib/src/v2/fallback_diagnostics.dart',
          ]),
          reason:
              'conditional implementation is confined to isolate capture and '
              'platform diagnostics leaves',
        );
      },
    );

    test(
      'serialization web-selected graph avoids web-incompatible libraries',
      () {
        final graph = _collectGraph(
          'lib/serialization.dart',
          _webEnvironment,
          packageRoots: _packageRoots(),
        );

        expect(
          graph.files,
          containsAll(_serializationModules),
          reason: 'every serialization module must be covered on web',
        );
        expect(graph.files, contains('lib/src/isolate_identity.dart'));
        expect(
          graph.files,
          contains('lib/src/isolate_identity_capture_unsupported.dart'),
        );
        expect(
          graph.files,
          isNot(contains('lib/src/isolate_identity_capture_io.dart')),
        );
        expect(graph.files, isNot(contains('lib/src/v2/terminal_logger.dart')));
        expect(graph.files, isNot(contains('lib/src/v2/machine_logger.dart')));
        expect(graph.files, isNot(contains('lib/src/v2/file_logger.dart')));
        expect(graph.files, isNot(contains('lib/src/v2/stdio_capture.dart')));

        expect(
          graph.dartLibraries,
          isNot(contains('dart:io')),
          reason: 'serialization must not reach dart:io on web',
        );
        expect(
          graph.dartLibraries,
          isNot(contains('dart:isolate')),
          reason: 'serialization must not reach dart:isolate on web',
        );
        expect(graph.dartLibraries, isNot(contains('dart:ffi')));
        expect(graph.dartLibraries, isNot(contains('dart:mirrors')));
        expect(
          graph.externalPackages,
          contains('package:toml/toml.dart'),
          reason: 'serialization must declare its TOML dependency on web',
        );
        expect(
          graph.conditionalFiles,
          contains('lib/src/isolate_identity.dart'),
          reason: 'serialization reaches isolate identity data only',
        );
      },
    );

    test(
      'native-selected graph keeps native leaves and platform libraries',
      () {
        final graph = _collectGraph(
          'lib/logsmith_core.dart',
          _nativeEnvironment,
        );

        expect(
          graph.files,
          contains('lib/src/isolate_identity_capture_io.dart'),
        );
        expect(
          graph.files,
          contains('lib/src/v2/fallback_diagnostics_io.dart'),
        );
        expect(graph.dartLibraries, containsAll(['dart:io', 'dart:isolate']));
      },
    );

    test('native superset import reaches native destination modules', () {
      final graph = _collectGraph('lib/logsmith.dart', _nativeEnvironment);

      expect(graph.files, contains('lib/logsmith_core.dart'));
      for (final nativeModule in [
        'lib/src/v2/terminal_logger.dart',
        'lib/src/v2/machine_logger.dart',
        'lib/src/v2/file_logger.dart',
        'lib/src/v2/stdio_capture.dart',
      ]) {
        expect(graph.files, contains(nativeModule));
      }
      expect(graph.dartLibraries, contains('dart:io'));
    });

    test(
      'portable core does not export native stdio or environment capture',
      () {
        final core = File('lib/logsmith_core.dart').readAsStringSync();
        expect(core, isNot(contains('stdio_capture')));
        expect(core, isNot(contains('StdioCapture')));
        expect(core, isNot(contains('EnvironmentCapture')));

        final nativeSuperset = File('lib/logsmith.dart').readAsStringSync();
        expect(nativeSuperset, contains("export 'src/v2/stdio_capture.dart'"));
        expect(nativeSuperset, contains('StdioCapture'));
        expect(nativeSuperset, contains('EnvironmentCapture'));
      },
    );

    test('conditional leaves expose the same API on every platform', () {
      expect(
        _topLevelPublicFunctions(
          File('lib/src/isolate_identity_capture_io.dart').readAsStringSync(),
        ),
        {'captureIsolateIdentity'},
      );
      expect(
        _topLevelPublicFunctions(
          File('lib/src/isolate_identity_capture_unsupported.dart')
              .readAsStringSync(),
        ),
        {'captureIsolateIdentity'},
      );
      expect(
        _topLevelPublicFunctions(
          File('lib/src/v2/fallback_diagnostics_io.dart').readAsStringSync(),
        ),
        {'writePlatformDiagnostic'},
      );
      expect(
        _topLevelPublicFunctions(
          File('lib/src/v2/fallback_diagnostics_print.dart').readAsStringSync(),
        ),
        {'writePlatformDiagnostic'},
      );
    });
  });
}

final class _ImportGraph {
  const _ImportGraph({
    required this.files,
    required this.dartLibraries,
    required this.externalPackages,
    required this.conditionalFiles,
  });

  final Set<String> files;
  final Set<String> dartLibraries;
  final Set<String> externalPackages;
  final Set<String> conditionalFiles;
}

_ImportGraph _collectGraph(
  String entryPath,
  Map<String, bool> environment, {
  Map<String, String>? packageRoots,
}) {
  final files = <String>{};
  final dartLibraries = <String>{};
  final externalPackages = <String>{};
  final conditionalFiles = <String>{};
  final pending = <String>[File(entryPath).absolute.path];

  while (pending.isNotEmpty) {
    final path = pending.removeLast();
    final relative = _relativeToPackage(path.replaceAll('\\', '/'));
    if (!files.add(relative)) continue;

    final directives = _parseDirectives(File(path).readAsStringSync());
    if (directives.any((directive) => directive.branches.isNotEmpty)) {
      conditionalFiles.add(relative);
    }

    for (final directive in directives) {
      final uri = directive.select(environment);
      if (uri.startsWith('dart:')) {
        dartLibraries.add(uri);
        continue;
      }
      if (uri.startsWith('package:')) {
        final packagePath = uri.substring('package:'.length);
        final slash = packagePath.indexOf('/');
        final packageName = packagePath.substring(0, slash);
        final rest = packagePath.substring(slash + 1);
        if (packageName != 'logsmith') {
          externalPackages.add(uri);
          final root = packageRoots?[packageName];
          if (root != null) {
            final resolved = Directory(root).uri
                .resolve('lib/$rest')
                .toFilePath();
            pending.add(File(resolved).absolute.path);
          }
          continue;
        }
        pending.add(File('lib/$rest').absolute.path);
        continue;
      }
      final resolved = File(path).parent.uri.resolve(uri).toFilePath();
      pending.add(File(resolved).absolute.path);
    }
  }

  return _ImportGraph(
    files: files,
    dartLibraries: dartLibraries,
    externalPackages: externalPackages,
    conditionalFiles: conditionalFiles,
  );
}

/// Resolves package roots from the package configuration generated by
/// `dart pub get`, so external dependency graphs can be inspected on web.
Map<String, String> _packageRoots() {
  final configFile = File('.dart_tool/package_config.json').absolute;
  final configUri = configFile.uri;
  final decoded =
      jsonDecode(configFile.readAsStringSync()) as Map<String, Object?>;
  final packages = decoded['packages']! as List<Object?>;
  return {
    for (final entry in packages.cast<Map<String, Object?>>())
      entry['name']! as String: configUri
          .resolveUri(Uri.parse(entry['rootUri']! as String))
          .toFilePath(),
  };
}

String _relativeToPackage(String normalizedPath) {
  final root = '${Directory.current.absolute.path.replaceAll('\\', '/')}/';
  return normalizedPath.startsWith(root)
      ? normalizedPath.substring(root.length)
      : normalizedPath;
}

final class _Directive {
  const _Directive(this.defaultUri, this.branches);

  final String defaultUri;
  final List<(String, String)> branches;

  String select(Map<String, bool> environment) {
    for (final (condition, uri) in branches) {
      if (_evaluateCondition(condition, environment)) return uri;
    }
    return defaultUri;
  }
}

List<_Directive> _parseDirectives(String source) {
  final stripped = _stripComments(source);
  final directivePattern = RegExp(
    r'''^\s*(?:import|export)\s+([^;]+);''',
    multiLine: true,
  );
  final tokenPattern = RegExp(
    r'''(?:if\s*\(\s*([^)]+?)\s*\)\s*)?(?:'([^']*)'|"([^"]*)")''',
  );
  final directives = <_Directive>[];

  for (final match in directivePattern.allMatches(stripped)) {
    final body = match.group(1)!;
    final tokens = tokenPattern.allMatches(body).toList();
    if (tokens.isEmpty) continue;

    String? defaultUri;
    final branches = <(String, String)>[];
    for (final token in tokens) {
      final condition = token.group(1)?.trim();
      final uri = token.group(2) ?? token.group(3)!;
      if (condition == null) {
        defaultUri ??= uri;
      } else {
        branches.add((condition, uri));
      }
    }
    if (defaultUri == null) continue;
    directives.add(_Directive(defaultUri, branches));
  }
  return directives;
}

bool _evaluateCondition(String condition, Map<String, bool> environment) {
  final normalized = condition.replaceAll(RegExp(r'\s+'), '');
  final value = environment[normalized];
  if (value == null) {
    throw StateError(
      'Unmodeled conditional import condition "$condition"; '
      'update the platform boundary environment model.',
    );
  }
  return value;
}

Set<String> _topLevelPublicFunctions(String source) {
  final stripped = _stripComments(source);
  final pattern = RegExp(
    r'^(?:[A-Za-z_][A-Za-z0-9_<>?,\s]*?)\s+([A-Za-z]\w*)\s*\(',
    multiLine: true,
  );
  return {for (final match in pattern.allMatches(stripped)) match.group(1)!};
}

String _stripComments(String source) {
  final buffer = StringBuffer();
  var index = 0;
  while (index < source.length) {
    final char = source[index];
    if (char == '/' && index + 1 < source.length) {
      final next = source[index + 1];
      if (next == '/') {
        index += 2;
        while (index < source.length && source[index] != '\n') {
          index++;
        }
        continue;
      }
      if (next == '*') {
        index += 2;
        while (index + 1 < source.length &&
            !(source[index] == '*' && source[index + 1] == '/')) {
          index++;
        }
        index = index + 1 < source.length ? index + 2 : source.length;
        buffer.write(' ');
        continue;
      }
    }
    if (char == "'" || char == '"') {
      final end = _stringEnd(source, index);
      buffer.write(source.substring(index, end));
      index = end;
      continue;
    }
    buffer.write(char);
    index++;
  }
  return buffer.toString();
}

int _stringEnd(String source, int start) {
  final quote = source[start];
  final triple =
      start + 2 < source.length &&
      source[start + 1] == quote &&
      source[start + 2] == quote;
  final raw =
      start > 0 &&
      source[start - 1] == 'r' &&
      (start < 2 || !_isIdentifierPart(source[start - 2]));
  var index = start + (triple ? 3 : 1);
  while (index < source.length) {
    final char = source[index];
    if (!raw && char == '\\') {
      index += 2;
      continue;
    }
    if (triple) {
      if (char == quote &&
          index + 2 < source.length &&
          source[index + 1] == quote &&
          source[index + 2] == quote) {
        return index + 3;
      }
      index++;
      continue;
    }
    if (char == quote) return index + 1;
    if (char == '\n') return index;
    index++;
  }
  return source.length;
}

bool _isIdentifierPart(String char) {
  final code = char.codeUnitAt(0);
  return (code >= 0x30 && code <= 0x39) ||
      (code >= 0x41 && code <= 0x5a) ||
      (code >= 0x61 && code <= 0x7a) ||
      code == 0x5f ||
      code == 0x24;
}
