import 'dart:io';

import 'package:logsmith/logsmith.dart';

String pathIn(Directory directory, String fileName) =>
    '${directory.path}${Platform.pathSeparator}$fileName';

Future<void> main(List<String> args) async {
  final output = args.isEmpty
      ? Directory(
          '${Directory.systemTemp.path}${Platform.pathSeparator}'
          'logsmith-composite-example-$pid',
        )
      : Directory(args.first);
  if (!output.existsSync()) output.createSync(recursive: true);

  final filePath = pathIn(output, 'orders.jsonl');
  final terminal = TerminalLogger.singleLine(
    name: 'orders',
    themeMode: TerminalThemeMode.passive,
  );
  final file = FileLogger(
    filePath,
    name: 'orders',
    append: false,
    onError: (error, stackTrace) {
      stderr.writeln('file child failed: $error');
    },
  );

  final log = CompositeLogger([terminal, file]);
  final order = log.withAttrs({
    'order_id': 'ord-7341',
    'customer_id': 'cus_91',
  });

  order.info('order accepted', attrs: {'total': 42.50, 'currency': 'USD'});
  order.warning(
    'fraud review required',
    attrs: {'score': 0.91, 'review_queue': 'manual'},
  );
  order.success('order fulfilled', attrs: {'warehouse': 'east-2'});

  await log.close();

  stdout.writeln('The same events were written to the terminal and $filePath.');
}
