import 'dart:io';

import 'package:logsmith/logsmith.dart';

Future<void> main() async {
  final json = MachineLogger(name: 'audit');
  final prettyJson = MachineLogger(jsonIndent: 2);
  final logfmt = MachineLogger.logfmt();
  final stdoutOnly = MachineLogger(stderrThreshold: null);

  json.info('compact JSON Lines event');
  prettyJson.info('multiline JSON event');
  logfmt.info('logfmt event');
  stdoutOnly.error('routed to stdout');

  final directory = await Directory.systemTemp.createTemp(
    'logsmith-migration-',
  );
  try {
    final path = '${directory.path}${Platform.pathSeparator}app.jsonl';
    final errors = <Object>[];
    final file = FileLogger(
      path,
      append: false,
      rotation: FileRotation.size(maxBytes: 1024 * 1024, maxFiles: 5),
      onError: (error, stackTrace) => errors.add(error),
    );

    file.info('written as compact JSON Lines');
    await file.flush();

    final async = AsyncLogger(
      file,
      capacity: 1024,
      onError: (error, stackTrace) => errors.add(error),
    );
    async.info('accepted asynchronously');
    await async.close();

    if (errors.isNotEmpty) {
      throw StateError('file example reported errors: $errors');
    }
  } finally {
    if (directory.existsSync()) {
      await directory.delete(recursive: true);
    }
  }
}
