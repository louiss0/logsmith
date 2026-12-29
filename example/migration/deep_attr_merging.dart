import 'dart:convert';

import 'package:logsmith/logsmith.dart';

/// v3 universal deep attr merging.
///
/// In v2 a later layer replaced the whole attr value when the same key
/// appeared again, even when both values were maps:
///
/// ```dart
/// final log = logger.withAttrs({
///   'db': {'host': 'db.internal', 'port': 5432},
/// });
/// log.info('query', attrs: {
///   'db': {'port': 6000},
/// });
/// // v2 attrs: {'db': {'port': 6000}} — 'host' was dropped
/// // v3 attrs: {'db': {'host': 'db.internal', 'port': 6000}}
/// ```
///
/// In v3 every attr layer uses the same deep recursive merge rules: when both
/// sides of a collision are maps they merge recursively, while scalars,
/// explicit nulls, and mixed map/non-map collisions still replace the earlier
/// value. Explicit null stays distinct from an absent key.
void main() {
  final records = <Record>[];
  final log = CallbackLogger(records.add, name: 'migration')
      .withAttrs({
        'db': {
          'host': 'db.internal',
          'port': 5432,
          'pool': {'min': 1, 'max': 8},
        },
        'retries': 2,
      })
      .withAttrs({
        'db': {
          'pool': {'max': 16},
        },
      });

  // Colliding maps from earlier persistent and call-site layers merge
  // recursively instead of replacing the whole 'db' value.
  log.info(
    'query complete',
    attrs: {
      'db': {'port': 6000},
      'cache': {'hit': false},
    },
  );

  // Scalars, explicit nulls, and mixed map/non-map collisions still replace.
  log.info(
    'fallback used',
    attrs: {
      'db': 'disabled',
      'retries': null,
      'cache': {'hit': null},
    },
  );

  _expectAttrs(records[0].attrs, {
    'db': {
      'host': 'db.internal',
      'port': 6000,
      'pool': {'min': 1, 'max': 16},
    },
    'retries': 2,
    'cache': {'hit': false},
  });

  _expectAttrs(records[1].attrs, {
    'db': 'disabled',
    'retries': null,
    'cache': {'hit': null},
  });

  if (!records[1].attrs.containsKey('retries')) {
    throw StateError('explicit null must remain a present attr value');
  }
  if (records[1].attrs.containsKey('missing')) {
    throw StateError('absent keys must not be invented');
  }
}

void _expectAttrs(Map<String, Object?> actual, Map<String, Object?> expected) {
  final actualJson = jsonEncode(actual);
  final expectedJson = jsonEncode(expected);
  if (actualJson != expectedJson) {
    throw StateError(
      'unexpected attrs:\n  actual:   $actualJson\n  expected: $expectedJson',
    );
  }
}
