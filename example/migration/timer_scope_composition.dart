import 'package:logsmith/logsmith_core.dart';

/// Shows timer and visual-scope composition in a v3 pipeline.
///
/// Canonical composition is `timed(control(async(destination)))`: measurement
/// happens before runtime control and asynchronous delivery, while emitted
/// lifecycle records remain ordinary records for the inner pipeline. Scopes and
/// grouping delegate timer capability when the inner pipeline is timer-capable.
/// `ManualTimeSource` keeps measured durations deterministic for this example;
/// production code uses the default `SystemTimeSource`.
Future<void> main() async {
  final time = ManualTimeSource();
  final records = <Record>[];
  final controller = RuntimeController(timeSource: time)
    ..minimumLevel = Level.info;
  final destination = AsyncLogger(
    CallbackLogger(records.add, name: 'checkout'),
  );
  final log = TimerLogger(
    ControlledLogger(destination, controller: controller),
    timeSource: time,
  );

  // Named timer with explicit handle.
  final load = log.startTimer('load', attrs: {'route': '/orders'});
  time.advance(const Duration(milliseconds: 12));
  load.end(attrs: {'rows': 3});

  // Scoped operation timers nest through the measurement context.
  final total = log.time('request', (measure) {
    time.advance(const Duration(milliseconds: 2));
    return measure.time('query', (_) {
      time.advance(const Duration(milliseconds: 4));
      return 3;
    });
  });
  if (total != 3) {
    throw StateError('unexpected operation result: $total');
  }

  // A visual scope measures its own lifetime and delegates timer capability.
  final scope = log.startScope('checkout', attrs: {'order_id': 'ord-1'});
  final payment = scope.startTimer('payment', attrs: {'method': 'card'});
  time.advance(const Duration(milliseconds: 5));
  payment.end();
  time.advance(const Duration(milliseconds: 5));
  scope.end();

  // Grouping composes with timer capability: grouped attrs nest under the
  // group path while logsmith.timer stays top-level.
  final grouped = log.withGroup('db');
  final replica = grouped.startTimer('replica', attrs: {'table': 'orders'});
  time.advance(const Duration(milliseconds: 1));
  replica.end();

  await log.close();

  if (records.length != 12) {
    throw StateError('expected 12 lifecycle records, got ${records.length}');
  }
  final loadEnd = _timer(records[1]);
  if (loadEnd['id'] != 'timer-1' ||
      loadEnd['outcome'] != 'success' ||
      loadEnd['duration'] != const Duration(milliseconds: 12)) {
    throw StateError('unexpected named timer end: $loadEnd');
  }
  final requestEnd = _timer(records[5]);
  if (requestEnd['duration'] != const Duration(milliseconds: 6)) {
    throw StateError('unexpected request operation duration: $requestEnd');
  }
  final scopeEnd = _scope(records[9]);
  if (scopeEnd['outcome'] != 'success' ||
      scopeEnd['duration'] != const Duration(milliseconds: 10)) {
    throw StateError('unexpected scope end: $scopeEnd');
  }
  final replicaEnd = records[11];
  final db = replicaEnd.attrs['db'];
  final replicaTimer = _timer(replicaEnd);
  if (db is! Map ||
      db['table'] != 'orders' ||
      replicaTimer['id'] != 'timer-5' ||
      replicaTimer['duration'] != const Duration(milliseconds: 1)) {
    throw StateError('unexpected grouped timer end: ${replicaEnd.attrs}');
  }

  print('lifecycle records: ${records.length}');
  print('named timer end: $loadEnd');
  print('scope end: $scopeEnd');
  print('grouped timer end: ${replicaEnd.attrs}');
}

Map<String, Object?> _timer(Record record) =>
    ((record.attrs['logsmith']! as Map)['timer']! as Map)
        .cast<String, Object?>();

Map<String, Object?> _scope(Record record) =>
    ((record.attrs['logsmith']! as Map)['scope']! as Map)
        .cast<String, Object?>();
