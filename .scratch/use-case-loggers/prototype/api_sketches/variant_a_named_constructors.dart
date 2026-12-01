// THROWAWAY PROTOTYPE — not production API.
// Variant A: every meaningful choice gets a named constructor.

import 'prototype_core.dart';

final class TerminalLogger extends LoggerCore {
  TerminalLogger.singleLine({super.name, bool adaptiveTheme = false})
    : super('terminal/singleLine adaptive=$adaptiveTheme');

  TerminalLogger.multiline({super.name, bool adaptiveTheme = false})
    : super('terminal/multiline adaptive=$adaptiveTheme');

  TerminalLogger.boxed({super.name, bool adaptiveTheme = false})
    : super('terminal/boxed adaptive=$adaptiveTheme');
}

final class MachineLogger extends LoggerCore {
  MachineLogger.json({super.name}) : super('machine/json');

  MachineLogger.logfmt({super.name}) : super('machine/logfmt');
}

final class FileLogger extends LoggerCore {
  FileLogger.jsonLines(String path, {super.name})
    : super('file/jsonLines path=$path');

  FileLogger.logfmt(String path, {super.name})
    : super('file/logfmt path=$path');

  FileLogger.text(String path, {super.name})
    : super('file/text path=$path');

  FileLogger.yaml(String path, {super.name})
    : super('file/yaml path=$path');

  FileLogger.toml(String path, {super.name})
    : super('file/toml path=$path');

  FileLogger.mace(String path, {super.name})
    : super('file/mace path=$path');
}

final class SilentLogger extends LoggerCore {
  SilentLogger({super.name}) : super('silent');
}

void main() {
  print('--- simple call sites ---');
  final console = TerminalLogger.singleLine(name: 'billing');
  console.info('invoice charged', attrs: {'amount': 19.99});

  final machine = MachineLogger.json(name: 'worker');
  machine.info('job completed', attrs: {'job_id': 42});

  final file = FileLogger.jsonLines('app.jsonl', name: 'app');
  file.warning('disk pressure', attrs: {'free_mb': 128});

  final quiet = SilentLogger(name: 'disabled');
  quiet.error('this goes nowhere');

  print('--- advanced call sites ---');
  final boxed = TerminalLogger.boxed(name: 'release', adaptiveTheme: true);
  boxed.success('deployment complete');

  final machineLogfmt = MachineLogger.logfmt(name: 'worker');
  machineLogfmt.info('job completed', attrs: {'job_id': 43});

  final audit = FileLogger.logfmt('audit.log', name: 'audit');
  audit.error('permission denied', attrs: {'resource': '/admin'});

  final requestLog = console.withAttrs({'request_id': 'req-42'});
  requestLog.info('charge confirmed');

  print('--- shared interface ---');
  exerciseSharedInterface([console, machine, file, quiet]);
}
