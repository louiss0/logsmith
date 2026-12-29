import 'package:logsmith/logsmith.dart';

/// Demonstrates named timers and scoped operation timers with the portable
/// `TimerLogger` adapter.
///
/// `TimerLogger` owns timer-family state (deterministic instance IDs, the
/// active label registry, and monotonic start times) and wraps any `Logger`.
/// A `ManualTimeSource` makes the measured durations deterministic for this
/// example; production code uses the default `SystemTimeSource`.
///
/// Named timers emit `logsmith.timer` records with an `id`, `label`, `phase`,
/// and terminal `outcome` plus typed `duration`. Scoped operation timers add
/// ordered `path`, one-based `depth`, and `parent_id` when nested. Terminal
/// text renders durations in adaptive compact units (`12.5ms`, `842µs`,
/// `1.4s`), while structured formats keep integer microseconds.
Future<void> main() async {
  _namedTimers();
  await _scopedOperations();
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

Future<void> _scopedOperations() async {
  final time = ManualTimeSource();
  final log = TimerLogger(
    TerminalLogger.singleLine(
      name: 'checkout',
      colorMode: TerminalColorMode.never,
    ),
    timeSource: time,
  );

  // Manual operation handle: explicit end with success or failure metadata.
  final job = log.startOperation('job', attrs: {'queue': 'mail'});
  time.advance(const Duration(milliseconds: 25));
  job.end(attrs: {'items': 4});

  // Lexical sync operations nest through the measurement context. Child
  // records carry parent_id, ordered path, and one-based depth.
  log.time('request', (measure) {
    time.advance(const Duration(milliseconds: 2));
    final total = measure.time('query', (_) {
      time.advance(const Duration(milliseconds: 12));
      return 3;
    }, attrs: {'table': 'orders'});
    print('query returned $total rows');
  }, attrs: {'route': '/orders'});

  // Asynchronous lexical operations end when the returned future settles.
  await log.timeAsync('fetch', (measure) async {
    time.advance(const Duration(milliseconds: 842));
    await measure.timeAsync('decode', (_) async {
      time.advance(const Duration(microseconds: 500));
    });
  }, attrs: {'upstream': 'inventory'});

  // Lexical failures record a failure outcome and rethrow unchanged.
  try {
    log.time('parse', (measure) {
      time.advance(const Duration(milliseconds: 4));
      throw const FormatException('malformed payload');
    });
  } on FormatException catch (error) {
    print('parse rethrew: $error');
  }

  // Cancellation is an explicit warning outcome and never cancels app work.
  final cancelled = log.startOperation('upload');
  time.advance(const Duration(milliseconds: 9));
  cancelled.cancel(attrs: {'reason': 'superseded'});
}
