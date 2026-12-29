import 'package:logsmith/logsmith.dart';

/// Demonstrates structural attr grouping with namespace contexts, one-shot
/// helpers, deep merging, collisions, explicit nulls, formats, reserved
/// `logsmith` structure, and timer capability delegation.
///
/// Structural grouping is ergonomic nested-map construction: grouped attrs are
/// ordinary nested maps with no hidden group metadata, so structured formats
/// preserve nesting while text and logfmt keep their dotted-key flattening.
void main() {
  _namespaceContextsAndMerging();
  _oneShotHelpers();
  _formatBehavior();
  _reservedLogsmithAndTimers();
  print('structural grouping example complete');
}

void _namespaceContextsAndMerging() {
  final records = <Record>[];
  final log = CallbackLogger(records.add, name: 'checkout');

  final db = log.withGroup('db').withAttrs({
    'host': 'db.internal',
    'pool': {'min': 1, 'max': 8},
  });
  final replica = db.withGroup('replica').withAttrs({'region': 'eu'});

  // Grouped persistent and call-site maps merge recursively inside the path.
  db.info(
    'query complete',
    attrs: {
      'port': 6000,
      'pool': {'max': 16},
    },
  );

  // Nested grouping composes deeper paths in order.
  replica.info('read replica', attrs: {'lag_ms': 2, 'note': null});

  // Scalars, explicit nulls, and mixed map collisions later-win.
  db.info('pool disabled', attrs: {'pool': 'disabled', 'host': null});

  _expectAttrs(records[0].attrs, {
    'db': {
      'host': 'db.internal',
      'port': 6000,
      'pool': {'min': 1, 'max': 16},
    },
  });
  _expectAttrs(records[1].attrs, {
    'db': {
      'host': 'db.internal',
      'pool': {'min': 1, 'max': 8},
      'replica': {'region': 'eu', 'lag_ms': 2, 'note': null},
    },
  });
  _expectAttrs(records[2].attrs, {
    'db': {'host': null, 'pool': 'disabled'},
  });
  if (!(records[2].attrs['db']! as Map).containsKey('host')) {
    throw StateError('explicit null must remain a present attr value');
  }
}

void _oneShotHelpers() {
  final records = <Record>[];
  final log = CallbackLogger(records.add).withAttrs({'service': 'api'});

  // groupAttrs nests one attrs object without affecting future attrs.
  log.info('query complete', attrs: groupAttrs('db', {'rows': 3}));
  log.info('later event', attrs: {'ok': true});

  _expectAttrs(records[0].attrs, {
    'service': 'api',
    'db': {'rows': 3},
  });
  _expectAttrs(records[1].attrs, {'service': 'api', 'ok': true});
}

void _formatBehavior() {
  final buffer = StringBuffer();
  final json = SinkLogger(buffer, errorThreshold: null).withGroup('db');
  json.info(
    'query complete',
    attrs: {
      'rows': 3,
      'replica': {'lag_ms': 2},
    },
  );
  print('structured JSON: ${buffer.toString().trimRight()}');

  final terminal = TerminalLogger.singleLine(
    name: 'app',
    colorMode: TerminalColorMode.never,
    stderrThreshold: null,
  ).withGroup('db');
  terminal.info(
    'query complete',
    attrs: {
      'rows': 3,
      'replica': {'lag_ms': 2},
    },
  );

  final logfmt = MachineLogger.logfmt(
    name: 'app',
    stderrThreshold: null,
  ).withGroup('db');
  logfmt.info(
    'query complete',
    attrs: {
      'rows': 3,
      'replica': {'lag_ms': 2},
    },
  );
}

void _reservedLogsmithAndTimers() {
  final records = <Record>[];
  final time = ManualTimeSource();
  final timed = TimerLogger(
    CallbackLogger(records.add, name: 'checkout'),
    timeSource: time,
  );
  final grouped = timed.withGroup('db').withAttrs({'service': 'billing'});

  // Timer lifecycle records carry grouped attrs under the path while the
  // system-owned logsmith.timer payload stays top-level. Caller attrs cannot
  // overwrite it.
  final handle = grouped.startTimer(
    'query',
    attrs: {
      'route': '/orders',
      'logsmith': {
        'timer': {'id': 'forged'},
      },
    },
  );
  time.advance(const Duration(milliseconds: 12500));
  handle.end(attrs: {'rows': 3});

  _expectAttrs(records[0].attrs, {
    'db': {'service': 'billing', 'route': '/orders'},
    'logsmith': {
      'timer': {'id': 'timer-1', 'label': 'query', 'phase': 'start'},
    },
  });
  _expectAttrs(records[1].attrs, {
    'db': {'service': 'billing', 'route': '/orders', 'rows': 3},
    'logsmith': {
      'timer': {
        'id': 'timer-1',
        'label': 'query',
        'phase': 'end',
        'outcome': 'success',
        'duration': const Duration(milliseconds: 12500),
      },
    },
  });

  // The reserved logsmith namespace cannot be used as a group label.
  try {
    grouped.withGroup('logsmith');
    throw StateError('the reserved logsmith label must be rejected');
  } on ArgumentError {
    // Expected: caller grouping attrs cannot write into reserved structure.
  }

  print(
    'grouped timer kept logsmith.timer top-level with '
    '${(records[1].attrs['db']! as Map).keys.join(', ')} under db',
  );
}

void _expectAttrs(Object? actual, Object? expected, [String path = 'attrs']) {
  if (expected is Map) {
    if (actual is! Map) {
      throw StateError('$path expected a map, got $actual');
    }
    if (actual.length != expected.length) {
      throw StateError(
        '$path expected ${expected.length} entries, got ${actual.length}',
      );
    }
    for (final entry in expected.entries) {
      if (!actual.containsKey(entry.key)) {
        throw StateError('$path is missing key "${entry.key}"');
      }
      _expectAttrs(actual[entry.key], entry.value, '$path.${entry.key}');
    }
    return;
  }
  if (expected is Iterable) {
    final expectedItems = expected.toList();
    final actualItems = actual is Iterable ? actual.toList() : null;
    if (actualItems == null || actualItems.length != expectedItems.length) {
      throw StateError('$path expected iterable $expected, got $actual');
    }
    for (var index = 0; index < expectedItems.length; index++) {
      _expectAttrs(actualItems[index], expectedItems[index], '$path[$index]');
    }
    return;
  }
  if (actual != expected) {
    throw StateError('$path expected $expected, got $actual');
  }
}
