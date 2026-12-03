import 'dart:io';

import 'package:logsmith/logsmith.dart';

void main() {
  final countsByLevel = <String, int>{};
  final alerts = <Record>[];

  final log = CallbackLogger(
    (record) {
      countsByLevel.update(
        record.level.name,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
      if (record.level >= Level.warning) alerts.add(record);
    },
    name: 'usage-metrics',
    onError: (error, stackTrace) {
      stderr.writeln('callback export failed: $error');
    },
  );

  final job = log.withAttrs({'job': 'nightly-rollup'});

  job.info('rollup started', attrs: {'shard_count': 8});
  job.success('rollup completed', attrs: {'rows': 182344});
  job.warning(
    'one shard exceeded its latency budget',
    attrs: {'shard': 6, 'latency': const Duration(seconds: 12)},
  );

  try {
    throw StateError('summary export endpoint returned 503');
  } catch (error, stackTrace) {
    job.error(
      'summary export failed',
      attrs: {'retryable': true},
      error: error,
      stackTrace: stackTrace,
    );
  }

  stdout.writeln('Callback counts by level: $countsByLevel');
  stdout.writeln('Warning-or-error records captured for alerting:');
  for (final record in alerts) {
    stdout.writeln(
      '- ${record.level.name}: ${record.message} attrs=${record.attrs}',
    );
  }
}
