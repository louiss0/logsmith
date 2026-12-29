# Portable sink output

`SinkLogger` writes complete serialized log frames to caller-supplied text sinks. It is a portable use-case logger exported from both `package:logsmith/logsmith_core.dart` and `package:logsmith/logsmith.dart`, and it performs severity-aware sink routing without assuming stdout, stderr, files, browser console methods, or terminal capability.

## Construction and routing

```dart
import 'package:logsmith/logsmith_core.dart';

void main() {
  final primary = StringBuffer();
  final errors = StringBuffer();

  final log = SinkLogger(
    primary,
    errorSink: errors,
    errorThreshold: Level.warning,
    name: 'audit',
  );

  log.info('request started', attrs: {'request_id': 'req-42'});
  log.warning('request slowed', attrs: {'duration_ms': 1200});
}
```

The constructor takes a primary `StringSink` and optional `errorSink`, `errorThreshold`, `serializer`, `onError`, and `name`:

- By default, records at `Level.warning` and above go to `errorSink`; lower severities go to the primary sink. Routing compares numeric level values, so custom levels participate normally.
- `errorThreshold` is configurable. Pass `errorThreshold: null` to route every record to the primary sink.
- When `errorSink` is omitted, records that would route to it fall back to the primary sink.
- `name` is stamped onto records like other loggers.
- `onError` is an optional additive observability hook; omitting it keeps the default contained fallback diagnostic behavior.

Severity-aware sink routing is an abstract text-output boundary: the logger writes to the `StringSink` instances you supply and makes no claim about which underlying destination they represent.

## Frames and serialization

Every accepted record produces exactly one complete serialized frame written with a single `StringSink.write` call to the selected sink. Frames preserve accepted order within each sink.

The default serializer emits compact newline-terminated JSON Lines equivalent to `JsonRecordSerializer()` from `package:logsmith/serialization.dart`. Callers may supply any `RecordSerializer` implementation, including concrete serializers from `package:logsmith/serialization.dart`:

```dart
import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith/serialization.dart' show JsonRecordSerializer;

final log = SinkLogger(
  primarySink,
  errorSink: errorSink,
  serializer: JsonRecordSerializer(),
);
```

A custom `RecordSerializer` returns the complete frame, including its terminator; the returned string is written unchanged as one sink write. The portable core exports only the abstract `RecordSerializer` seam, not concrete serializers; the native superset `package:logsmith/logsmith.dart` re-exports that same abstract seam.

## Failure containment and observability

Serialization and sink write failures are contained: they never escape the application logging call. The documented error path is:

- when `onError` is configured, the `SinkErrorHandler` callback receives the failure and its stack trace;
- when no hook is configured, a small fallback diagnostic is written through the portable diagnostic path: native stderr where available, or portable `print` otherwise.

Exceptions thrown by the error hook itself are also contained and reported through the fallback diagnostic path. Invalid attr values remain programmer errors and throw `ArgumentError` before any frame is written.

## Validation and derivation

`SinkLogger` validates and snapshots attrs at both `log` and `withAttrs` boundaries, captures `StackTrace.current` when an error is supplied without a stack trace, and preserves explicit null attrs.

`withAttrs` returns a derived `SinkLogger` with additional persistent attrs while preserving the primary sink, error sink, routing threshold, serializer, error hook, and logger name. Call-site attrs override persistent attrs with the same key.

## Related guides

- [Platform support and portable imports](platform.md) explains the `logsmith_core.dart` import, the current browser test evidence, and the pending narrow web-compatible claim.
- [Testing with record capture and deterministic time](testing.md) covers `CallbackLogger` record capture and `SinkLogger` frame assertions.
- [Migrating from v2 to v3](../migration-v2-to-v3.md) covers portable imports and sink output.
- `example/sink_logger.dart` is a runnable, compile-checked example.
