import 'package:logsmith/logsmith.dart';

/// Demonstrates named timers with the portable `TimerLogger` adapter.
///
/// `TimerLogger` owns timer-family state (deterministic instance IDs, the
/// active label registry, and monotonic start times) and wraps any `Logger`.
/// A `ManualTimeSource` makes the measured durations deterministic for this
/// example; production code uses the default `SystemTimeSource`.
///
/// Each named timer emits a `start` record and a terminal `end` record carrying
/// `logsmith.timer` identity, outcome, and typed duration. Terminal text
/// renders durations in adaptive compact units (`12.5ms`, `842µs`, `1.4s`),
/// while structured formats keep integer microseconds.
void main() {
  _namedTimers();
}

void _namedTimers() {
  final time = ManualTimeSource();
  final log = TimerLogger(
    TerminalLogger.singleLine(
      name: 'checkout',
      colorMode: TerminalColorMode.never,
    ),
    timeSource: time,
  );

  // Handle-based success: the explicit handle finalizes this timer instance.
  final load = log.startTimer('load', attrs: {'route': '/orders'});
  time.advance(const Duration(microseconds: 12500));
  load.end(attrs: {'rows': 3});

  // Explicit cancellation is a warning outcome and never cancels app work.
  final fetch = log.startTimer('fetch');
  time.advance(const Duration(microseconds: 842));
  fetch.cancel(attrs: {'reason': 'superseded'});

  // Label convenience targets the most recent active timer with that label.
  // Supplying an error makes the terminal outcome a failure.
  log.startTimer('parse');
  time.advance(const Duration(milliseconds: 1400));
  log.endTimer(
    'parse',
    error: const FormatException('malformed payload'),
    stackTrace: StackTrace.fromString('package:app/parse.dart 12:3'),
  );
}
