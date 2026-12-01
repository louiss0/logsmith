// THROWAWAY PROTOTYPE — not production API.
// Variant C: use-case defaults stay terse; only common alternatives get names.

import 'prototype_core.dart';

enum FileFormat { text, jsonLines, logfmt, yaml, toml, mace }

final class FileRotation {
  const FileRotation.size({required this.maxBytes, this.maxFiles = 5});

  final int maxBytes;
  final int maxFiles;

  @override
  String toString() => 'rotate(${maxBytes}b,$maxFiles)';
}

final class TerminalLogger extends LoggerCore {
  TerminalLogger.singleLine({super.name, bool adaptiveTheme = false})
    : super('terminal/singleLine adaptive=$adaptiveTheme');

  TerminalLogger.multiline({super.name, bool adaptiveTheme = false})
    : super('terminal/multiline adaptive=$adaptiveTheme');

  TerminalLogger.boxed({super.name, bool adaptiveTheme = false})
    : super('terminal/boxed adaptive=$adaptiveTheme');
}

final class MachineLogger extends LoggerCore {
  MachineLogger({super.name}) : super('machine/jsonLines');

  MachineLogger.logfmt({super.name}) : super('machine/logfmt');
}

final class FileLogger extends LoggerCore {
  FileLogger(
    String path, {
    FileFormat format = FileFormat.jsonLines,
    FileRotation? rotation,
    super.name,
  }) : super('file/$format path=$path rotation=$rotation');
}

final class SilentLogger extends LoggerCore {
  SilentLogger({super.name}) : super('silent');
}

void main() {
  print('--- simple call sites ---');
  final console = TerminalLogger.singleLine(name: 'billing');
  console.info('invoice charged', attrs: {'amount': 19.99});

  final machine = MachineLogger(name: 'worker');
  machine.info('job completed', attrs: {'job_id': 42});

  final file = FileLogger('app.jsonl', name: 'app');
  file.warning('disk pressure', attrs: {'free_mb': 128});

  final quiet = SilentLogger(name: 'disabled');
  quiet.error('this goes nowhere');

  print('--- advanced call sites ---');
  final boxed = TerminalLogger.boxed(name: 'release', adaptiveTheme: true);
  boxed.success('deployment complete');

  final machineLogfmt = MachineLogger.logfmt(name: 'worker');
  machineLogfmt.info('job completed', attrs: {'job_id': 43});

  final audit = FileLogger(
    'audit.log',
    format: FileFormat.logfmt,
    rotation: const FileRotation.size(maxBytes: 1024 * 1024, maxFiles: 7),
    name: 'audit',
  );
  audit.error('permission denied', attrs: {'resource': '/admin'});

  final requestLog = console.withAttrs({'request_id': 'req-42'});
  requestLog.info('charge confirmed');

  print('--- shared interface ---');
  exerciseSharedInterface([console, machine, file, quiet]);
}
