import 'dart:async';

import 'package:logsmith/logsmith.dart';

void runJob(Logger log) {
  log.info('job started', attrs: {'job': 'billing-import'});
}

void main() {
  final log = TerminalLogger.singleLine(name: 'app');
  runJob(log);
  log.info('started', attrs: {'port': 8080});

  final compact = TerminalLogger.singleLine(name: 'api');
  final expanded = TerminalLogger.multiline(name: 'worker');
  final framed = TerminalLogger.boxed(
    name: 'release',
    borderTheme: BorderTheme.rounded,
  );
  compact.info('one physical line');
  expanded.warning('preserved\nacross lines');
  framed.success('deployment complete');

  final exact = TerminalLogger.singleLine(
    theme: Themes.catppuccinLatte,
    themeMode: TerminalThemeMode.static,
    colorMode: TerminalColorMode.always,
    stderrThreshold: Level.error,
    maxMessageWidth: 120,
    maxValueWidth: 120,
  );
  exact.log(const Level.custom(2, 'NOTICE'), 'custom severity');

  final stdoutOnly = TerminalLogger.singleLine(stderrThreshold: null);
  stdoutOnly.error('still routed to stdout');

  final requestKey = Object();
  final zoned = TerminalLogger.singleLine(
    zoneAttrs: {'request_id': requestKey},
  );
  runZoned(
    () => zoned.info('carries request_id'),
    zoneValues: {requestKey: 'req-42'},
  );
}
