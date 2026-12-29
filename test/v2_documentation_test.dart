import 'dart:io';

import 'package:test/test.dart';

void main() {
  group('v2 migration documentation', () {
    test('covers every removed or replaced public v1 export', () {
      final guide = File('docs/migration-v1-to-v2.md');
      expect(
        guide.existsSync(),
        isTrue,
        reason: 'the v1-to-v2 migration guide must exist',
      );
      final contents = guide.readAsStringSync();

      const symbols = [
        'Logger',
        'Record',
        'defaultLogger',
        'trace',
        'debug',
        'info',
        'success',
        'warning',
        'error',
        'fatal',
        'LoggerKind',
        'LoggerKinds',
        'Emitter',
        'JsonRecordEncoder',
        'LogfmtRecordEncoder',
        'YamlRecordEncoder',
        'TomlRecordEncoder',
        'MaceRecordEncoder',
        'Handler',
        'SinkErrorHandler',
        'reportSinkError',
        'StreamPolicy',
        'FileSink',
        'RotatingFileSink',
        'RecordAwareSink',
        'closeSink',
        'AsyncHandler',
        'TerminalCapabilities',
        'ColorPolicy',
        'AnsiSink',
        'stripAnsi',
        'stripAnsiStyling',
      ];

      for (final symbol in symbols) {
        expect(
          contents,
          contains('`$symbol`'),
          reason: '$symbol must have a migration path or no-replacement note',
        );
      }
      expect(contents, contains('no direct replacement'));
      expect(contents, contains('package:logsmith/serialization.dart'));
      for (final migrationDetail in [
        'maxValueWidth',
        'ThemeVariant.dark',
        'StreamPolicy.byLevel',
        'StreamPolicy.custom',
      ]) {
        expect(
          contents,
          contains(migrationDetail),
          reason: '$migrationDetail must be covered in the migration guide',
        );
      }
    });
  });

  group('v2 user documentation', () {
    test('use-case guides cover the documented logger behaviors', () {
      final terminal = File('docs/use-cases/terminal.md');
      final machine = File('docs/use-cases/machine.md');
      final file = File('docs/use-cases/file.md');
      final composition = File('docs/use-cases/composition-custom.md');
      final runtimeControl = File('docs/use-cases/runtime-control.md');
      final platform = File('docs/use-cases/platform.md');
      final sink = File('docs/use-cases/sink.md');
      final timers = File('docs/use-cases/timers.md');
      final grouping = File('docs/use-cases/grouping.md');
      final scopes = File('docs/use-cases/scopes.md');
      final testing = File('docs/use-cases/testing.md');

      for (final guide in [
        terminal,
        machine,
        file,
        composition,
        runtimeControl,
        platform,
        sink,
        timers,
        grouping,
        scopes,
        testing,
      ]) {
        expect(guide.existsSync(), isTrue, reason: '${guide.path} must exist');
      }

      final terminalText = terminal.readAsStringSync();
      for (final phrase in [
        'TerminalLogger.singleLine',
        'TerminalLogger.multiline',
        'TerminalLogger.boxed',
        'TerminalThemeMode.adaptive',
        'TerminalThemeMode.passive',
        'TerminalThemeMode.static',
        'TerminalColorMode.auto',
        'stderrThreshold',
        'captureCaller',
        'captureIsolate',
        'adaptive compact duration text',
        'integer microseconds',
      ]) {
        expect(terminalText, contains(phrase));
      }

      final machineText = machine.readAsStringSync();
      for (final phrase in [
        'stable-additive',
        'levelValue',
        'JSON Lines',
        'visual continuation',
        'not round-trip newline data',
        'one write per event',
        'never changes format',
      ]) {
        expect(machineText, contains(phrase));
      }

      final fileText = file.readAsStringSync();
      for (final phrase in [
        'complete event frame',
        'FileRotation.size',
        'FileRotation.time',
        'FileRotation.sizeAndTime',
        'strict UTF-8 byte cap',
        'durability',
        'flushOn',
        'StateError',
        'same-path',
        'Parent directories are not created',
      ]) {
        expect(fileText, contains(phrase));
      }

      final compositionText = composition.readAsStringSync();
      for (final phrase in [
        'SilentLogger',
        'CompositeLogger',
        'AsyncLogger',
        'CallbackLogger',
        'ControlledLogger',
        'RuntimeController',
        'controlled inheritance',
        'drop the oldest',
        'withAttrs',
      ]) {
        expect(compositionText, contains(phrase));
      }

      final runtimeControlText = runtimeControl.readAsStringSync();
      for (final phrase in [
        'RuntimeController',
        'ControlledLogger',
        'minimumLevel',
        'enabled',
        'pause',
        'resume',
        'replayCapacity',
        'replay-time',
        'RuntimeControlCounters',
        'onFiltered',
        'onReplayDropped',
        'onReplayed',
        'onCoalesced',
        'RepeatCoalescingPolicy',
        'repeatPolicy',
        'passThrough',
        'suppressed',
        'pass_through',
        'ManualTimeSource',
        'ArgumentError',
        'zero',
        'key',
        'hidden',
        'pause buffer',
        'logsmith.repeat',
        'withAttrs',
        'fallback diagnostic',
      ]) {
        expect(runtimeControlText, contains(phrase));
      }

      final platformText = platform.readAsStringSync();
      for (final phrase in [
        'logsmith_core.dart',
        'logsmith.dart',
        'serialization.dart',
        'IsolateIdentity.capture',
        'UnsupportedError',
        'stderr',
        'print',
        'dart:io',
        'dart:isolate',
        'not a browser support claim',
      ]) {
        expect(platformText, contains(phrase));
      }

      final sinkText = sink.readAsStringSync();
      for (final phrase in [
        'SinkLogger',
        'SinkErrorHandler',
        'errorThreshold',
        'errorSink',
        'RecordSerializer',
        'JsonRecordSerializer',
        'newline-terminated JSON',
        'fallback diagnostic',
        'withAttrs',
        'Severity-aware sink routing',
        'browser console',
      ]) {
        expect(sinkText, contains(phrase));
      }

      final timersText = timers.readAsStringSync();
      for (final phrase in [
        'TimerLogger',
        'TimerHandle',
        'TimerOperations',
        'MeasurementContext',
        'startOperation',
        'timeAsync',
        'parent_id',
        'path',
        'depth',
        'operation started',
        'RepeatCoalescingPolicy',
        'ManualTimeSource',
        'SystemTimeSource',
        'logsmith.timer',
        'timer-1',
        'StateError',
        'first terminal outcome wins',
        'deep-merge',
        'cannot be overwritten',
        'level filtering',
        'adaptive compact text',
        'integer microseconds',
        'withAttrs',
        'delegate timer capability',
        'no timeout',
        'close-time cancellation',
      ]) {
        expect(timersText, contains(phrase));
      }

      final groupingText = grouping.readAsStringSync();
      for (final phrase in [
        'GroupedLogger',
        'LoggerGrouping',
        'withGroup',
        'groupAttrs',
        'ordinary nested maps',
        'no hidden group metadata',
        'deep recursive merge',
        'dotted-key flattening',
        'logsmith.scope',
        'reserved',
        'cannot overwrite',
        'timer capability',
        'StateError',
        'withAttrs',
        'explicit null',
      ]) {
        expect(groupingText, contains(phrase));
      }

      final scopesText = scopes.readAsStringSync();
      for (final phrase in [
        'ScopeLogger',
        'VisualScopeOperations',
        'startScope',
        'scopeAsync',
        'withAttrs',
        'no hidden zone',
        'parent_id',
        'path',
        'depth',
        'begin',
        'end',
        'outcome',
        'duration',
        'success',
        'failure',
        'cancelled',
        'logsmith.scope',
        'scope-1',
        'cannot overwrite',
        'breadcrumb',
        'depth indentation',
        'false tree-contiguity connectors',
        'first terminal outcome wins',
        'no timeout',
        'garbage-collection finalization',
        'StateError',
        'timer capability',
        'ManualTimeSource',
      ]) {
        expect(scopesText, contains(phrase));
      }

      final testingText = testing.readAsStringSync();
      for (final phrase in [
        'CallbackLogger',
        'immutable `Record`',
        'SilentLogger',
        'ManualTimeSource',
        'SystemTimeSource',
        'deterministic',
        'controlled inheritance',
        'no public mock type',
        'no `testing.dart` utility',
        'example/testing_records.dart',
        'example/manual_time_source.dart',
        'logsmith_core.dart',
      ]) {
        expect(testingText, contains(phrase));
      }
    });

    test('README links the migration guide and use-case guides', () {
      final readme = File('README.md').readAsStringSync();
      for (final link in [
        'docs/migration-v1-to-v2.md',
        'docs/migration-v2-to-v3.md',
        'docs/use-cases/terminal.md',
        'docs/use-cases/machine.md',
        'docs/use-cases/file.md',
        'docs/use-cases/sink.md',
        'docs/use-cases/timers.md',
        'docs/use-cases/grouping.md',
        'docs/use-cases/scopes.md',
        'docs/use-cases/composition-custom.md',
        'docs/use-cases/runtime-control.md',
        'docs/use-cases/environment-capture.md',
        'docs/use-cases/platform.md',
        'docs/use-cases/testing.md',
      ]) {
        expect(readme, contains(link));
      }
    });

    test(
      'changelog organizes v2 changes into removed, replaced, and added APIs',
      () {
        final changelog = File('CHANGELOG.md').readAsStringSync();
        for (final phrase in [
          '### Removed',
          '### Replaced',
          '### Added',
          'defaultLogger',
          'Handler',
          'TerminalLogger',
          'MachineLogger',
          'FileLogger',
          'serialization.dart',
        ]) {
          expect(changelog, contains(phrase));
        }
      },
    );

    test(
      'changelog documents v3.0.0 behavior, support claims, and versions',
      () {
        final changelog = File('CHANGELOG.md').readAsStringSync();
        expect(changelog, contains('## 3.0.0'));
        for (final phrase in [
          'docs/migration-v2-to-v3.md',
          'deep recursive merge',
          'RuntimeController',
          'ControlledLogger',
          'RepeatCoalescingPolicy',
          'GroupedLogger',
          'ScopeLogger',
          'TimerLogger',
          'TimeSource',
          'SinkLogger',
          'PrintCapture',
          'StdioCapture',
          'EnvironmentCapture',
          'logsmith_core.dart',
          'serialization.dart',
          'web-compatible',
          'source-compatible',
          'v1 pipeline',
          '1.7.0',
          '5.11.1',
          '9.2.2',
          '3.5.0',
          '9.30.2',
          '10.10.0',
        ]) {
          expect(
            changelog,
            contains(phrase),
            reason: 'changelog must note $phrase',
          );
        }
      },
    );

    test(
      'v2-to-v3 migration guide and examples cover required topics',
      () async {
        final guide = File('docs/migration-v2-to-v3.md');
        expect(
          guide.existsSync(),
          isTrue,
          reason: 'the v2-to-v3 migration guide must exist',
        );
        final contents = guide.readAsStringSync();
        for (final phrase in [
          '3.0.0',
          'deep recursive merge',
          'nested',
          'RuntimeController',
          'ControlledLogger',
          'RepeatCoalescingPolicy',
          'repeat coalescing',
          'logsmith_core.dart',
          'serialization.dart',
          'PrintCapture',
          'StdioCapture',
          'EnvironmentCapture',
          'TimerLogger',
          'ScopeLogger',
          'startTimer',
          'startScope',
          'source-compatible',
          'v1 pipeline',
          'example/migration/',
        ]) {
          expect(
            contents,
            contains(phrase),
            reason: 'guide must cover $phrase',
          );
        }
        // The nested-map collision case must show both v2 and v3 outcomes.
        expect(contents, contains('v2 attrs'));
        expect(contents, contains('v3 attrs'));
        expect(contents, contains('host'));
        expect(contents, contains('port'));

        final examples = [
          'example/migration/deep_attr_merging.dart',
          'example/migration/runtime_control_filtering.dart',
          'example/migration/repeat_coalescing.dart',
          'example/migration/portable_imports.dart',
          'example/migration/environment_capture_replacement.dart',
          'example/migration/timer_scope_composition.dart',
        ];
        for (final path in examples) {
          expect(File(path).existsSync(), isTrue, reason: '$path must exist');
          final fileName = path.substring('example/migration/'.length);
          expect(
            contents,
            contains(fileName),
            reason: 'migration guide must link $fileName',
          );
        }

        final result = await Process.run('dart', ['analyze', ...examples]);
        expect(
          result.exitCode,
          0,
          reason:
              'v2-to-v3 migration examples failed analysis:\n'
              '${result.stdout}\n${result.stderr}',
        );
      },
    );

    test('API documentation covers public constructors, enums, lifecycle, and compatibility', () {
      final expectations = <String, List<String>>{
        'lib/src/border_theme.dart': [
          '/// Where the heading is placed along the top rule.',
          '/// Creates an immutable frame glyph set.',
        ],
        'lib/src/color.dart': [
          '/// The maximum color depth supported by an output target.',
          '/// Creates a color in the original 16-color ANSI palette.',
          '/// Creates a color in the xterm 256-color palette.',
          '/// Creates a 24-bit RGB color.',
        ],
        'lib/src/isolate_identity.dart': [
          '/// Creates structured isolate identity metadata.',
        ],
        'lib/src/style.dart': [
          '/// Creates an immutable ANSI style with inheritable slots.',
        ],
        'lib/src/theme.dart': [
          '/// Visual theme variant.',
          '/// Creates severity accent colors for one theme variant.',
          '/// Creates a level badge presentation configuration.',
          '/// Creates typed attr value style slots.',
          '/// Creates error presentation style slots.',
          '/// Creates an immutable terminal theme.',
          '/// Creates an immutable dark/light theme pair.',
        ],
        'lib/src/v2/logger.dart': [
          '/// Creates a logger base with an optional name.',
        ],
        'lib/src/v2/record.dart': [
          '/// Creates an immutable structured log event.',
        ],
        'lib/src/v2/terminal_logger.dart': [
          '/// How a terminal logger selects its dark or light theme.',
          '/// How a terminal logger controls ANSI styling.',
          '/// Creates a terminal logger whose records always occupy one physical line.',
        ],
        'lib/src/v2/machine_logger.dart': [
          '/// Creates a JSON machine logger.',
        ],
        'lib/src/v2/file_logger.dart': [
          '/// How time-based file rotation boundaries are chosen.',
          '/// Creates a strict size-based rotation policy.',
          '/// Creates a JSON file logger opened eagerly at [path].',
          '/// Flushes pending output using the strongest available file flush.',
          '/// Flushes and closes the shared file resource. Safe to call more than once.',
          '/// Called when file output fails.',
        ],
        'lib/src/v2/file_text_encoder.dart': [
          '/// Physical layout used by file text output.',
        ],
        'lib/src/v2/logfmt_encoder.dart': [
          '/// How logfmt serialization represents embedded newline characters.',
        ],
        'lib/src/v2/adapters.dart': [
          '/// Called when asynchronous delivery fails or an event is dropped.',
          '/// Creates an asynchronous wrapper with a bounded queue of [capacity].',
          '/// Drains all currently queued events to the inner logger.',
          '/// Called when callback output fails.',
          '/// Creates a silent logger.',
          '/// Creates a callback logger.',
          '/// Creates a composite over a non-empty list of child [loggers].',
          '/// Flushes every child exposing equivalent lifecycle behavior.',
        ],
        'lib/src/v2/runtime_control.dart': [
          '/// Observer hook invoked for one controlled record decision.',
          '/// Creates an immutable counter snapshot.',
          '/// Creates an immutable repeat-coalescing policy.',
          '/// Creates a controller with allow-all defaults.',
          '/// Sets the repeat-coalescing policy after validating it.',
          '/// Sliding inactivity window that bounds one repeat burst.',
          '/// Creates a controlled wrapper around [inner].',
          '/// Replays buffered records according to then-current controls, resolves',
        ],
        'lib/src/v2/sink_logger.dart': [
          '/// Called when sink output fails.',
          '/// Creates a sink logger writing to [primarySink] and optionally [errorSink].',
          '/// Returns a sink logger carrying additional persistent attrs.',
        ],
        'lib/src/v2/stdio_capture.dart': [
          '/// Converts native `dart:io` `stdout` and `stderr` writes inside a scoped',
          '/// Runs [body] with native `stdout` and `stderr` writes captured into',
          '/// Converts native `stdout`/`stderr` writes and Dart `print` output inside one',
          '/// Runs [body] with Dart `print` output and native `stdout`/`stderr` writes',
          '/// Split construction is canonical',
        ],
        'lib/src/v2/timers.dart': [
          '/// A timer-enabled logger adapter.',
          '/// Creates a timer adapter around [inner].',
          '/// Returns a derived timer logger sharing this timer family.',
          '/// Internal capability seam implemented by timer-enabled loggers.',
          '/// Starts a named timer and emits its `start` lifecycle record.',
          '/// Handle for one started timer instance.',
          '/// Measurement context for starting nested scoped operation timers.',
          '/// Starts a nested child operation timer and emits its `start` record.',
          '/// Timer operations for timer-capable logger pipelines.',
          '/// Starts a root scoped operation timer with [label] and emits its `start`',
        ],
        'lib/src/v2/grouping.dart': [
          '/// A derived logger that places future attrs inside a nested attr namespace.',
          '/// Structural attr grouping operations for every [Logger].',
          '/// Returns a derived logger that nests future attrs under [label].',
          '/// Nests one attrs object under [label] without affecting future attrs.',
        ],
        'lib/src/v2/scopes.dart': [
          '/// A logger-like object associated with one visual scope.',
          '/// Visual scope operations for every [Logger].',
          '/// Starts a manual visual scope and emits its `begin` lifecycle record.',
          '/// Runs [body] inside a lexical visual scope.',
          '/// Runs [body] inside a lexical asynchronous visual scope.',
        ],
        'lib/src/duration_format.dart': [
          '/// Formats [duration] as adaptive compact terminal text.',
        ],
        'lib/src/v2/machine_schema.dart': ['stable-additive'],
        'lib/logsmith.dart': ['semantic versioning'],
      };

      for (final entry in expectations.entries) {
        final source = File(entry.key).readAsStringSync();
        for (final phrase in entry.value) {
          expect(
            source,
            contains(phrase),
            reason: '${entry.key} must document: $phrase',
          );
        }
      }
    });

    test('migration examples exist and are compile-checked', () async {
      final examples = [
        'example/migration/terminal_and_injection.dart',
        'example/migration/machine_file_async.dart',
        'example/migration/composition_custom_serialization.dart',
        'example/migration/deep_attr_merging.dart',
      ];
      for (final path in examples) {
        expect(File(path).existsSync(), isTrue, reason: '$path must exist');
      }

      final result = await Process.run('dart', ['analyze', ...examples]);
      expect(
        result.exitCode,
        0,
        reason:
            'compile-checked examples failed:\n'
            '${result.stdout}\n${result.stderr}',
      );

      final guide = File('docs/migration-v1-to-v2.md').readAsStringSync();
      expect(guide, contains('example/migration/'));
    });

    test(
      'practical logger examples exist, are documented, and compile',
      () async {
        final examples = [
          'example/terminal_logger.dart',
          'example/machine_logger.dart',
          'example/file_logger.dart',
          'example/silent_logger.dart',
          'example/composite_logger.dart',
          'example/async_logger.dart',
          'example/callback_logger.dart',
          'example/custom_logger.dart',
          'example/custom_levels.dart',
          'example/testing_records.dart',
          'example/portable_core.dart',
          'example/environment_capture.dart',
          'example/sink_logger.dart',
          'example/manual_time_source.dart',
          'example/timers.dart',
          'example/structural_groups.dart',
          'example/visual_scopes.dart',
          'example/runtime_controller.dart',
        ];
        for (final path in examples) {
          expect(File(path).existsSync(), isTrue, reason: '$path must exist');
        }

        final readme = File('example/README.md');
        expect(
          readme.existsSync(),
          isTrue,
          reason: 'example README must exist',
        );
        final readmeText = readme.readAsStringSync();
        for (final path in examples) {
          final fileName = path.substring('example/'.length);
          expect(
            readmeText,
            contains(fileName),
            reason: 'example README must document $fileName',
          );
        }

        final result = await Process.run('dart', ['analyze', ...examples]);
        expect(
          result.exitCode,
          0,
          reason:
              'practical logger examples failed analysis:\n'
              '${result.stdout}\n${result.stderr}',
        );
      },
    );

    test('new and changed v3 examples run to completion', () async {
      final runnable = [
        'example/custom_logger.dart',
        'example/custom_levels.dart',
        'example/testing_records.dart',
        'example/migration/runtime_control_filtering.dart',
        'example/migration/repeat_coalescing.dart',
        'example/migration/portable_imports.dart',
        'example/migration/environment_capture_replacement.dart',
        'example/migration/timer_scope_composition.dart',
      ];
      for (final path in runnable) {
        final result = await Process.run(Platform.resolvedExecutable, [path]);
        expect(
          result.exitCode,
          0,
          reason: '$path failed to run:\n${result.stdout}\n${result.stderr}',
        );
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  });
}
