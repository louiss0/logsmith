import 'record.dart';

/// Converts a record to a format-neutral tree of maps, lists and JSON scalars.
///
/// Metadata precedes attributes, which have their own namespace to prevent
/// collisions. Absent optional metadata is omitted; null attributes survive.
/// Dates normalize to UTC ISO 8601 so local timestamps remain unambiguous,
/// durations use integer microseconds, and URIs use strings.
/// Errors and stack traces use their diagnostic string representations.
Map<String, Object?> recordToValueTree(Record record) => {
  'level': record.level.name,
  'time': record.time.toUtc().toIso8601String(),
  'message': record.message,
  if (record.name != null) 'name': record.name,
  'attrs': valueToTree(record.attrs),
  if (record.error != null) 'error': record.error.toString(),
  if (record.stackTrace != null) 'stackTrace': record.stackTrace.toString(),
  if (record.caller != null) 'caller': record.caller,
  if (record.isolate case final isolate?)
    'isolate': {
      'id': isolate.id,
      if (isolate.vmId != null) 'vmId': isolate.vmId,
      if (isolate.name != null) 'name': isolate.name,
    },
};

/// Recursively converts the model's normalized closed set to plain values.
/// Non-finite numbers are strings, so every resulting tree is JSON encodable.
Object? valueToTree(Object? value) => switch (value) {
  null || String() || bool() => value,
  num() => value.isFinite ? value : value.toString(),
  DateTime() => value.toUtc().toIso8601String(),
  Duration() => value.inMicroseconds,
  Uri() => value.toString(),
  Map() => {
    for (final entry in value.entries)
      entry.key.toString(): valueToTree(entry.value),
  },
  Iterable() => [for (final item in value) valueToTree(item)],
  _ => throw ArgumentError.value(value, 'value', 'not a normalized value'),
};
