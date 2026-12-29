/// Example-private copyable Sentry integration recipe for logsmith.
///
/// This is not public logsmith core API and not a published integration
/// package. Applications copy this file into their own code and own all
/// `Sentry.init`, `Sentry.close`, flushing, sampling, and options decisions.
/// The recipe never initializes, closes, flushes, or buffers Sentry telemetry.
///
/// The recipe forwards immutable logsmith [Record] values through three
/// independent Sentry delivery surfaces:
///
/// - trace/debug records become breadcrumbs;
/// - info-and-above records become structured logs through `Sentry.logger`;
/// - error-or-more-severe records carrying an error object, plus fatal records
///   without an error object, independently create issue events.
///
/// Production uses the static Sentry entry points. Tests and applications with
/// custom routing inject narrow structured-log, event, and breadcrumb sinks.
library;

import 'dart:convert';

import 'package:logsmith/logsmith_core.dart';
import 'package:sentry/sentry.dart';

/// Stable marker appended to bounded strings and complex JSON values.
const String sentryTruncatedMarker = '<truncated>';

/// Stable replacement text for redacted sensitive attr values.
const String sentryRedactedMarker = '<redacted>';

/// Stable breadcrumb category fallback when a record has no logger name.
const String sentryDefaultBreadcrumbCategory = 'logsmith';

/// Hint key carrying the immutable original logsmith [Record] on issue events.
const String sentryLogsmithRecordHintKey = 'logsmith.record';

/// Default maximum length for messages, attr strings, and complex JSON values.
const int sentryDefaultMaxStringLength = 8192;

/// Synchronous pre-conversion filter over the immutable record.
///
/// Returning `false` suppresses the record. Throwing also suppresses the
/// record, is contained, and is reported through the optional error reporter.
typedef SentryLogFilter = bool Function(Record record);

/// Optional external error reporter for contained recipe failures.
///
/// The recipe never routes its own failures back through Sentry sinks, which
/// prevents recursive failure loops.
typedef SentryRecipeErrorReporter = void Function(
  Object error,
  StackTrace stackTrace,
);

/// Recipe configuration for channel segmentation and payload bounds.
final class SentryRecipeConfig {
  /// Creates a Sentry recipe configuration.
  const SentryRecipeConfig({
    this.breadcrumbsEnabled = true,
    this.structuredLogsEnabled = true,
    this.errorEventsEnabled = true,
    this.structuredLogThreshold = Level.info,
    this.maxStringLength = sentryDefaultMaxStringLength,
  });

  /// Whether records below [structuredLogThreshold] may become breadcrumbs.
  ///
  /// Disabling this channel drops that delivery; records are not rerouted into
  /// structured logs.
  final bool breadcrumbsEnabled;

  /// Whether records at or above [structuredLogThreshold] may become
  /// structured logs.
  ///
  /// Disabling this channel drops that delivery; records are not rerouted into
  /// breadcrumbs.
  final bool structuredLogsEnabled;

  /// Whether hybrid issue-event capture is enabled.
  ///
  /// Error-event evaluation is independent of the breadcrumb and structured-log
  /// channels.
  final bool errorEventsEnabled;

  /// Numeric segmentation boundary between breadcrumbs and structured logs.
  ///
  /// Records numerically below this level are breadcrumb candidates; records at
  /// or above it are structured-log candidates. Defaults to [Level.info].
  final Level structuredLogThreshold;

  /// Maximum UTF-16 length for messages, attr strings, and complex JSON.
  ///
  /// Includes any [sentryTruncatedMarker]. Defaults to 8192.
  final int maxStringLength;
}

/// Narrow structured-log sink.
///
/// Production uses [StaticSentryStructuredLogSink] to forward to
/// `Sentry.logger`. Tests inject fakes instead of implementing all of `Hub`.
abstract interface class SentryStructuredLogSink {
  /// Forwards one structured log to Sentry.
  void log(
    SentryLogLevel level,
    String body,
    Map<String, SentryAttribute> attributes,
  );
}

/// Narrow issue-event sink.
///
/// Production uses [StaticSentryEventSink] to forward to
/// `Sentry.captureEvent`. Tests inject fakes.
abstract interface class SentryEventSink {
  /// Captures one issue event with an optional stack trace and hint.
  Future<void> captureEvent(
    SentryEvent event, {
    StackTrace? stackTrace,
    Hint? hint,
  });
}

/// Narrow breadcrumb sink.
///
/// Production uses [StaticSentryBreadcrumbSink] to forward to
/// `Sentry.addBreadcrumb`. Tests inject fakes.
abstract interface class SentryBreadcrumbSink {
  /// Adds one breadcrumb with an optional hint.
  Future<void> addBreadcrumb(Breadcrumb crumb, {Hint? hint});
}

/// Production structured-log sink adapting static `Sentry.logger`.
final class StaticSentryStructuredLogSink implements SentryStructuredLogSink {
  /// Creates a static Sentry structured-log sink.
  const StaticSentryStructuredLogSink();

  @override
  void log(
    SentryLogLevel level,
    String body,
    Map<String, SentryAttribute> attributes,
  ) {
    final logger = Sentry.logger;
    switch (level) {
      case SentryLogLevel.trace:
        logger.trace(body, attributes: attributes);
        return;
      case SentryLogLevel.debug:
        logger.debug(body, attributes: attributes);
        return;
      case SentryLogLevel.info:
        logger.info(body, attributes: attributes);
        return;
      case SentryLogLevel.warn:
        logger.warn(body, attributes: attributes);
        return;
      case SentryLogLevel.error:
        logger.error(body, attributes: attributes);
        return;
      case SentryLogLevel.fatal:
        logger.fatal(body, attributes: attributes);
        return;
    }
  }
}

/// Production issue-event sink adapting static `Sentry.captureEvent`.
final class StaticSentryEventSink implements SentryEventSink {
  /// Creates a static Sentry event sink.
  const StaticSentryEventSink();

  @override
  Future<void> captureEvent(
    SentryEvent event, {
    StackTrace? stackTrace,
    Hint? hint,
  }) async {
    await Sentry.captureEvent(event, stackTrace: stackTrace, hint: hint);
  }
}

/// Production breadcrumb sink adapting static `Sentry.addBreadcrumb`.
final class StaticSentryBreadcrumbSink implements SentryBreadcrumbSink {
  /// Creates a static Sentry breadcrumb sink.
  const StaticSentryBreadcrumbSink();

  @override
  Future<void> addBreadcrumb(Breadcrumb crumb, {Hint? hint}) =>
      Sentry.addBreadcrumb(crumb, hint: hint);
}

/// Copyable three-channel bridge from logsmith records to Sentry.
///
/// Applications normally create a logger with [createLogger]. [handleRecord]
/// is public so applications with custom record sources can forward immutable
/// records directly without going through `CallbackLogger`.
final class SentryRecipeBridge {
  /// Creates a bridge with production static Sentry sinks by default.
  SentryRecipeBridge({
    this.config = const SentryRecipeConfig(),
    this.structuredLogSink = const StaticSentryStructuredLogSink(),
    this.eventSink = const StaticSentryEventSink(),
    this.breadcrumbSink = const StaticSentryBreadcrumbSink(),
    this.filter,
    this.onError,
  }) {
    if (config.maxStringLength < sentryTruncatedMarker.length) {
      throw ArgumentError.value(
        config.maxStringLength,
        'config.maxStringLength',
        'must be at least ${sentryTruncatedMarker.length} characters',
      );
    }
  }

  /// Channel segmentation and payload bound configuration.
  final SentryRecipeConfig config;

  /// Structured-log delivery sink.
  final SentryStructuredLogSink structuredLogSink;

  /// Issue-event delivery sink.
  final SentryEventSink eventSink;

  /// Breadcrumb delivery sink.
  final SentryBreadcrumbSink breadcrumbSink;

  /// Optional synchronous pre-conversion record filter.
  final SentryLogFilter? filter;

  /// Optional external error reporter for contained recipe failures.
  final SentryRecipeErrorReporter? onError;

  /// Returns a [CallbackLogger] forwarding records through this bridge.
  ///
  /// The logger is named [name] when supplied. Persistent attrs added through
  /// `withAttrs` are delivered as ordinary immutable record attrs.
  CallbackLogger createLogger({String? name}) =>
      CallbackLogger(handleRecord, name: name, onError: onError);

  /// Forwards one immutable [record] to its enabled Sentry channels.
  ///
  /// Filtering is synchronous and happens before conversion. Delivery is
  /// non-blocking: event and breadcrumb futures are fire-and-forget with
  /// guarded failure handling, and structured-log capture relies on Sentry
  /// containment. Failures are contained, degrade locally, and are reported
  /// through [onError] without re-entering the Sentry sinks.
  void handleRecord(Record record) {
    if (!_shouldForward(record)) return;

    final _MappedRecord mapped;
    try {
      mapped = _MappedRecord.from(record, config.maxStringLength);
    } catch (error, stackTrace) {
      _reportError(error, stackTrace);
      return;
    }

    if (config.errorEventsEnabled && _shouldCaptureIssueEvent(record)) {
      _captureIssueEvent(record, mapped);
    }

    final isStructuredLog =
        record.level.value >= config.structuredLogThreshold.value;
    if (isStructuredLog) {
      if (!config.structuredLogsEnabled) return;
      _captureStructuredLog(record, mapped);
      return;
    }
    if (!config.breadcrumbsEnabled) return;
    _captureBreadcrumb(record, mapped);
  }

  bool _shouldForward(Record record) {
    final predicate = filter;
    if (predicate == null) return true;
    try {
      return predicate(record);
    } catch (error, stackTrace) {
      _reportError(error, stackTrace);
      return false;
    }
  }

  void _captureStructuredLog(Record record, _MappedRecord mapped) {
    try {
      final attributes = _structuredLogAttributes(record, mapped);
      structuredLogSink.log(mapped.structuredLevel, mapped.message, attributes);
    } catch (error, stackTrace) {
      _reportError(error, stackTrace);
    }
  }

  void _captureBreadcrumb(Record record, _MappedRecord mapped) {
    try {
      final data = _breadcrumbData(record, mapped);
      final crumb = Breadcrumb(
        message: mapped.message,
        timestamp: record.time,
        category: _breadcrumbCategory(record),
        data: data,
        level: mapped.eventLevel,
      );
      final future = breadcrumbSink.addBreadcrumb(crumb);
      _guardFuture(future);
    } catch (error, stackTrace) {
      _reportError(error, stackTrace);
    }
  }

  void _captureIssueEvent(Record record, _MappedRecord mapped) {
    try {
      final contexts = Contexts()
        ..['logsmith'] = _eventLogsmithContext(record, mapped);
      final event = SentryEvent(
        timestamp: record.time,
        logger: record.name,
        message: SentryMessage(mapped.message),
        throwable: record.error,
        level: mapped.eventLevel,
        contexts: contexts,
      );
      final hint = Hint()..set(sentryLogsmithRecordHintKey, record);
      final future = eventSink.captureEvent(
        event,
        stackTrace: record.stackTrace,
        hint: hint,
      );
      _guardFuture(future);
    } catch (error, stackTrace) {
      _reportError(error, stackTrace);
    }
  }

  Map<String, SentryAttribute> _structuredLogAttributes(
    Record record,
    _MappedRecord mapped,
  ) {
    final redacted = _redactAttrs(record.attrs);
    final attributes = <String, SentryAttribute>{};
    final nullPaths = <String>[];
    final collisionPaths = <String>[];
    final seenPaths = <String>{};

    void visitMap(Map<String, Object?> map, String prefix) {
      for (final entry in map.entries) {
        final path = prefix.isEmpty ? entry.key : '$prefix.${entry.key}';
        final value = entry.value;
        if (value is Map) {
          visitMap(value.cast<String, Object?>(), path);
          continue;
        }
        if (!seenPaths.add(path)) {
          if (!collisionPaths.contains(path)) collisionPaths.add(path);
          continue;
        }
        if (value == null) {
          nullPaths.add(path);
          continue;
        }
        attributes[path] = _attributeFor(value, mapped.maxStringLength);
      }
    }

    visitMap(redacted, '');

    if (nullPaths.isNotEmpty) {
      attributes['logsmith.null_attrs'] = SentryAttribute.stringArray(
        nullPaths,
      );
    }
    if (collisionPaths.isNotEmpty) {
      attributes['logsmith.collision_attrs'] = SentryAttribute.stringArray(
        collisionPaths,
      );
    }

    attributes['logsmith.time'] = SentryAttribute.string(
      record.time.toUtc().toIso8601String(),
    );
    if (record.name != null) {
      attributes['logsmith.logger_name'] = SentryAttribute.string(record.name!);
    }
    if (record.caller != null) {
      attributes['logsmith.caller'] = SentryAttribute.string(record.caller!);
    }
    if (record.isolate case final isolate?) {
      attributes['logsmith.isolate.id'] = SentryAttribute.int(isolate.id);
      if (isolate.vmId != null) {
        attributes['logsmith.isolate.vm_id'] = SentryAttribute.string(
          isolate.vmId!,
        );
      }
      if (isolate.name != null) {
        attributes['logsmith.isolate.name'] = SentryAttribute.string(
          isolate.name!,
        );
      }
    }
    if (mapped.structuredLossy) {
      attributes['logsmith.level_name'] = SentryAttribute.string(
        record.level.name,
      );
      attributes['logsmith.level_value'] = SentryAttribute.int(
        record.level.value,
      );
    }
    if (record.error != null) {
      attributes['logsmith.error_type'] = SentryAttribute.string(
        record.error.runtimeType.toString(),
      );
    }
    return attributes;
  }

  Map<String, Object?>? _breadcrumbData(Record record, _MappedRecord mapped) {
    final redacted = _redactAttrs(record.attrs);
    final data = _canonicalAttrs(redacted, mapped.maxStringLength);
    if (mapped.eventLossy) {
      data['logsmith.level_name'] = record.level.name;
      data['logsmith.level_value'] = record.level.value;
    }
    return data.isEmpty ? null : data;
  }

  Map<String, Object?> _eventLogsmithContext(
    Record record,
    _MappedRecord mapped,
  ) {
    final redacted = _redactAttrs(record.attrs);
    return <String, Object?>{
      'attrs': _canonicalAttrs(redacted, mapped.maxStringLength),
      'time': record.time.toUtc().toIso8601String(),
      if (record.name != null) 'logger_name': record.name,
      if (record.caller != null) 'caller': record.caller,
      if (mapped.eventLossy) 'level_name': record.level.name,
      if (mapped.eventLossy) 'level_value': record.level.value,
      if (record.error != null)
        'error_type': record.error.runtimeType.toString(),
      if (record.isolate case final isolate?)
        'isolate': <String, Object?>{
          'id': isolate.id,
          if (isolate.vmId != null) 'vm_id': isolate.vmId,
          if (isolate.name != null) 'name': isolate.name,
        },
    };
  }

  String _breadcrumbCategory(Record record) {
    final name = record.name;
    return name == null || name.isEmpty
        ? sentryDefaultBreadcrumbCategory
        : name;
  }

  bool _shouldCaptureIssueEvent(Record record) {
    final value = record.level.value;
    if (value >= Level.fatal.value) return true;
    return value >= Level.error.value && record.error != null;
  }

  void _guardFuture(Future<void> future) {
    future.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        _reportError(error, stackTrace);
      },
    );
  }

  void _reportError(Object error, StackTrace stackTrace) {
    final reporter = onError;
    if (reporter == null) return;
    try {
      reporter(error, stackTrace);
    } catch (_) {
      // Reporting failures are contained and never recurse through the bridge.
    }
  }
}

/// Creates a [CallbackLogger] forwarding records to Sentry channels.
///
/// Production defaults adapt static `Sentry.logger`, `Sentry.captureEvent`,
/// and `Sentry.addBreadcrumb`. Tests inject narrow sinks. The application owns
/// `Sentry.init`, close, flush, sampling, and options; records observed before
/// Sentry initialization are Sentry-side no-ops.
CallbackLogger createSentryLogger({
  String? name,
  SentryRecipeConfig config = const SentryRecipeConfig(),
  SentryStructuredLogSink structuredLogSink =
      const StaticSentryStructuredLogSink(),
  SentryEventSink eventSink = const StaticSentryEventSink(),
  SentryBreadcrumbSink breadcrumbSink = const StaticSentryBreadcrumbSink(),
  SentryLogFilter? filter,
  SentryRecipeErrorReporter? onError,
}) => SentryRecipeBridge(
  config: config,
  structuredLogSink: structuredLogSink,
  eventSink: eventSink,
  breadcrumbSink: breadcrumbSink,
  filter: filter,
  onError: onError,
).createLogger(name: name);

final class _MappedRecord {
  const _MappedRecord({
    required this.message,
    required this.maxStringLength,
    required this.structuredLevel,
    required this.structuredLossy,
    required this.eventLevel,
    required this.eventLossy,
  });

  factory _MappedRecord.from(Record record, int maxStringLength) {
    final structuredLevel = _structuredLevelFor(record.level);
    final eventLevel = _eventLevelFor(record.level);
    return _MappedRecord(
      message: _boundString(record.message, maxStringLength),
      maxStringLength: maxStringLength,
      structuredLevel: structuredLevel,
      structuredLossy: !_isExactStructuredLevel(record.level, structuredLevel),
      eventLevel: eventLevel,
      eventLossy: !_isExactEventLevel(record.level, eventLevel),
    );
  }

  final String message;
  final int maxStringLength;
  final SentryLogLevel structuredLevel;
  final bool structuredLossy;
  final SentryLevel eventLevel;
  final bool eventLossy;
}

String _boundString(String value, int maxStringLength) {
  if (value.length <= maxStringLength) return value;
  final keep = maxStringLength - sentryTruncatedMarker.length;
  var end = keep < 0 ? 0 : keep;
  if (end > 0) {
    final codeUnit = value.codeUnitAt(end - 1);
    if (codeUnit >= 0xD800 && codeUnit <= 0xDBFF) end -= 1;
  }
  return '${value.substring(0, end)}$sentryTruncatedMarker';
}

Map<String, Object?> _redactAttrs(Map<String, Object?> attrs) {
  final result = <String, Object?>{};
  for (final entry in attrs.entries) {
    result[entry.key] = _isSensitiveKey(entry.key)
        ? sentryRedactedMarker
        : _redactValue(entry.value);
  }
  return result;
}

Object? _redactValue(Object? value) {
  if (value is Map) {
    final result = <String, Object?>{};
    for (final entry in value.entries) {
      final key = entry.key.toString();
      result[key] = _isSensitiveKey(key)
          ? sentryRedactedMarker
          : _redactValue(entry.value);
    }
    return result;
  }
  if (value is Iterable) {
    return <Object?>[for (final item in value) _redactValue(item)];
  }
  return value;
}

bool _isSensitiveKey(String key) {
  final normalized = key.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
  if (normalized.isEmpty) return false;

  const exactTerms = {
    'auth',
    'authentication',
    'authorisation',
    'authorization',
    'cookie',
    'cookies',
    'credential',
    'credentials',
    'passwd',
    'password',
    'passwords',
    'secret',
    'secrets',
    'setcookie',
    'token',
    'tokens',
  };
  if (exactTerms.contains(normalized)) return true;

  const containedTerms = [
    'authorisation',
    'authorization',
    'authentication',
    'cookie',
    'token',
    'secret',
    'password',
    'passwd',
    'credential',
    'apikey',
  ];
  for (final term in containedTerms) {
    if (normalized.contains(term)) return true;
  }

  // Catch auth compounds such as oauth/basicauth without treating "author"
  // or "authority" as credential material.
  if (normalized.endsWith('auth')) return true;
  if (normalized.startsWith('auth') && !normalized.startsWith('author')) {
    return true;
  }
  return false;
}

Map<String, Object?> _canonicalAttrs(
  Map<String, Object?> attrs,
  int maxStringLength,
) => <String, Object?>{
  for (final entry in attrs.entries)
    entry.key: _canonicalNested(entry.value, maxStringLength),
};

Object? _canonicalNested(Object? value, int maxStringLength) {
  if (value == null || value is bool) return value;
  if (value is String) return _boundString(value, maxStringLength);
  if (value is num) return value.isFinite ? value : value.toString();
  if (value is DateTime) return value.toUtc().toIso8601String();
  if (value is Duration) return value.inMicroseconds;
  if (value is Uri) return value.toString();
  if (value is Map) {
    return <String, Object?>{
      for (final entry in value.entries)
        entry.key.toString(): _canonicalNested(entry.value, maxStringLength),
    };
  }
  if (value is Iterable) {
    return <Object?>[
      for (final item in value) _canonicalNested(item, maxStringLength),
    ];
  }
  return _boundString(value.toString(), maxStringLength);
}

SentryAttribute _attributeFor(Object? value, int maxStringLength) {
  if (value is String) {
    return SentryAttribute.string(_boundString(value, maxStringLength));
  }
  if (value is bool) return SentryAttribute.bool(value);
  if (value is int) return SentryAttribute.int(value);
  if (value is double) {
    return value.isFinite
        ? SentryAttribute.double(value)
        : SentryAttribute.string(value.toString());
  }
  if (value is DateTime) {
    return SentryAttribute.string(value.toUtc().toIso8601String());
  }
  if (value is Duration) return SentryAttribute.int(value.inMicroseconds);
  if (value is Uri) return SentryAttribute.string(value.toString());
  if (value is Iterable) {
    return _attributeForIterable(value, maxStringLength);
  }
  if (value is Map) {
    return SentryAttribute.string(_boundedJson(value, maxStringLength));
  }
  return SentryAttribute.string(
    _boundString(value.toString(), maxStringLength),
  );
}

SentryAttribute _attributeForIterable(
  Iterable<Object?> iterable,
  int maxStringLength,
) {
  final items = iterable.toList(growable: false);
  if (items.isEmpty) return SentryAttribute.string('[]');
  if (items.every((item) => item is String)) {
    return SentryAttribute.stringArray([
      for (final item in items) _boundString(item as String, maxStringLength),
    ]);
  }
  if (items.every((item) => item is bool)) {
    return SentryAttribute.boolArray(items.cast<bool>());
  }
  if (items.every((item) => item is int)) {
    return SentryAttribute.intArray(items.cast<int>());
  }
  if (items.every((item) => item is double && item.isFinite)) {
    return SentryAttribute.doubleArray(items.cast<double>());
  }
  if (items.every((item) => item is DateTime)) {
    return SentryAttribute.stringArray([
      for (final item in items) (item as DateTime).toUtc().toIso8601String(),
    ]);
  }
  if (items.every((item) => item is Duration)) {
    return SentryAttribute.intArray([
      for (final item in items) (item as Duration).inMicroseconds,
    ]);
  }
  if (items.every((item) => item is Uri)) {
    return SentryAttribute.stringArray([
      for (final item in items) (item as Uri).toString(),
    ]);
  }
  return SentryAttribute.string(_boundedJson(items, maxStringLength));
}

String _boundedJson(Object? value, int maxStringLength) {
  final canonical = _canonicalNested(value, maxStringLength);
  return _boundString(jsonEncode(canonical), maxStringLength);
}

SentryLogLevel _structuredLevelFor(Level level) {
  final value = level.value;
  if (value < Level.debug.value) return SentryLogLevel.trace;
  if (value < Level.info.value) return SentryLogLevel.debug;
  if (value < Level.warning.value) return SentryLogLevel.info;
  if (value < Level.error.value) return SentryLogLevel.warn;
  if (value < Level.fatal.value) return SentryLogLevel.error;
  return SentryLogLevel.fatal;
}

SentryLevel _eventLevelFor(Level level) {
  final value = level.value;
  if (value < Level.info.value) return SentryLevel.debug;
  if (value < Level.warning.value) return SentryLevel.info;
  if (value < Level.error.value) return SentryLevel.warning;
  if (value < Level.fatal.value) return SentryLevel.error;
  return SentryLevel.fatal;
}

bool _isExactStructuredLevel(Level level, SentryLogLevel mapped) =>
    switch (mapped) {
      SentryLogLevel.trace => level == Level.trace,
      SentryLogLevel.debug => level == Level.debug,
      SentryLogLevel.info => level == Level.info,
      SentryLogLevel.warn => level == Level.warning,
      SentryLogLevel.error => level == Level.error,
      SentryLogLevel.fatal => level == Level.fatal,
    };

bool _isExactEventLevel(Level level, SentryLevel mapped) {
  if (mapped == SentryLevel.debug) return level == Level.debug;
  if (mapped == SentryLevel.info) return level == Level.info;
  if (mapped == SentryLevel.warning) return level == Level.warning;
  if (mapped == SentryLevel.error) return level == Level.error;
  if (mapped == SentryLevel.fatal) return level == Level.fatal;
  return false;
}
