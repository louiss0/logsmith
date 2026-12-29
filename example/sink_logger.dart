import 'package:logsmith/logsmith_core.dart';

/// Demonstrates explicit primary/error sink routing with the portable
/// `SinkLogger`.
///
/// `SinkLogger` writes complete serialized frames to caller-supplied
/// `StringSink` instances. The first logger routes warning and more severe
/// records to an error sink using compact newline-terminated JSON. The second
/// uses an explicit null threshold to keep everything on one sink and supplies
/// a custom `RecordSerializer`.
void main() {
  final primary = StringBuffer();
  final errors = StringBuffer();

  final json = SinkLogger(
    primary,
    errorSink: errors,
    errorThreshold: Level.warning,
    name: 'audit',
  );

  json.info('request started', attrs: {'request_id': 'req-42'});
  json.warning('request slowed', attrs: {'duration_ms': 1200});
  json.error(
    'request failed',
    attrs: {'request_id': 'req-42'},
    error: StateError('timeout'),
    stackTrace: StackTrace.fromString('package:app/handler.dart 12:3'),
  );

  print('Primary JSON frames:');
  print(primary.toString().trimRight());
  print('Error JSON frames:');
  print(errors.toString().trimRight());

  final singleSink = StringBuffer();
  final compact = SinkLogger(
    singleSink,
    errorThreshold: null,
    serializer: const _KeyValueSerializer(),
    name: 'billing',
  ).withAttrs({'service': 'billing'});

  compact.info('invoice created', attrs: {'invoice_id': 42});
  compact.fatal('fatal stays on the primary sink');

  print('Single sink with custom serializer:');
  print(singleSink.toString().trimRight());
}

final class _KeyValueSerializer implements RecordSerializer {
  const _KeyValueSerializer();

  @override
  String encode(Record record) =>
      '${record.level.name} ${record.message} attrs=${record.attrs}\n';
}
