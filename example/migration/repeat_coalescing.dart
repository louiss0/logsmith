import 'package:logsmith/logsmith_core.dart';

/// Replaces ad-hoc repeated-message suppression with repeat coalescing.
///
/// In v2, applications that wanted to avoid spam kept their own counters and
/// timestamps per message and dropped repeats by hand:
///
/// ```dart
/// // v2
/// final seen = <String, int>{};
/// void logOnce(String message) {
///   final count = seen.update(message, (value) => value + 1, ifAbsent: () => 1);
///   if (count <= 2) log.warning(message);
/// }
/// ```
///
/// In v3, assign a `RepeatCoalescingPolicy` to a `RuntimeController`. The
/// policy suppresses consecutive repeats beyond `passThrough` inside a sliding
/// inactivity `window` and emits one structured summary when the burst ends.
/// Distinct events are never rate-limited.
void main() {
  final time = ManualTimeSource();
  final records = <Record>[];
  final controller = RuntimeController(timeSource: time)
    ..repeatPolicy = const RepeatCoalescingPolicy(
      window: Duration(seconds: 5),
      passThrough: 2,
    )
    ..onCoalesced = (record) {
      print('coalesced ${record.level.name}: ${record.message}');
    };
  final log = ControlledLogger(
    CallbackLogger(records.add, name: 'sync'),
    controller: controller,
  );

  // The first two consecutive copies pass through; later matching repeats are
  // suppressed and counted.
  log.warning('upstream timeout');
  log.warning('upstream timeout');
  log.warning('upstream timeout');
  log.warning('upstream timeout');

  // Advancing deterministic time past the quiet window ends the burst and
  // emits one summary at the repeated record's level.
  time.advance(const Duration(seconds: 5));

  // A different effective event is never rate-limited.
  log.info('sync completed');

  if (records.length != 4) {
    throw StateError('expected 4 records, got ${records.length}');
  }
  if (controller.counters.coalesced != 2) {
    throw StateError('expected 2 coalesced events, got ${controller.counters}');
  }
  final summary = records[2];
  final logsmith = summary.attrs['logsmith'];
  final repeat = logsmith is Map ? logsmith['repeat'] : null;
  if (summary.message != 'upstream timeout' ||
      summary.level != Level.warning ||
      repeat is! Map ||
      repeat['suppressed'] != 2 ||
      repeat['window'] != const Duration(seconds: 5) ||
      repeat['pass_through'] != 2) {
    throw StateError('unexpected repeat summary: ${summary.attrs}');
  }

  print('delivered: ${records.map((record) => record.message).join(', ')}');
  print('repeat summary: $repeat');
  print('counters: ${controller.counters}');
}
