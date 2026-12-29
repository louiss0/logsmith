import 'package:logsmith/logsmith_core.dart';

/// Demonstrates application-defined severities with `Level.custom` and
/// extension methods.
///
/// Custom levels are application-defined severities, not tags or categories.
/// They order numerically with the built-in levels, participate in runtime
/// filtering, and keep their stable name and numeric value in structured
/// output. Applications define their own constants and extension methods; the
/// package does not add a mutable log-type registry.
const noticeLevel = Level.custom(2, 'NOTICE');
const auditLevel = Level.custom(6, 'AUDIT');

extension CustomLevels on Logger {
  /// Logs at the application-defined `NOTICE` severity.
  void notice(String message, {Map<String, Object?> attrs = const {}}) {
    log(noticeLevel, message, attrs: attrs);
  }

  /// Logs at the application-defined `AUDIT` severity.
  void audit(String message, {Map<String, Object?> attrs = const {}}) {
    log(auditLevel, message, attrs: attrs);
  }
}

void main() {
  _captureAndIdentity();
  _numericFiltering();
  _structuredOutput();
  print('custom levels example complete');
}

void _captureAndIdentity() {
  final records = <Record>[];
  final log = CallbackLogger(records.add, name: 'billing');

  log.notice('retry budget nearly exhausted', attrs: {'remaining': 2});
  log.audit('invoice approved', attrs: {'invoice_id': 42});

  if (records.length != 2) {
    throw StateError('expected two records, got ${records.length}');
  }
  final notice = records[0];
  if (notice.level != noticeLevel ||
      notice.level.value != 2 ||
      notice.level.name != 'NOTICE') {
    throw StateError('unexpected custom level: ${notice.level}');
  }
  final audit = records[1];
  if (audit.level != auditLevel ||
      audit.level.value != 6 ||
      audit.level.name != 'AUDIT') {
    throw StateError('unexpected custom level: ${audit.level}');
  }
  if (audit.level <= notice.level) {
    throw StateError('custom levels must order numerically');
  }
}

void _numericFiltering() {
  final records = <Record>[];
  final controller = RuntimeController()..minimumLevel = noticeLevel;
  final log = ControlledLogger(
    CallbackLogger(records.add, name: 'billing'),
    controller: controller,
  );

  // Custom levels filter by numeric value alongside built-in levels.
  log.debug('below the notice minimum');
  log.notice('notice admitted');
  log.audit('audit admitted');
  log.warning('warning admitted');

  final delivered = records.map((record) => record.message).toList();
  if (delivered.join('|') !=
      'notice admitted|audit admitted|warning admitted') {
    throw StateError('unexpected delivered messages: $delivered');
  }
  if (controller.counters.filtered != 1) {
    throw StateError('expected one filtered event, got ${controller.counters}');
  }
}

void _structuredOutput() {
  final buffer = StringBuffer();
  final log = SinkLogger(buffer, errorThreshold: null, name: 'billing');

  log.notice('retry budget nearly exhausted', attrs: {'remaining': 2});
  final frame = buffer.toString().trimRight();

  if (!frame.contains('"level":"NOTICE"') ||
      !frame.contains('"levelValue":2')) {
    throw StateError('custom level was not preserved in output: $frame');
  }
  print('structured custom level frame: $frame');
}
