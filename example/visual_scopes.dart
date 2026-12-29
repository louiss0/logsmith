import 'dart:async';
import 'dart:convert';

import 'package:logsmith/logsmith.dart';

/// Demonstrates visual scopes: explicit manual and lexical lifetimes, nested
/// and interleaved scopes, outcome behavior, structured `logsmith.scope`
/// identity, terminal breadcrumb rendering, and timer capability delegation.
///
/// Visual scopes are distinct from structural attr grouping and timers. Scope
/// records carry stable identity under the reserved `logsmith.scope` object,
/// and terminal output renders compact breadcrumb paths, depth indentation,
/// and explicit begin/end markers without false tree-contiguity connectors.
Future<void> main() async {
  _manualInterleavedScopes();
  await _lexicalScopes();
  _timerInteraction();
  _machineIdentity();
  print('visual scopes example complete');
}

void _manualInterleavedScopes() {
  final time = ManualTimeSource();
  final log = TimerLogger(
    TerminalLogger.singleLine(
      name: 'checkout',
      colorMode: TerminalColorMode.never,
      stderrThreshold: null,
    ),
    timeSource: time,
  );

  // Manual scopes end only through explicit end/cancel. The first terminal
  // outcome wins; later terminal calls are harmless no-ops.
  final checkout = log.startScope('checkout', attrs: {'order_id': 'ord-1'});
  final payment = checkout.startScope('payment', attrs: {'method': 'card'});
  final inventory = log.startScope('inventory');

  // Interleaved member records carry their own membership identity. Logging
  // through the parent logger does not join a child scope.
  checkout.info('cart loaded');
  payment.info('capture started');
  inventory.warning('inventory response was slow');

  // withAttrs preserves scope membership and adds attrs without mutating the
  // original scope logger.
  final derived = checkout.withAttrs({'service': 'billing'});
  derived.info('billing prepared');

  payment.error('capture failed');
  time.advance(const Duration(milliseconds: 812));
  payment.cancel(attrs: {'reason': 'superseded'});
  time.advance(const Duration(milliseconds: 600));
  checkout.end();
  time.advance(const Duration(milliseconds: 500));
  inventory.end();
  inventory.end(); // No-op: first terminal outcome already won.
}

Future<void> _lexicalScopes() async {
  final records = <Record>[];
  final log = CallbackLogger(records.add, name: 'app');

  // Synchronous lexical scope: ends when the callback returns. Start attrs
  // carry forward to member and end records, and end attrs deep-merge over them.
  final total = log.scope('import', (scope) {
    scope.info('reading rows', attrs: {'batch': 1});
    return 3;
  }, attrs: {'source': 'csv'});
  _expectEquals(total, 3);
  _expectEquals(records.length, 3);
  _expectEquals(records.last.level, Level.success);
  _expectEquals(_scope(records.last)['outcome'], 'success');

  // A thrown error ends the scope as failure with normal Record error/stack
  // metadata, then is rethrown unchanged.
  try {
    log.scope<void>('import', (scope) {
      scope.info('before failure');
      throw const FormatException('malformed row');
    });
    throw StateError('lexical scope must rethrow the callback error');
  } on FormatException catch (error) {
    _expectEquals(error.message, 'malformed row');
  }

  // scopeAsync ends when the returned future settles. A failure records the
  // error and completes unchanged.
  final uploaded = await log.scopeAsync('sync', (scope) async {
    await Future<void>.delayed(const Duration(milliseconds: 1));
    scope.info('uploading');
    return 7;
  });
  _expectEquals(uploaded, 7);
  try {
    await log.scopeAsync<void>('sync', (scope) async {
      await Future<void>.value();
      throw StateError('upload failed');
    });
    throw StateError('async lexical scope must complete with the error');
  } on StateError catch (error) {
    _expectEquals(error.message, 'upload failed');
  }

  // Cancellation is explicit and never cancels application work.
  final manual = log.startScope('job');
  manual.cancel(attrs: {'reason': 'superseded'});
  _expectEquals(records.last.level, Level.warning);
  _expectEquals(_scope(records.last)['outcome'], 'cancelled');
}

void _timerInteraction() {
  final records = <Record>[];
  final time = ManualTimeSource();
  final log = TimerLogger(
    CallbackLogger(records.add, name: 'checkout'),
    timeSource: time,
  );

  // Scopes on timer-capable pipelines use the timer family's time source, so
  // scope durations are deterministic. Timer lifecycle records emitted through
  // a scope logger carry both `logsmith.timer` and `logsmith.scope` payloads.
  final scope = log.startScope('checkout');
  final handle = scope.startTimer('load', attrs: {'route': '/orders'});
  time.advance(const Duration(milliseconds: 12));
  handle.end(attrs: {'rows': 3});

  final total = scope.time('parse', (measure) {
    time.advance(const Duration(milliseconds: 4));
    return measure.time('decode', (_) {
      time.advance(const Duration(milliseconds: 2));
      return 2;
    });
  });
  _expectEquals(total, 2);

  final derived = scope.withAttrs({'service': 'billing'});
  final grouped = derived.withGroup('db');
  grouped.info('query complete', attrs: {'rows': 2});

  time.advance(const Duration(milliseconds: 6));
  scope.end();
  final end = records.last;
  _expectEquals(_scope(end)['outcome'], 'success');
  _expectEquals(_scope(end)['duration'], const Duration(milliseconds: 24));

  final timerEnd = records[2];
  final timerPayload = (timerEnd.attrs['logsmith']! as Map)['timer']! as Map;
  _expectEquals(timerPayload['phase'], 'end');
  _expectEquals(timerPayload['duration'], const Duration(milliseconds: 12));
  final timerScope = _scope(timerEnd);
  _expectEquals(timerScope['id'], 'scope-1');
  _expectEquals(timerScope.containsKey('phase'), false);

  // Non-timer pipelines throw a documented StateError for timer operations.
  final plain = CallbackLogger((_) {}).startScope('plain');
  try {
    plain.startTimer('load');
    throw StateError('non-timer scope must reject timer operations');
  } on StateError catch (error) {
    _expectTrue(
      error.message.contains('TimerLogger'),
      'StateError should name the timer adapter',
    );
  }
  plain.end();
}

void _machineIdentity() {
  final buffer = StringBuffer();
  final time = ManualTimeSource();
  final log = TimerLogger(
    SinkLogger(buffer, errorThreshold: null),
    timeSource: time,
  );

  final checkout = log.startScope('checkout', attrs: {'order_id': 'ord-1'});
  final payment = checkout.startScope('payment');
  time.advance(const Duration(milliseconds: 5));
  payment.end();
  time.advance(const Duration(milliseconds: 7));
  checkout.end();

  final frames = buffer
      .toString()
      .trimRight()
      .split('\n')
      .map((line) => jsonDecode(line) as Map<String, Object?>)
      .toList();
  final childEnd = frames[2]['attrs']! as Map<String, Object?>;
  print('structured child end: ${jsonEncode(childEnd['logsmith'])}');
  final childScope = (childEnd['logsmith']! as Map)['scope']! as Map;
  _expectEquals(childScope['parent_id'], 'scope-1');
  _expectEquals(childScope['path'], ['checkout', 'payment']);
  _expectEquals(childScope['depth'], 2);
  _expectEquals(childScope['duration'], 5000);
}

Map<String, Object?> _scope(Record record) =>
    ((record.attrs['logsmith']! as Map)['scope']! as Map)
        .cast<String, Object?>();

void _expectTrue(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void _expectEquals(Object? actual, Object? expected) {
  if (!_deepEquals(actual, expected)) {
    throw StateError('expected $expected, got $actual');
  }
}

bool _deepEquals(Object? actual, Object? expected) {
  if (expected is Map) {
    if (actual is! Map || actual.length != expected.length) return false;
    for (final entry in expected.entries) {
      if (!actual.containsKey(entry.key)) return false;
      if (!_deepEquals(actual[entry.key], entry.value)) return false;
    }
    return true;
  }
  if (expected is Iterable) {
    if (actual is! Iterable) return false;
    final actualItems = actual.toList();
    final expectedItems = expected.toList();
    if (actualItems.length != expectedItems.length) return false;
    for (var index = 0; index < expectedItems.length; index++) {
      if (!_deepEquals(actualItems[index], expectedItems[index])) return false;
    }
    return true;
  }
  return actual == expected;
}
