import 'package:logsmith/logsmith_core.dart';

/// Shows how tests capture immutable `Record` values and control time.
///
/// Tests use `CallbackLogger` for record capture, `SilentLogger` when only
/// validation matters, handwritten controlled-inheritance fakes when a test
/// needs a custom destination, and `ManualTimeSource` for deterministic timer
/// and repeat windows. There is no public mock type and no `testing.dart`
/// utility in logsmith.
Future<void> main() async {
  _immutableRecordCapture();
  _silentValidation();
  await _deterministicTimerAndRepeat();
  print('testing records example complete');
}

void _immutableRecordCapture() {
  final records = <Record>[];
  final log = CallbackLogger(
    records.add,
    name: 'service',
  ).withAttrs({'service': 'billing'});

  log.info('invoice created', attrs: {'invoice_id': 42});
  log.error(
    'invoice failed',
    attrs: {'invoice_id': 42},
    error: StateError('timeout'),
    stackTrace: StackTrace.fromString('package:app/invoice.dart 9:1'),
  );

  if (records.length != 2) {
    throw StateError('expected two records, got ${records.length}');
  }
  final record = records.first;
  if (record.level != Level.info ||
      record.message != 'invoice created' ||
      record.name != 'service' ||
      record.attrs['service'] != 'billing' ||
      record.attrs['invoice_id'] != 42) {
    throw StateError('unexpected record: $record');
  }

  // Captured Record attrs are unmodifiable snapshots.
  try {
    record.attrs['invoice_id'] = 7;
    throw StateError('Record attrs must be immutable');
  } on UnsupportedError {
    // Expected: Record attrs are unmodifiable.
  }

  final failure = records[1];
  if (failure.error is! StateError || failure.stackTrace == null) {
    throw StateError('error metadata was not captured: $failure');
  }

  // copyWith returns a new immutable Record without mutating the original.
  final copy = record.copyWith(attrs: {'invoice_id': 43});
  if (copy.attrs['invoice_id'] != 43 || record.attrs['invoice_id'] != 42) {
    throw StateError('copyWith must not mutate the original Record');
  }
}

void _silentValidation() {
  final silent = SilentLogger(name: 'disabled');
  silent.info('accepted and validated without output');

  try {
    silent.info('invalid attr', attrs: {'bad': Object()});
    throw StateError('invalid attrs must throw ArgumentError');
  } on ArgumentError {
    // Expected: SilentLogger still validates and snapshots attrs.
  }
}

Future<void> _deterministicTimerAndRepeat() async {
  final time = ManualTimeSource();
  final records = <Record>[];
  final controller = RuntimeController(timeSource: time)
    ..repeatPolicy = const RepeatCoalescingPolicy(
      window: Duration(seconds: 5),
      passThrough: 1,
    );
  final log = TimerLogger(
    ControlledLogger(
      CallbackLogger(records.add, name: 'worker'),
      controller: controller,
    ),
    timeSource: time,
  );

  final load = log.startTimer('load');
  time.advance(const Duration(milliseconds: 12));
  load.end();

  // Repeat coalescing windows advance deterministically with ManualTimeSource.
  log.warning('disk almost full');
  log.warning('disk almost full');
  time.advance(const Duration(seconds: 5));

  await log.close();

  if (records.length != 4) {
    throw StateError('expected four records, got ${records.length}');
  }
  final timerEnd = ((records[1].attrs['logsmith']! as Map)['timer']! as Map);
  if (timerEnd['duration'] != const Duration(milliseconds: 12)) {
    throw StateError('timer duration was not deterministic: $timerEnd');
  }
  final repeat = ((records[3].attrs['logsmith']! as Map)['repeat']! as Map);
  if (repeat['suppressed'] != 1 || controller.counters.coalesced != 1) {
    throw StateError('repeat coalescing was not deterministic: $repeat');
  }
  print('deterministic timer end: $timerEnd');
  print('deterministic repeat summary: $repeat');
}
