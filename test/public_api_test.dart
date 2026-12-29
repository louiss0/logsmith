import 'dart:io';

import 'package:logsmith/logsmith.dart';
import 'package:test/test.dart';

/// Verifies the abstract `RecordSerializer` seam is typed from
/// `package:logsmith/logsmith.dart` alone.
final class _BareImportSerializer implements RecordSerializer {
  const _BareImportSerializer();

  @override
  String encode(Record record) =>
      'bare ${record.level.name} ${record.message}\n';
}

void main() {
  group('primary public API', () {
    test(
      'exports the v2 logging interface, loggers, adapters, and configuration',
      () async {
        Logger logger = SilentLogger(name: 'quiet');
        logger = logger.withAttrs({'component': 'test'});
        logger.info(
          'accepted',
          attrs: {'ok': true},
          error: StateError('contained'),
          stackTrace: StackTrace.current,
        );

        final record = Record(
          time: DateTime.utc(2026, 1, 2),
          level: Level.info,
          message: 'domain event',
          attrs: {'nullValue': null},
          isolate: const IsolateIdentity(id: 1, name: 'test'),
        );
        expect(record.attrs, {'nullValue': null});
        expect(record.isolate?.displayName, 'test#1');

        final callback = CallbackLogger((_) {}, name: 'callback');
        final composite = CompositeLogger([callback]);
        final async = AsyncLogger(composite, capacity: 2);
        async.debug('queued');
        await async.close();

        final buffer = StringBuffer();
        void sinkHandler(Object error, StackTrace stackTrace) {}
        final sink = SinkLogger(buffer, name: 'sink', onError: sinkHandler);
        sink.info('sink event', attrs: {'ok': true});
        expect(buffer.toString(), contains('"message":"sink event"'));

        final customBuffer = StringBuffer();
        final customSink = SinkLogger(
          customBuffer,
          serializer: const _BareImportSerializer(),
          name: 'custom-sink',
        );
        customSink.info('custom frame');
        expect(customBuffer.toString(), 'bare INFO custom frame\n');

        final silent = SilentLogger();
        expect(StdioCapture.run(silent, () => 1), 1);
        expect(EnvironmentCapture.run(silent, () => 2), 2);

        final timed = TimerLogger(
          CallbackLogger((_) {}, name: 'timed'),
          timeSource: ManualTimeSource(),
        );
        final TimerHandle handle = timed.startTimer('load');
        handle.end();
        expect(handle, isA<TimerHandle>());

        final TimerHandle operation = timed.startOperation('job');
        operation.end();
        final MeasurementContext context = timed.time(
          'parse',
          (measure) => measure,
        );
        expect(context, isA<MeasurementContext>());
        expect(await timed.timeAsync('load', (_) async => 2), 2);

        final grouped = CallbackLogger((_) {}, name: 'grouped').withGroup('db');
        final GroupedLogger nestedGroup = grouped.withGroup('replica');
        final Map<String, Object?> groupedAttrs = groupAttrs('db', {'rows': 3});
        nestedGroup.info('grouped event', attrs: groupedAttrs);
        expect(groupedAttrs, {
          'db': {'rows': 3},
        });

        final scopedLogger = CallbackLogger((_) {}, name: 'scoped');
        final ScopeLogger scope = scopedLogger.startScope(
          'checkout',
          attrs: {'order_id': 'ord-1'},
        );
        final ScopeLogger derivedScope = scope.withAttrs({
          'service': 'billing',
        });
        final ScopeLogger nestedScope = derivedScope.startScope('payment');
        nestedScope.cancel(attrs: {'reason': 'superseded'});
        scope.end();
        expect(scope, isA<ScopeLogger>());
        expect(scopedLogger.scope('lexical', (scope) => scope.name), 'scoped');
        expect(await scopedLogger.scopeAsync('async', (_) async => 2), 2);
        final timedScope = timed.startScope('checkout');
        timedScope.startTimer('load').end();
        timedScope.end();

        final constructorTearOffs = <Object>[
          TerminalLogger.singleLine,
          TerminalLogger.multiline,
          TerminalLogger.boxed,
          MachineLogger.new,
          MachineLogger.logfmt,
          FileLogger.new,
          FileLogger.text,
          FileLogger.logfmt,
          FileLogger.yaml,
          FileLogger.toml,
          FileLogger.mace,
          SinkLogger.new,
          TimerLogger.new,
        ];
        expect(constructorTearOffs, hasLength(13));

        expect(Level.success.value, 0);
        expect(const Level.custom(2, 'NOTICE').name, 'NOTICE');
        expect(TerminalThemeMode.adaptive, isA<TerminalThemeMode>());
        expect(TerminalColorMode.auto, isA<TerminalColorMode>());
        expect(FileTextLayout.singleLine, isA<FileTextLayout>());
        expect(LogfmtNewlineMode.visual, isA<LogfmtNewlineMode>());
        expect(FileTimeRotationMode.aligned, isA<FileTimeRotationMode>());
        expect(FileRotation.size(maxBytes: 1024), isA<FileRotation>());
        expect(
          FileRotation.time(period: const Duration(hours: 1)),
          isA<FileRotation>(),
        );

        const themeTypes = <Type>[
          Theme,
          ThemePair,
          BorderTheme,
          Style,
          Color,
          AccentPalette,
          LevelBadge,
          ValueStyles,
          ErrorStyles,
        ];
        expect(themeTypes, hasLength(9));
        expect(ThemeVariant.dark, isA<ThemeVariant>());
        expect(ColorProfile.ansi16, isA<ColorProfile>());
        expect(Themes.catppuccinMocha, isA<Theme>());
      },
    );

    test('does not export v1 pipeline machinery, global logging, or serialization internals', () async {
      final dir = Directory('.public_api_export_probe_$pid')..createSync();
      try {
        final forbidden = File(
          '${dir.path}${Platform.pathSeparator}forbidden.dart',
        );
        forbidden.writeAsStringSync(r'''
import 'package:logsmith/logsmith.dart';

void main() {
  Handler? handler;
  StreamPolicy? policy;
  FileSink? fileSink;
  RotatingFileSink? rotatingFileSink;
  AnsiSink? ansiSink;
  RecordAwareSink? recordAwareSink;
  AsyncHandler? asyncHandler;
  Emitter? emitter;
  LoggerKind? kind;
  ColorPolicy? colorPolicy;
  TerminalCapabilities? terminalCapabilities;
  JsonRecordSerializer? jsonSerializer;
  final logger = defaultLogger;
  trace('top level');
  debug('top level');
  info('top level');
  success('top level');
  warning('top level');
  error('top level');
  fatal('top level');
  print('$handler$policy$fileSink$rotatingFileSink$ansiSink'
      '$recordAwareSink$asyncHandler$emitter$kind$colorPolicy'
      '$terminalCapabilities$jsonSerializer$logger');
}
''');

        final temporaryV2 = File(
          '${dir.path}${Platform.pathSeparator}temporary_v2.dart',
        );
        temporaryV2.writeAsStringSync(
          "import 'package:logsmith/v2.dart';\nvoid main() {}\n",
        );

        final forbiddenResult = await Process.run('dart', [
          'analyze',
          forbidden.path,
        ]);
        final forbiddenOutput =
            '${forbiddenResult.stdout}\n${forbiddenResult.stderr}';
        expect(forbiddenResult.exitCode, isNot(0));
        for (final symbol in [
          'Handler',
          'StreamPolicy',
          'FileSink',
          'RotatingFileSink',
          'AnsiSink',
          'RecordAwareSink',
          'AsyncHandler',
          'Emitter',
          'LoggerKind',
          'ColorPolicy',
          'TerminalCapabilities',
          'JsonRecordSerializer',
        ]) {
          expect(
            forbiddenOutput,
            contains("Undefined class '$symbol'"),
            reason: '$symbol must not be exported',
          );
        }
        expect(forbiddenOutput, contains("Undefined name 'defaultLogger'"));
        for (final symbol in [
          'trace',
          'debug',
          'info',
          'success',
          'warning',
          'error',
          'fatal',
        ]) {
          expect(
            forbiddenOutput,
            anyOf(
              contains("Undefined name '$symbol'"),
              contains("The function '$symbol' isn't defined"),
            ),
            reason: '$symbol must not be exported',
          );
        }

        final v2Result = await Process.run('dart', [
          'analyze',
          temporaryV2.path,
        ]);
        final v2Output = '${v2Result.stdout}\n${v2Result.stderr}';
        expect(v2Result.exitCode, isNot(0));
        expect(v2Output, contains('package:logsmith/v2.dart'));

        final portableNativeCapture = File(
          '${dir.path}${Platform.pathSeparator}portable_native_capture.dart',
        );
        portableNativeCapture.writeAsStringSync(r'''
import 'package:logsmith/logsmith_core.dart';

void main() {
  StdioCapture? stdio;
  EnvironmentCapture? environment;
  print('$stdio$environment');
}
''');
        final portableResult = await Process.run('dart', [
          'analyze',
          portableNativeCapture.path,
        ]);
        final portableOutput =
            '${portableResult.stdout}\n${portableResult.stderr}';
        expect(portableResult.exitCode, isNot(0));
        expect(portableOutput, contains("Undefined class 'StdioCapture'"));
        expect(
          portableOutput,
          contains("Undefined class 'EnvironmentCapture'"),
        );

        final capabilityProbe = File(
          '${dir.path}${Platform.pathSeparator}capability_members.dart',
        );
        capabilityProbe.writeAsStringSync(r'''
import 'package:logsmith/logsmith_core.dart';

void main() {
  final timed = TimerLogger(SilentLogger());
  final grouped = SilentLogger().withGroup('db');
  print('${timed.timerBinding}${grouped.groupedInner}'
      '${grouped.groupedPath}');
}
''');
        final capabilityResult = await Process.run('dart', [
          'analyze',
          capabilityProbe.path,
        ]);
        final capabilityOutput =
            '${capabilityResult.stdout}\n${capabilityResult.stderr}';
        expect(capabilityResult.exitCode, isNot(0));
        expect(
          capabilityOutput,
          contains(
            "The getter 'timerBinding' isn't defined for the type 'TimerLogger'",
          ),
        );
        expect(
          capabilityOutput,
          contains(
            "The getter 'groupedInner' isn't defined for the type 'GroupedLogger'",
          ),
        );
        expect(
          capabilityOutput,
          contains(
            "The getter 'groupedPath' isn't defined for the type 'GroupedLogger'",
          ),
        );
      } finally {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      }
    });
  });
}
