import 'package:logsmith/logsmith.dart';

/// Shows where generic filtering and custom behavior belong in v3.
///
/// Generic filtering is runtime control: use `RuntimeController` with
/// `ControlledLogger` instead of writing a handwritten minimum-level logger.
/// The controller owns numeric minimum levels, the disabled state, pause with
/// bounded replay, repeat coalescing, and counters, and `withAttrs`
/// derivations share the same controller state.
///
/// Controlled inheritance remains the deepest custom extension seam for a
/// legitimate custom destination or consumer whose behavior is not just
/// filtering. This example shows a small in-memory destination that follows
/// the built-in logger contract: validate and snapshot attrs, preserve
/// explicit nulls, merge persistent and call-site attrs with the universal
/// deep recursive rules, capture a stack trace for errors, contain output
/// failures, and share state across `withAttrs` derivations.
void main() {
  _runtimeFiltering();
  _customDestination();
  print('custom logger example complete');
}

void _runtimeFiltering() {
  final controller = RuntimeController()..minimumLevel = Level.warning;
  final log = ControlledLogger(
    TerminalLogger.singleLine(name: 'background-worker'),
    controller: controller,
  );

  log.info('this message is filtered out');
  log.warning(
    'cache is close to capacity',
    attrs: {'used_percent': 87, 'policy': 'drop-oldest'},
  );
  log.error(
    'cache refresh failed',
    attrs: {'retry_in': const Duration(seconds: 30)},
    error: StateError('origin timeout'),
  );
  print('filtered by runtime control: ${controller.counters.filtered}');
}

void _customDestination() {
  final memory = MemoryLogger(name: 'memory');
  memory.info('captured by the custom destination', attrs: {'rows': 3});
  memory
      .withAttrs({
        'db': {'host': 'db.internal'},
      })
      .warning(
        'derived destination',
        attrs: {
          'db': {'port': 6000},
        },
      );

  if (memory.records.length != 2) {
    throw StateError('expected two records, got ${memory.records.length}');
  }
  final merged = memory.records[1].attrs['db'];
  if (merged is! Map ||
      merged['host'] != 'db.internal' ||
      merged['port'] != 6000) {
    throw StateError('custom destination did not deep-merge attrs: $merged');
  }
  print('custom destination records:');
  for (final record in memory.records) {
    print('  ${record.level.name} ${record.message} attrs=${record.attrs}');
  }
}

final class MemoryLogger extends Logger {
  MemoryLogger({super.name})
    : _persistentAttrs = const {},
      records = <Record>[];

  MemoryLogger._(this._persistentAttrs, this.records, {super.name});

  final Map<String, Object?> _persistentAttrs;
  final List<Record> records;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    records.add(
      Record(
        time: DateTime.now(),
        level: level,
        message: message,
        attrs: _mergeAttrs(_persistentAttrs, attrs),
        name: name,
        error: error,
        stackTrace: error != null && stackTrace == null
            ? StackTrace.current
            : stackTrace,
      ),
    );
  }

  @override
  MemoryLogger withAttrs(Map<String, Object?> attrs) {
    final merged = _mergeAttrs(_persistentAttrs, attrs);
    // Validate and snapshot persistent attrs with the shared Record rules.
    final snapshot = Record(
      time: DateTime.now(),
      level: Level.info,
      message: '',
      attrs: merged,
    ).attrs;
    return MemoryLogger._(snapshot, records, name: name);
  }
}

/// Universal deep recursive merge: colliding maps merge, while scalars,
/// explicit nulls, and mixed map/non-map collisions keep the later value.
Map<String, Object?> _mergeAttrs(
  Map<String, Object?> earlier,
  Map<String, Object?> later,
) {
  final merged = <String, Object?>{...earlier};
  for (final MapEntry(:key, :value) in later.entries) {
    final existing = merged[key];
    if (existing is Map<String, Object?> && value is Map<String, Object?>) {
      merged[key] = _mergeAttrs(existing, value);
    } else {
      merged[key] = value;
    }
  }
  return merged;
}
