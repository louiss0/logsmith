import 'dart:io';

import 'package:logsmith/logsmith_core.dart';
import 'package:test/test.dart';

final class _LineSerializer implements RecordSerializer {
  const _LineSerializer();

  @override
  String encode(Record record) => '${record.level.name} ${record.message}\n';
}

void main() {
  group('portable core import', () {
    test(
      'exposes the event model, composition adapters, and serializer seam',
      () async {
        final records = <Record>[];
        final log = CompositeLogger([
          SilentLogger(name: 'quiet'),
          AsyncLogger(CallbackLogger(records.add, name: 'portable')),
        ]).withAttrs({'service': 'billing'});

        log.info('invoice created', attrs: {'invoice_id': 42});
        await log.close();

        expect(records, hasLength(1));
        final record = records.single;
        expect(record.level, Level.info);
        expect(record.message, 'invoice created');
        expect(record.name, 'portable');
        expect(record.attrs, {'service': 'billing', 'invoice_id': 42});
        expect(record.time, isA<DateTime>());

        const serializer = _LineSerializer();
        expect(serializer.encode(record), 'INFO invoice created\n');
      },
    );

    test(
      'exposes SinkLogger with portable sinks, routing, and serializer seam',
      () {
        final primary = StringBuffer();
        final errors = StringBuffer();
        final log = SinkLogger(
          primary,
          errorSink: errors,
          serializer: const _LineSerializer(),
          name: 'portable',
        );

        log.info('accepted', attrs: {'ok': true});
        log.warning('routed');

        expect(primary.toString(), 'INFO accepted\n');
        expect(errors.toString(), 'WARN routed\n');
      },
    );

    test(
      'exposes portable levels, custom levels, and isolate identity data',
      () {
        const custom = Level.custom(2, 'NOTICE');
        expect(custom.value, 2);
        expect(custom.name, 'NOTICE');
        expect(Level.success.value, Level.info.value);
        expect(Level.success, isNot(Level.info));

        const identity = IsolateIdentity(
          id: 7,
          vmId: 'isolates/7',
          name: 'main',
        );
        expect(identity.displayName, 'main#7');
        expect(identity.vmId, 'isolates/7');
      },
    );

    test(
      'deeply merges colliding nested maps across derived and call-site attrs',
      () {
        final records = <Record>[];
        final log = CallbackLogger(records.add)
            .withAttrs({
              'db': {'host': 'db.internal', 'port': 5432},
            })
            .withAttrs({
              'db': {
                'pool': {'max': 8},
              },
            });

        log.info(
          'query',
          attrs: {
            'db': {'port': 6000},
          },
        );

        expect(records.single.attrs, {
          'db': {
            'host': 'db.internal',
            'port': 6000,
            'pool': {'max': 8},
          },
        });
      },
    );

    test('compiles against the portable public surface', () async {
      final dir = Directory('.portable_core_probe_$pid')..createSync();
      try {
        final allowed = File(
          '${dir.path}${Platform.pathSeparator}allowed.dart',
        );
        allowed.writeAsStringSync(r'''
import 'package:logsmith/logsmith_core.dart';

final class CustomSerializer implements RecordSerializer {
  const CustomSerializer();

  @override
  String encode(Record record) => record.message;
}

void main() {
  Logger log = SilentLogger(name: 'portable');
  log = log.withAttrs({'service': 'test'});
  log.info('accepted', attrs: {'ok': true}, error: 'none');
  final record = Record(
    time: DateTime.utc(2026),
    level: Level.custom(2, 'NOTICE'),
    message: 'portable',
    isolate: const IsolateIdentity(id: 1),
  );
  final AsyncErrorHandler asyncHandler = (error, stackTrace) {};
  final CallbackErrorHandler callbackHandler = (error, stackTrace) {};
  final CaptureErrorHandler captureHandler = (error, stackTrace) {};
  final SinkErrorHandler sinkHandler = (error, stackTrace) {};
  final logger = CompositeLogger([
    CallbackLogger((record) {}, onError: callbackHandler),
    AsyncLogger(log, capacity: 2, onError: asyncHandler),
  ]);
  final captured = PrintCapture.run(
    logger,
    () => 'captured',
    severity: Level.debug,
    tee: true,
    onError: captureHandler,
  );
  logger.warning('warn');
  final primary = StringBuffer();
  final errors = StringBuffer();
  final sinkLogger = SinkLogger(
    primary,
    errorSink: errors,
    errorThreshold: Level.warning,
    serializer: const CustomSerializer(),
    onError: sinkHandler,
    name: 'sink',
  ).withAttrs({'service': 'test'});
  sinkLogger.warning('routed');
  final timeSource = ManualTimeSource();
  final timerLogger = TimerLogger(log, timeSource: timeSource);
  final TimerHandle timerHandle = timerLogger.startTimer(
    'load',
    attrs: {'route': '/orders'},
  );
  timerHandle.end(attrs: {'rows': 3});
  timerLogger.cancelTimer('missing');
  final groupedLogger = logger.withGroup('db').withAttrs({'rows': 3});
  final Map<String, Object?> groupedAttrs = groupAttrs('db', {'rows': 3});
  groupedLogger.info('grouped', attrs: groupedAttrs);
  print(
    '${const CustomSerializer().encode(record)}${logger.name}'
    '$captured${primary.toString()}${errors.toString()}$sinkLogger'
    '$timeSource$timerLogger$groupedLogger$groupedAttrs',
  );
}
''');

        final allowedResult = await Process.run('dart', [
          'analyze',
          allowed.path,
        ]);
        expect(
          allowedResult.exitCode,
          0,
          reason:
              'portable core probe failed analysis:\n'
              '${allowedResult.stdout}\n${allowedResult.stderr}',
        );

        final forbidden = File(
          '${dir.path}${Platform.pathSeparator}forbidden.dart',
        );
        forbidden.writeAsStringSync(r'''
import 'package:logsmith/logsmith_core.dart';

void main() {
  TerminalLogger? terminal;
  StdioCapture? stdioCapture;
  EnvironmentCapture? environmentCapture;
  TerminalColorMode? terminalColorMode;
  TerminalThemeMode? terminalThemeMode;
  MachineLogger? machine;
  FileLogger? file;
  FileRotation? rotation;
  FileTimeRotationMode? rotationMode;
  FileTextLayout? textLayout;
  LogfmtNewlineMode? newlineMode;
  Theme? theme;
  ThemePair? themePair;
  BorderTheme? borderTheme;
  Style? style;
  Color? color;
  ColorProfile? colorProfile;
  AccentPalette? accentPalette;
  LevelBadge? levelBadge;
  ValueStyles? valueStyles;
  ErrorStyles? errorStyles;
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
  LogfmtRecordSerializer? logfmtSerializer;
  TextRecordSerializer? textSerializer;
  YamlRecordSerializer? yamlSerializer;
  TomlRecordSerializer? tomlSerializer;
  MaceRecordSerializer? maceSerializer;
  final schema = machineRecordToValueTree;
  final diagnostics = runWithAdapterDiagnosticSink;
  final logger = defaultLogger;
  trace('top level');
  debug('top level');
  info('top level');
  success('top level');
  warning('top level');
  error('top level');
  fatal('top level');
  print('$terminal$stdioCapture$environmentCapture$terminalColorMode'
      '$terminalThemeMode$machine$file'
      '$rotation$rotationMode$textLayout$newlineMode$theme$themePair'
      '$borderTheme$style$color$colorProfile$accentPalette$levelBadge'
      '$valueStyles$errorStyles$handler$policy$fileSink$rotatingFileSink'
      '$ansiSink$recordAwareSink$asyncHandler$emitter$kind$colorPolicy'
      '$terminalCapabilities$jsonSerializer$logfmtSerializer'
      '$textSerializer$yamlSerializer$tomlSerializer$maceSerializer'
      '$schema$diagnostics$logger');
}
''');

        final forbiddenResult = await Process.run('dart', [
          'analyze',
          forbidden.path,
        ]);
        final forbiddenOutput =
            '${forbiddenResult.stdout}\n${forbiddenResult.stderr}';
        expect(forbiddenResult.exitCode, isNot(0));
        for (final symbol in [
          'TerminalLogger',
          'StdioCapture',
          'EnvironmentCapture',
          'TerminalColorMode',
          'TerminalThemeMode',
          'MachineLogger',
          'FileLogger',
          'FileRotation',
          'FileTimeRotationMode',
          'FileTextLayout',
          'LogfmtNewlineMode',
          'Theme',
          'ThemePair',
          'BorderTheme',
          'Style',
          'Color',
          'ColorProfile',
          'AccentPalette',
          'LevelBadge',
          'ValueStyles',
          'ErrorStyles',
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
          'LogfmtRecordSerializer',
          'TextRecordSerializer',
          'YamlRecordSerializer',
          'TomlRecordSerializer',
          'MaceRecordSerializer',
        ]) {
          expect(
            forbiddenOutput,
            contains("Undefined class '$symbol'"),
            reason: '$symbol must not be exported by logsmith_core.dart',
          );
        }
        for (final symbol in [
          'machineRecordToValueTree',
          'runWithAdapterDiagnosticSink',
          'defaultLogger',
        ]) {
          expect(
            forbiddenOutput,
            contains("Undefined name '$symbol'"),
            reason: '$symbol must not be exported by logsmith_core.dart',
          );
        }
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
            reason: '$symbol must not be exported by logsmith_core.dart',
          );
        }
      } finally {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      }
    });
  });
}
