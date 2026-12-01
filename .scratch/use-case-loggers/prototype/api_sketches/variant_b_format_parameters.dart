// THROWAWAY PROTOTYPE — not production API.
// Variant B: use-case classes expose compact parameter-driven constructors.

import 'prototype_core.dart';

enum TerminalKind { singleLine, multiline, boxed }

enum MachineFormat { json, logfmt }

enum FileFormat { text, jsonLines, logfmt, yaml, toml, mace }

final class FileRotation {
  const FileRotation.size({required this.maxBytes, this.maxFiles = 5});

  final int maxBytes;
  final int maxFiles;

  @override
  String toString() => 'rotate(${maxBytes}b,$maxFiles)';
}

final class TerminalLogger extends LoggerCore {
  TerminalLogger({
    TerminalKind kind = TerminalKind.singleLine,
    super.name,
    bool adaptiveTheme = false,
  }) : super('terminal/$kind adaptive=$adaptiveTheme');
}

final class MachineLogger extends LoggerCore {
  MachineLogger({MachineFormat format = MachineFormat.json, super.name})
    : super('machine/$format');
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
  final console = TerminalLogger(name: 'billing');
  console.info('invoice charged', attrs: {'amount': 19.99});

  final machine = MachineLogger(name: 'worker');
  machine.info('job completed', attrs: {'job_id': 42});

  final file = FileLogger('app.jsonl', name: 'app');
  file.warning('disk pressure', attrs: {'free_mb': 128});

  final quiet = SilentLogger(name: 'disabled');
  quiet.error('this goes nowhere');

  print('--- advanced call sites ---');
  final boxed = TerminalLogger(
    kind: TerminalKind.boxed,
    name: 'release',
    adaptiveTheme: true,
  );
  boxed.success('deployment complete');

  final machineLogfmt = MachineLogger(
    format: MachineFormat.logfmt,
    name: 'worker',
  );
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
