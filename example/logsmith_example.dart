import 'dart:io';

import 'package:logsmith/logsmith.dart';

Future<void> main() async {
  final terminal = TerminalLogger.singleLine(name: 'example');
  terminal.info('application started', attrs: {'port': 8080});
  terminal.withAttrs({'request_id': 'req-42'}).success('request accepted');

  TerminalLogger.multiline(name: 'worker').warning(
    'retrying\nupstream unavailable',
    attrs: {
      'retry': {'attempt': 2, 'delay': const Duration(milliseconds: 250)},
    },
  );

  final machine = MachineLogger(name: 'audit');
  machine.info('machine-readable event', attrs: {'ok': true});

  final directory = await Directory.systemTemp.createTemp('logsmith-example-');
  try {
    final path = '${directory.path}${Platform.pathSeparator}events.jsonl';
    final file = FileLogger(path, name: 'audit', append: false);
    file.info('signed in', attrs: {'user_id': 42});
    file.error('permission denied', attrs: {'resource': '/admin'});
    await file.close();

    stdout.writeln('\nFile JSON Lines:\n${await File(path).readAsString()}');
  } finally {
    if (directory.existsSync()) {
      await directory.delete(recursive: true);
    }
  }
}
