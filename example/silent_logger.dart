import 'dart:io';

import 'package:logsmith/logsmith.dart';

Logger createBackupLogger({required bool verbose}) {
  if (verbose) {
    return TerminalLogger.singleLine(
      name: 'backup',
      themeMode: TerminalThemeMode.passive,
    );
  }
  return SilentLogger(name: 'backup');
}

void runBackup(Logger log) {
  final job = log.withAttrs({'job': 'nightly-backup'});

  job.info('backup started', attrs: {'target': 'customer-database'});
  job.success(
    'snapshot uploaded',
    attrs: {'bytes': 2147483648, 'duration': const Duration(minutes: 7)},
  );
  job.warning(
    'retention cleanup skipped one object',
    attrs: {'object': 'archive/incomplete.manifest'},
  );
}

void main(List<String> args) {
  final verbose = args.contains('--verbose');
  final log = createBackupLogger(verbose: verbose);

  runBackup(log);

  if (!verbose) {
    stdout.writeln(
      'Backup finished with logging disabled. '
      'Run with --verbose to use a terminal logger instead.',
    );
  }
}
