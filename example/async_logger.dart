import 'dart:io';

import 'package:logsmith/logsmith.dart';

String pathIn(Directory directory, String fileName) =>
    '${directory.path}${Platform.pathSeparator}$fileName';

Future<void> main(List<String> args) async {
  final output = args.isEmpty
      ? Directory(
          '${Directory.systemTemp.path}${Platform.pathSeparator}'
          'logsmith-async-example-$pid',
        )
      : Directory(args.first);
  if (!output.existsSync()) output.createSync(recursive: true);

  final filePath = pathIn(output, 'import.jsonl');
  var deliveryErrors = 0;

  final file = FileLogger(
    filePath,
    name: 'import',
    append: false,
    onError: (error, stackTrace) {
      deliveryErrors++;
      stderr.writeln('file output failed: $error');
    },
  );

  final log = AsyncLogger(
    file,
    capacity: 64,
    onError: (error, stackTrace) {
      deliveryErrors++;
      stderr.writeln('async delivery failed: $error');
    },
  );

  final worker = log.withAttrs({'job': 'customer-import', 'shard': 3});

  for (var row = 1; row <= 40; row++) {
    worker.info('row accepted', attrs: {'row': row, 'customer_id': 'cus-$row'});
  }

  worker.success('import accepted', attrs: {'rows': 40});
  await log.close();

  stdout.writeln('Queued 41 events and closed the async logger cleanly.');
  stdout.writeln('Delivery errors: $deliveryErrors');
  stdout.writeln('Inspect $filePath');
}
