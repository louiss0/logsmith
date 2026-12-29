import 'dart:async';

import 'package:logsmith/logsmith_core.dart';

/// Demonstrates injectable monotonic time and cancellable scheduling.
///
/// Production code uses `SystemTimeSource`, which reads real monotonic elapsed
/// time and schedules through platform timers. Tests inject
/// `ManualTimeSource` and advance time explicitly so timer measurement and
/// repeat-coalescing windows are deterministic.
Future<void> main() async {
  await _productionDeadline();
  _deterministicWindow();
}

Future<void> _productionDeadline() async {
  final time = SystemTimeSource();
  final started = time.monotonicNow();
  final finished = Completer<void>();

  final handle = time.schedule(const Duration(milliseconds: 20), () {
    final elapsed = time.monotonicNow() - started;
    print('production: deadline fired after ${elapsed.inMilliseconds}ms');
    finished.complete();
  });

  await finished.future;
  handle.cancel();
  print('production: cancelling a completed callback is a no-op');
}

void _deterministicWindow() {
  final time = ManualTimeSource();
  final summaries = <String>[];
  ScheduledCallback? pendingExpiration;

  // A sliding inactivity window keeps at most one pending expiration callback
  // per burst, cancelling and rescheduling it as matching events arrive.
  void recordActivity(String event) {
    pendingExpiration?.cancel();
    pendingExpiration = time.schedule(
      const Duration(milliseconds: 100),
      () => summaries.add(
        'summary for $event at ${time.monotonicNow().inMilliseconds}ms',
      ),
    );
  }

  final cancelled = time.schedule(const Duration(milliseconds: 10), () {
    print('deterministic: this callback must never run');
  });
  cancelled.cancel();

  recordActivity('first');
  time.advance(const Duration(milliseconds: 60));
  recordActivity('second');
  time.advance(const Duration(milliseconds: 60));
  recordActivity('third');
  time.advance(const Duration(milliseconds: 99));
  print('deterministic: pending summaries at 219ms: ${summaries.length}');

  time.advance(const Duration(milliseconds: 1));
  print('deterministic: ${summaries.single}');
  print('deterministic: clock is ${time.monotonicNow().inMilliseconds}ms');
}
