import 'dart:io';

import 'package:logsmith/logsmith.dart';

String pathIn(Directory directory, String fileName) =>
    '${directory.path}${Platform.pathSeparator}$fileName';

Future<void> main(List<String> args) async {
  final output = args.isEmpty
      ? Directory(
          '${Directory.systemTemp.path}${Platform.pathSeparator}'
          'logsmith-file-example-$pid',
        )
      : Directory(args.first);
  if (!output.existsSync()) output.createSync(recursive: true);

  final jsonPath = pathIn(output, 'billing-audit.jsonl');
  final file = FileLogger(
    jsonPath,
    name: 'billing-audit',
    append: false,
    rotation: FileRotation.size(maxBytes: 1024, maxFiles: 2),
    flushOn: Level.warning,
    onError: (error, stackTrace) {
      stderr.writeln('file logging failed: $error');
    },
  );

  final audit = file.withAttrs({
    'service': 'billing',
    'environment': 'example',
  });

  for (var sequence = 1; sequence <= 6; sequence++) {
    audit.info(
      'invoice synchronized',
      attrs: {'invoice_id': 'inv-$sequence', 'sequence': sequence},
    );
  }

  audit.warning(
    'invoice synchronization lagged',
    attrs: {'lag': const Duration(seconds: 3)},
  );

  try {
    throw StateError('invoice ledger unavailable');
  } catch (error, stackTrace) {
    audit.error(
      'invoice synchronization failed',
      attrs: {'invoice_id': 'inv-6'},
      error: error,
      stackTrace: stackTrace,
    );
  }

  await file.close();

  final textPath = pathIn(output, 'worker.log');
  final text = FileLogger.text(
    textPath,
    name: 'billing-worker',
    layout: FileTextLayout.multiline,
    append: false,
  );
  text.warning(
    'upstream response was incomplete\nusing the last successful snapshot',
    attrs: {'snapshot_age': const Duration(minutes: 4)},
  );
  await text.close();

  stdout.writeln('Wrote example log artifacts to ${output.path}');
  stdout.writeln(
    'Inspect $jsonPath, its numbered rotation backups, and $textPath.',
  );
}
