import 'package:logsmith/logsmith_core.dart';

/// Replaces a handwritten minimum-level logger with runtime control.
///
/// In v2, generic filtering usually meant a custom `Logger` subclass that
/// compared the level to a fixed minimum and forwarded the rest:
///
/// ```dart
/// // v2
/// final class MinLevelLogger extends Logger {
///   MinLevelLogger(this._inner, this._minLevel);
///
///   final Logger _inner;
///   final Level _minLevel;
///
///   @override
///   void log(Level level, String message, {Map<String, Object?> attrs = const {}, Object? error, StackTrace? stackTrace}) {
///     if (level < _minLevel) return;
///     _inner.log(level, message, attrs: attrs, error: error, stackTrace: stackTrace);
///   }
///
///   @override
///   Logger withAttrs(Map<String, Object?> attrs) => MinLevelLogger(_inner.withAttrs(attrs), _minLevel);
/// }
/// ```
///
/// In v3, generic filtering is runtime control: `ControlledLogger` applies a
/// mutable `RuntimeController` around any inner logger. The controller also
/// owns the disabled state, pause with bounded replay, repeat coalescing, and
/// counters, and `withAttrs` derivations share the same controller state.
void main() {
  final records = <Record>[];
  final controller = RuntimeController();
  final log = ControlledLogger(
    CallbackLogger(records.add, name: 'background-worker'),
    controller: controller,
  );
  controller.onFiltered = (record) {
    print('filtered ${record.level.name}: ${record.message}');
  };

  // Defaults suppress nothing: trace minimum, enabled, not paused.
  log.trace('admitted by default');

  controller.minimumLevel = Level.warning;
  log.info('filtered by the minimum level');
  log.success('success shares info severity and is filtered too');

  // Filtering is numeric: info and success both have value 0.
  controller.minimumLevel = Level.success;
  log.info('info admitted at a success threshold');

  // enabled = false suppresses every event, including fatal.
  controller.enabled = false;
  log.fatal('suppressed while disabled');
  controller.enabled = true;

  // withAttrs derivatives share the controller and replay state.
  final worker = log.withAttrs({'component': 'cache'});
  controller.minimumLevel = Level.error;
  worker.warning('filtered through the derived logger');

  final delivered = records.map((record) => record.message).toList();
  if (delivered.join('|') !=
      'admitted by default|info admitted at a success threshold') {
    throw StateError('unexpected delivered messages: $delivered');
  }
  if (controller.counters.filtered != 4) {
    throw StateError('expected 4 filtered events, got ${controller.counters}');
  }

  print('delivered: ${delivered.join(', ')}');
  print('counters: ${controller.counters}');
}
