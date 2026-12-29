import 'package:logsmith/logsmith_core.dart';

/// Demonstrates explicit runtime control over a composed logger.
///
/// `RuntimeController` owns admission state for one controlled pipeline and
/// `ControlledLogger` applies it around an inner logger. This example covers
/// numeric level filtering, the disabled state, pause with a bounded replay
/// buffer, counters and hooks, and compositional placement around asynchronous
/// and composite loggers.
///
/// Repeat coalescing is configured through `controller.repeatPolicy` with a
/// `RepeatCoalescingPolicy`; its default is disabled, so no event is
/// suppressed unless a policy is explicitly assigned.
Future<void> main() async {
  _levelAndDisabledControls();
  _pauseAndReplay();
  await _composedControl();
}

void _levelAndDisabledControls() {
  final records = <Record>[];
  final controller = RuntimeController();
  final log = ControlledLogger(
    CallbackLogger(records.add, name: 'checkout'),
    controller: controller,
  );
  controller.onFiltered = (record) {
    print('filtered: ${record.level.name} ${record.message}');
  };

  // Defaults suppress nothing: trace minimum, enabled, not paused.
  log.trace('allowed by default');

  controller.minimumLevel = Level.warning;
  log.info('below the warning minimum');
  log.success('success shares the info threshold');

  // Filtering is numeric, so a success threshold also admits info.
  controller.minimumLevel = Level.success;
  log.info('info admitted at a success threshold');
  log.warning('warning admitted at a success threshold');

  controller.enabled = false;
  log.fatal('fatal suppressed while disabled');
  controller.enabled = true;

  print(
    'delivered: '
    '${records.map((record) => '${record.level.name}:${record.message}').join(', ')}',
  );
  print('counters: ${controller.counters}');
}

void _pauseAndReplay() {
  final records = <Record>[];
  final controller = RuntimeController();
  controller
    ..onReplayDropped = (record) {
      print('replay buffer overflow dropped: ${record.message}');
    }
    ..onReplayed = (record) {
      print(
        'replayed ${record.level.name}:${record.message} '
        'at ${record.time.toIso8601String()}',
      );
    };
  final log = ControlledLogger(
    CallbackLogger(records.add, name: 'worker'),
    controller: controller,
    replayCapacity: 3,
  );

  controller.pause();
  log
    ..info('buffered one')
    ..info('buffered two')
    ..info('buffered three')
    // The fourth event overflows the capacity of three and drops the oldest.
    ..info('buffered four')
    ..warning('buffered warning');

  // Controls are evaluated at replay time, not acceptance time.
  controller.minimumLevel = Level.warning;
  controller.resume();

  print(
    'replayed delivery: '
    '${records.map((record) => '${record.level.name}:${record.message}').join(', ')}',
  );
  print('counters: ${controller.counters}');
}

Future<void> _composedControl() async {
  final records = <Record>[];
  final asyncController = RuntimeController()..minimumLevel = Level.info;

  // Control outside async: suppressed events never consume queue capacity.
  final asyncLog = ControlledLogger(
    AsyncLogger(CallbackLogger(records.add, name: 'async-destination')),
    controller: asyncController,
  );
  asyncLog
    ..debug('filtered before entering the async queue')
    ..info('queued for asynchronous delivery');
  await asyncLog.flush();
  print('async delivery: ${records.single.message}');
  await asyncLog.close();

  // Control outside composite: one controller governs the whole fan-out.
  final fanOut = <String>[];
  final fanOutController = RuntimeController()..minimumLevel = Level.warning;
  final fanOutLog = ControlledLogger(
    CompositeLogger([
      CallbackLogger((record) => fanOut.add('first:${record.message}')),
      CallbackLogger((record) => fanOut.add('second:${record.message}')),
    ]),
    controller: fanOutController,
  );
  fanOutLog
    ..info('filtered for every destination')
    ..warning('delivered to every destination');
  print('fan-out: ${fanOut.join(', ')}');
  print('fan-out counters: ${fanOutController.counters}');
}
