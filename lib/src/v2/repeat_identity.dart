import 'record.dart';

/// Computes the default repeat identity for [record].
///
/// The identity covers logger name, level, message, normalized attrs, and
/// error runtime type/message where available. Timestamp, caller, stack trace,
/// and isolate metadata are volatile and excluded. Attr map key order is
/// ignored at every nesting level; list order, explicit nulls, and normalized
/// value types remain significant.
String defaultRepeatIdentity(Record record) {
  final buffer = StringBuffer('d|name=');
  final name = record.name;
  if (name == null) {
    buffer.write('none');
  } else {
    buffer.write('s');
    _writeToken(buffer, name);
  }
  buffer.write('|level=');
  buffer.write(record.level.value);
  buffer.write(':');
  _writeToken(buffer, record.level.name);
  buffer.write('|message=');
  _writeToken(buffer, record.message);
  buffer.write('|attrs=');
  _writeCanonicalValue(buffer, record.attrs);
  buffer.write('|error=');
  final error = record.error;
  if (error == null) {
    buffer.write('none');
  } else {
    _writeErrorIdentity(buffer, error);
  }
  return buffer.toString();
}

void _writeErrorIdentity(StringBuffer buffer, Object error) {
  buffer.write('type=');
  _writeToken(buffer, error.runtimeType.toString());
  buffer.write(';message=');
  String message;
  try {
    message = error.toString();
  } catch (_) {
    buffer.write('unprintable');
    return;
  }
  _writeToken(buffer, message);
}

void _writeToken(StringBuffer buffer, String value) {
  buffer.write(value.length);
  buffer.write(':');
  buffer.write(value);
}

void _writeCanonicalValue(StringBuffer buffer, Object? value) {
  switch (value) {
    case null:
      buffer.write('n');
    case final bool boolValue:
      buffer.write(boolValue ? 'b1' : 'b0');
    case final int intValue:
      buffer.write('i');
      buffer.write(intValue);
    case final double doubleValue:
      buffer.write('d');
      buffer.write(doubleValue.toString());
    case final String stringValue:
      buffer.write('s');
      _writeToken(buffer, stringValue);
    case final DateTime dateTime:
      buffer.write('t');
      buffer.write(dateTime.microsecondsSinceEpoch);
      buffer.write(dateTime.isUtc ? 'u' : 'l');
    case final Duration duration:
      buffer.write('u');
      buffer.write(duration.inMicroseconds);
    case final Uri uri:
      buffer.write('r');
      _writeToken(buffer, uri.toString());
    case final Map<Object?, Object?> mapValue:
      final entries = <String, Object?>{
        for (final entry in mapValue.entries) '${entry.key}': entry.value,
      };
      final keys = entries.keys.toList()..sort();
      buffer.write('m{');
      for (final key in keys) {
        _writeToken(buffer, key);
        buffer.write('=');
        _writeCanonicalValue(buffer, entries[key]);
        buffer.write(';');
      }
      buffer.write('}');
    case final Iterable<Object?> iterable:
      buffer.write('l[');
      for (final item in iterable) {
        _writeCanonicalValue(buffer, item);
        buffer.write(',');
      }
      buffer.write(']');
    default:
      buffer.write('x');
      _writeToken(buffer, value.toString());
  }
}
