import 'dart:async';

import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith_recipe_sentry/logsmith_recipe_sentry.dart';
import 'package:sentry/sentry.dart';
import 'package:test/test.dart';

Map<String, Object?> attrsOf(Map<String, SentryAttribute> attributes) => {
  for (final entry in attributes.entries) entry.key: entry.value.value,
};

final class RecordedStructuredLog {
  RecordedStructuredLog(this.level, this.body, this.attributes);

  final SentryLogLevel level;
  final String body;
  final Map<String, SentryAttribute> attributes;
}

final class FakeStructuredLogSink implements SentryStructuredLogSink {
  final List<RecordedStructuredLog> logs = [];

  @override
  void log(
    SentryLogLevel level,
    String body,
    Map<String, SentryAttribute> attributes,
  ) {
    logs.add(
      RecordedStructuredLog(
        level,
        body,
        Map<String, SentryAttribute>.unmodifiable(attributes),
      ),
    );
  }
}

final class CapturedEvent {
  CapturedEvent(this.event, this.stackTrace, this.hint);

  final SentryEvent event;
  final StackTrace? stackTrace;
  final Hint? hint;
}

final class FakeEventSink implements SentryEventSink {
  final List<CapturedEvent> events = [];

  @override
  Future<void> captureEvent(
    SentryEvent event, {
    StackTrace? stackTrace,
    Hint? hint,
  }) async {
    events.add(CapturedEvent(event, stackTrace, hint));
  }
}

final class FakeBreadcrumbSink implements SentryBreadcrumbSink {
  final List<Breadcrumb> breadcrumbs = [];
  final List<Hint?> hints = [];

  @override
  Future<void> addBreadcrumb(Breadcrumb crumb, {Hint? hint}) async {
    breadcrumbs.add(crumb);
    hints.add(hint);
  }
}

final class RecipeHarness {
  RecipeHarness({
    SentryRecipeConfig config = const SentryRecipeConfig(),
    SentryLogFilter? filter,
    SentryRecipeErrorReporter? onError,
    String? name,
  }) : structuredLogs = FakeStructuredLogSink(),
       events = FakeEventSink(),
       breadcrumbs = FakeBreadcrumbSink() {
    bridge = SentryRecipeBridge(
      config: config,
      structuredLogSink: structuredLogs,
      eventSink: events,
      breadcrumbSink: breadcrumbs,
      filter: filter,
      onError: onError,
    );
    logger = bridge.createLogger(name: name);
  }

  final FakeStructuredLogSink structuredLogs;
  final FakeEventSink events;
  final FakeBreadcrumbSink breadcrumbs;
  late final SentryRecipeBridge bridge;
  late final CallbackLogger logger;
}

void main() {
  group('factory and channel segmentation', () {
    test('returns a CallbackLogger carrying the configured name', () {
      final harness = RecipeHarness(name: 'checkout');
      expect(harness.logger, isA<CallbackLogger>());
      expect(harness.logger.name, 'checkout');
    });

    test('trace and debug become breadcrumbs while info and above become '
        'structured logs', () {
      final harness = RecipeHarness();
      harness.logger.trace('trace message');
      harness.logger.debug('debug message');
      harness.logger.info('info message');
      harness.logger.success('success message');
      harness.logger.warning('warning message');
      harness.logger.error('error message');
      harness.logger.fatal('fatal message');

      expect(harness.breadcrumbs.breadcrumbs.map((crumb) => crumb.message), [
        'trace message',
        'debug message',
      ]);
      expect(harness.structuredLogs.logs.map((log) => log.body), [
        'info message',
        'success message',
        'warning message',
        'error message',
        'fatal message',
      ]);
    });

    test('disabling a segmented channel drops instead of rerouting', () {
      final noStructured = RecipeHarness(
        config: const SentryRecipeConfig(structuredLogsEnabled: false),
      );
      noStructured.logger.info('dropped info');
      expect(noStructured.structuredLogs.logs, isEmpty);
      expect(noStructured.breadcrumbs.breadcrumbs, isEmpty);

      final noBreadcrumbs = RecipeHarness(
        config: const SentryRecipeConfig(breadcrumbsEnabled: false),
      );
      noBreadcrumbs.logger.debug('dropped debug');
      expect(noBreadcrumbs.structuredLogs.logs, isEmpty);
      expect(noBreadcrumbs.breadcrumbs.breadcrumbs, isEmpty);
    });

    test('segmentation threshold is configurable numerically', () {
      final harness = RecipeHarness(
        config: const SentryRecipeConfig(structuredLogThreshold: Level.debug),
      );
      harness.logger.trace('trace');
      harness.logger.debug('debug');
      harness.logger.info('info');

      expect(harness.breadcrumbs.breadcrumbs.map((c) => c.message), ['trace']);
      expect(harness.structuredLogs.logs.map((log) => log.body), [
        'debug',
        'info',
      ]);
    });
  });

  group('severity mapping', () {
    test('structured logs floor numerically onto Sentry log levels', () {
      final harness = RecipeHarness(
        config: const SentryRecipeConfig(
          structuredLogThreshold: Level.custom(-200, 'ALL'),
        ),
      );
      const customLow = Level.custom(-100, 'VERBOSE');
      const customMid = Level.custom(2, 'NOTICE');
      const customHigh = Level.custom(10, 'CRITICAL');
      const customPanic = Level.custom(100, 'PANIC');

      harness.logger.trace('trace');
      harness.logger.debug('debug');
      harness.logger.info('info');
      harness.logger.success('success');
      harness.logger.warning('warning');
      harness.logger.error('error');
      harness.logger.fatal('fatal');
      harness.logger.log(customLow, 'custom low');
      harness.logger.log(customMid, 'custom mid');
      harness.logger.log(customHigh, 'custom high');
      harness.logger.log(customPanic, 'custom panic');

      expect(harness.structuredLogs.logs.map((log) => log.level), [
        SentryLogLevel.trace,
        SentryLogLevel.debug,
        SentryLogLevel.info,
        SentryLogLevel.info,
        SentryLogLevel.warn,
        SentryLogLevel.error,
        SentryLogLevel.fatal,
        SentryLogLevel.trace,
        SentryLogLevel.info,
        SentryLogLevel.error,
        SentryLogLevel.fatal,
      ]);
    });

    test('breadcrumbs floor numerically and clamp trace to debug', () {
      final harness = RecipeHarness(
        config: const SentryRecipeConfig(structuredLogThreshold: Level.fatal),
      );
      harness.logger.trace('trace');
      harness.logger.debug('debug');
      harness.logger.info('info');
      harness.logger.success('success');
      harness.logger.warning('warning');
      harness.logger.error('error');

      expect(harness.breadcrumbs.breadcrumbs.map((crumb) => crumb.level), [
        SentryLevel.debug,
        SentryLevel.debug,
        SentryLevel.info,
        SentryLevel.info,
        SentryLevel.warning,
        SentryLevel.error,
      ]);
    });

    test('lossy mappings preserve original level identity and exact built-ins '
        'do not add redundant metadata', () {
      final harness = RecipeHarness(
        config: const SentryRecipeConfig(structuredLogThreshold: Level.fatal),
      );
      harness.logger.info('exact info');
      harness.logger.trace('lossy trace');
      harness.logger.success('lossy success');
      const custom = Level.custom(2, 'NOTICE');
      harness.logger.log(custom, 'lossy custom');

      final structured = RecipeHarness();
      structured.logger.info('exact structured info');
      structured.logger.success('lossy structured success');
      structured.logger.log(custom, 'lossy structured custom');

      expect(harness.breadcrumbs.breadcrumbs[0].data, isNull);
      expect(
        harness.breadcrumbs.breadcrumbs[1].data,
        containsPair('logsmith.level_name', 'TRACE'),
      );
      expect(
        harness.breadcrumbs.breadcrumbs[1].data,
        containsPair('logsmith.level_value', -8),
      );
      expect(
        harness.breadcrumbs.breadcrumbs[2].data,
        containsPair('logsmith.level_name', 'SUCCESS'),
      );
      expect(
        harness.breadcrumbs.breadcrumbs[3].data,
        containsPair('logsmith.level_name', 'NOTICE'),
      );
      expect(
        harness.breadcrumbs.breadcrumbs[3].data,
        containsPair('logsmith.level_value', 2),
      );

      expect(
        structured.structuredLogs.logs[0].attributes.containsKey(
          'logsmith.level_name',
        ),
        isFalse,
      );
      expect(
        structured
            .structuredLogs
            .logs[1]
            .attributes['logsmith.level_name']
            ?.value,
        'SUCCESS',
      );
      expect(
        structured
            .structuredLogs
            .logs[1]
            .attributes['logsmith.level_value']
            ?.value,
        0,
      );
      expect(
        structured
            .structuredLogs
            .logs[2]
            .attributes['logsmith.level_name']
            ?.value,
        'NOTICE',
      );
    });
  });

  group('structured attr conversion', () {
    test('flattens nested maps and canonicalizes scalar meanings', () {
      final harness = RecipeHarness(name: 'orders');
      final when = DateTime.utc(2026, 1, 2, 3, 4, 5, 678);
      harness.bridge.handleRecord(
        Record(
          time: when,
          level: Level.info,
          message: 'converted',
          name: 'orders',
          attrs: {
            'user': {'id': 7, 'active': true, 'ratio': 1.5},
            'at': when,
            'duration': const Duration(microseconds: 1234),
            'uri': Uri.parse('https://example.com/a?b=c'),
            'nan': double.nan,
            'pos_inf': double.infinity,
            'neg_inf': double.negativeInfinity,
            'text': 'hello',
          },
        ),
      );

      final attrs = attrsOf(harness.structuredLogs.logs.single.attributes);
      expect(attrs['user.id'], 7);
      expect(attrs['user.active'], isTrue);
      expect(attrs['user.ratio'], 1.5);
      expect(attrs['at'], when.toUtc().toIso8601String());
      expect(attrs['duration'], 1234);
      expect(attrs['uri'], 'https://example.com/a?b=c');
      expect(attrs['nan'], 'NaN');
      expect(attrs['pos_inf'], 'Infinity');
      expect(attrs['neg_inf'], '-Infinity');
      expect(attrs['text'], 'hello');
    });

    test('keeps homogeneous supported scalar arrays typed and encodes '
        'mixed or nested iterables as canonical JSON', () {
      final harness = RecipeHarness();
      final when = DateTime.utc(2026, 1, 2, 3, 4, 5);
      harness.bridge.handleRecord(
        Record(
          time: when,
          level: Level.info,
          message: 'arrays',
          attrs: {
            'strings': ['a', 'b'],
            'bools': [true, false],
            'ints': [1, 2],
            'doubles': [1.0, 2.5],
            'dates': [when],
            'durations': [const Duration(seconds: 1)],
            'uris': [Uri.parse('https://example.com')],
            'mixed': [1, 'a'],
            'nested': [
              [1],
              [2],
            ],
            'empty': [],
            'nonfinite': [double.nan],
            'maps': [
              {'a': 1},
            ],
            'nulls': [null, 1],
          },
        ),
      );

      final attrs = attrsOf(harness.structuredLogs.logs.single.attributes);
      expect(attrs['strings'], isA<List<String>>());
      expect(attrs['strings'], ['a', 'b']);
      expect(attrs['bools'], isA<List<bool>>());
      expect(attrs['bools'], [true, false]);
      expect(attrs['ints'], isA<List<int>>());
      expect(attrs['ints'], [1, 2]);
      expect(attrs['doubles'], isA<List<double>>());
      expect(attrs['doubles'], [1.0, 2.5]);
      expect(attrs['dates'], isA<List<String>>());
      expect(attrs['dates'], [when.toUtc().toIso8601String()]);
      expect(attrs['durations'], isA<List<int>>());
      expect(attrs['durations'], [1000000]);
      expect(attrs['uris'], isA<List<String>>());
      expect(attrs['uris'], ['https://example.com']);
      expect(attrs['mixed'], '[1,"a"]');
      expect(attrs['nested'], '[[1],[2]]');
      expect(attrs['empty'], '[]');
      expect(attrs['nonfinite'], '["NaN"]');
      expect(attrs['maps'], '[{"a":1}]');
      expect(attrs['nulls'], '[null,1]');
    });

    test('preserves null paths in a sidecar and first-wins flattening '
        'collisions in a collision sidecar', () {
      final harness = RecipeHarness();
      harness.bridge.handleRecord(
        Record(
          time: DateTime.utc(2026),
          level: Level.info,
          message: 'sidecars',
          attrs: {
            'a': null,
            'nested': {'b': null, 'c': 1},
            'x': {'y': 1},
            'x.y': 2,
          },
        ),
      );

      final attrs = attrsOf(harness.structuredLogs.logs.single.attributes);
      expect(attrs.containsKey('a'), isFalse);
      expect(attrs.containsKey('nested.b'), isFalse);
      expect(attrs['nested.c'], 1);
      expect(attrs['x.y'], 1);
      expect(attrs['logsmith.null_attrs'], isA<List<String>>());
      expect(attrs['logsmith.null_attrs'], ['a', 'nested.b']);
      expect(attrs['logsmith.collision_attrs'], isA<List<String>>());
      expect(attrs['logsmith.collision_attrs'], ['x.y']);

      final nullFirst = RecipeHarness();
      nullFirst.bridge.handleRecord(
        Record(
          time: DateTime.utc(2026),
          level: Level.info,
          message: 'null first',
          attrs: {
            'x.y': null,
            'x': {'y': 2},
          },
        ),
      );
      final nullFirstAttrs = attrsOf(
        nullFirst.structuredLogs.logs.single.attributes,
      );
      expect(nullFirstAttrs.containsKey('x.y'), isFalse);
      expect(nullFirstAttrs['logsmith.null_attrs'], ['x.y']);
      expect(nullFirstAttrs['logsmith.collision_attrs'], ['x.y']);
    });

    test('redacts conservative key vocabulary before conversion without '
        'speculative free-text redaction', () {
      final harness = RecipeHarness();
      harness.bridge.handleRecord(
        Record(
          time: DateTime.utc(2026),
          level: Level.info,
          message: 'redaction',
          attrs: {
            'authorization': 'Bearer secret',
            'Cookie': 'a=b',
            'apiKey': 'key',
            'headers': {'Authorization': 'Bearer x', 'accept': 'json'},
            'items': [
              {'token': 't', 'name': 'n'},
            ],
            'auth': {'user': 'u'},
            'password_hint': 'value',
            'message_text': 'password=secret',
          },
        ),
      );

      final attrs = attrsOf(harness.structuredLogs.logs.single.attributes);
      expect(attrs['authorization'], '<redacted>');
      expect(attrs['Cookie'], '<redacted>');
      expect(attrs['apiKey'], '<redacted>');
      expect(attrs['headers.Authorization'], '<redacted>');
      expect(attrs['headers.accept'], 'json');
      expect(attrs['items'], '[{"token":"<redacted>","name":"n"}]');
      expect(attrs['auth'], '<redacted>');
      expect(attrs.containsKey('auth.user'), isFalse);
      expect(attrs['password_hint'], '<redacted>');
      expect(attrs['message_text'], 'password=secret');
    });
  });

  group('bounds and operational metadata', () {
    test('messages are raw but bounded with a stable truncation marker', () {
      final harness = RecipeHarness(
        config: const SentryRecipeConfig(maxStringLength: 32),
      );
      final long = 'password=secret ${'x' * 100}';
      harness.logger.info(long);
      final body = harness.structuredLogs.logs.single.body;
      expect(body.length, 32);
      expect(body, endsWith('<truncated>'));
      expect(body, startsWith('password=secret '));
      expect(body.contains('<redacted>'), isFalse);
    });

    test('default bound is 8192 for messages and attr strings', () {
      final harness = RecipeHarness();
      harness.logger.info('a' * 9000, attrs: {'long': 'b' * 9000});
      final log = harness.structuredLogs.logs.single;
      expect(log.body.length, 8192);
      expect(log.body, endsWith('<truncated>'));
      final value = log.attributes['long']?.value as String;
      expect(value.length, 8192);
      expect(value, endsWith('<truncated>'));
    });

    test('complex JSON and attr strings use the configured bound', () {
      final harness = RecipeHarness(
        config: const SentryRecipeConfig(maxStringLength: 32),
      );
      harness.bridge.handleRecord(
        Record(
          time: DateTime.utc(2026),
          level: Level.info,
          message: 'bounded',
          attrs: {
            'long': 'a' * 100,
            'complex': [
              'b' * 100,
              {'c': 'd' * 100},
            ],
          },
        ),
      );
      final attrs = attrsOf(harness.structuredLogs.logs.single.attributes);
      expect((attrs['long'] as String).length, 32);
      expect(attrs['long'], endsWith('<truncated>'));
      expect((attrs['complex'] as String).length, 32);
      expect(attrs['complex'], endsWith('<truncated>'));
    });

    test('rejects a configured bound shorter than the truncation marker', () {
      expect(
        () => SentryRecipeBridge(
          config: const SentryRecipeConfig(maxStringLength: 4),
        ),
        throwsArgumentError,
      );
    });

    test('structured metadata preserves original time, logger, caller, '
        'isolate, error type only, and lossy level identity', () {
      final harness = RecipeHarness();
      final when = DateTime.utc(2026, 2, 3, 4, 5, 6, 789);
      final error = StateError('boom');
      final stack = StackTrace.fromString(
        'Error\n#0 secret_stack_marker (package:x/y.dart:1:1)',
      );
      const isolate = IsolateIdentity(id: 42, vmId: 'vm-1', name: 'main');
      harness.bridge.handleRecord(
        Record(
          time: when,
          level: Level.error,
          message: 'failed',
          name: 'billing',
          attrs: {'order': 1},
          error: error,
          stackTrace: stack,
          caller: 'lib/app.dart:12:3',
          isolate: isolate,
        ),
      );

      final attrs = attrsOf(harness.structuredLogs.logs.single.attributes);
      expect(attrs['logsmith.time'], when.toUtc().toIso8601String());
      expect(attrs['logsmith.logger_name'], 'billing');
      expect(attrs['logsmith.caller'], 'lib/app.dart:12:3');
      expect(attrs['logsmith.isolate.id'], 42);
      expect(attrs['logsmith.isolate.vm_id'], 'vm-1');
      expect(attrs['logsmith.isolate.name'], 'main');
      expect(attrs['logsmith.error_type'], 'StateError');
      expect(attrs['logsmith.level_name'], isNull);
      expect(attrs['logsmith.level_value'], isNull);
      final serialized = attrs.values.map((value) => '$value').join('|');
      expect(serialized, isNot(contains('boom')));
      expect(serialized, isNot(contains('secret_stack_marker')));
      expect(serialized, isNot(contains('StateError: boom')));
    });
  });

  group('breadcrumbs and issue events', () {
    test('breadcrumbs preserve exact timestamps, category, default type, and '
        'redacted canonical nested data', () {
      final harness = RecipeHarness(name: 'billing');
      final when = DateTime.utc(2026, 3, 4, 5, 6, 7, 890);
      final date = DateTime.utc(2026, 1, 2, 3, 4, 5);
      harness.bridge.handleRecord(
        Record(
          time: when,
          level: Level.debug,
          message: 'debug detail',
          name: 'billing',
          attrs: {
            'headers': {'Authorization': 'Bearer x', 'accept': 'json'},
            'list': [
              {'token': 't', 'name': 'n'},
            ],
            'nullable': null,
            'date': date,
            'duration': const Duration(microseconds: 321),
            'uri': Uri.parse('https://example.com/x'),
            'nan': double.nan,
          },
        ),
      );

      final crumb = harness.breadcrumbs.breadcrumbs.single;
      expect(crumb.timestamp, when);
      expect(crumb.message, 'debug detail');
      expect(crumb.category, 'billing');
      expect(crumb.type, isNull);
      expect(crumb.level, SentryLevel.debug);
      expect(crumb.data, {
        'headers': {'Authorization': '<redacted>', 'accept': 'json'},
        'list': [
          {'token': '<redacted>', 'name': 'n'},
        ],
        'nullable': null,
        'date': date.toUtc().toIso8601String(),
        'duration': 321,
        'uri': 'https://example.com/x',
        'nan': 'NaN',
      });
      expect(harness.breadcrumbs.hints.single, isNull);
    });

    test('breadcrumb category falls back to logsmith when unnamed', () {
      final harness = RecipeHarness();
      harness.logger.debug('unnamed');
      expect(
        harness.breadcrumbs.breadcrumbs.single.category,
        sentryDefaultBreadcrumbCategory,
      );
      expect(sentryDefaultBreadcrumbCategory, 'logsmith');
    });

    test('error events are captured for error+ records carrying an error '
        'object with complete event fields, record hint, and logsmith '
        'context', () {
      final harness = RecipeHarness();
      final when = DateTime.utc(2026, 4, 5, 6, 7, 8, 901);
      final error = ArgumentError('secret error message');
      final stack = StackTrace.fromString(
        'Error\n#0 event_stack_marker (package:x/y.dart:1:1)',
      );
      const isolate = IsolateIdentity(id: 7, name: 'worker');
      final record = Record(
        time: when,
        level: Level.error,
        message: 'operation failed',
        name: 'payments',
        attrs: {
          'order': {'id': 9},
          'token': 'secret-token',
          'nullable': null,
        },
        error: error,
        stackTrace: stack,
        caller: 'lib/pay.dart:3:4',
        isolate: isolate,
      );
      harness.bridge.handleRecord(record);

      final captured = harness.events.events.single;
      final event = captured.event;
      expect(event.timestamp, when);
      expect(event.logger, 'payments');
      expect(event.message?.formatted, 'operation failed');
      expect(event.level, SentryLevel.error);
      expect(event.throwable, same(error));
      expect(captured.stackTrace, same(stack));
      expect(event.tags, isNull);
      expect(event.fingerprint, isNull);
      expect(
        identical(captured.hint?.get(sentryLogsmithRecordHintKey), record),
        isTrue,
      );

      final context = event.contexts['logsmith'] as Map<String, Object?>;
      expect(context['time'], when.toUtc().toIso8601String());
      expect(context['logger_name'], 'payments');
      expect(context['caller'], 'lib/pay.dart:3:4');
      expect(context['error_type'], 'ArgumentError');
      expect(context['level_name'], isNull);
      expect(context['level_value'], isNull);
      expect(context['isolate'], {'id': 7, 'name': 'worker'});
      expect(context['attrs'], {
        'order': {'id': 9},
        'token': '<redacted>',
        'nullable': null,
      });
      expect('$context'.contains('secret error message'), isFalse);
      expect('$context'.contains('event_stack_marker'), isFalse);
    });

    test('hybrid issue-event capture requires error+ with an error object or '
        'fatal without one', () {
      final harness = RecipeHarness();
      final error = StateError('debug failure');

      harness.bridge.handleRecord(
        Record(
          time: DateTime.utc(2026),
          level: Level.debug,
          message: 'debug with error',
          error: error,
          stackTrace: StackTrace.current,
        ),
      );
      harness.bridge.handleRecord(
        Record(
          time: DateTime.utc(2026),
          level: Level.error,
          message: 'error message without error object',
        ),
      );
      harness.bridge.handleRecord(
        Record(
          time: DateTime.utc(2026),
          level: Level.warning,
          message: 'warning with error',
          error: error,
          stackTrace: StackTrace.current,
        ),
      );
      expect(harness.events.events, isEmpty);

      harness.bridge.handleRecord(
        Record(
          time: DateTime.utc(2026),
          level: Level.fatal,
          message: 'fatal without error',
        ),
      );
      final fatal = harness.events.events.single.event;
      expect(fatal.message?.formatted, 'fatal without error');
      expect(fatal.throwable, isNull);
      expect(fatal.exceptions, isNull);
      expect(fatal.level, SentryLevel.fatal);
      expect(harness.events.events.single.stackTrace, isNull);

      final withError = RecipeHarness();
      withError.bridge.handleRecord(
        Record(
          time: DateTime.utc(2026),
          level: Level.error,
          message: 'error with error',
          error: error,
          stackTrace: StackTrace.current,
        ),
      );
      expect(withError.events.events.single.event.throwable, same(error));
    });

    test('error events stay independent of channel disabling and respect '
        'errorEventsEnabled', () {
      final disabledChannels = RecipeHarness(
        config: const SentryRecipeConfig(
          structuredLogsEnabled: false,
          breadcrumbsEnabled: false,
        ),
      );
      final error = StateError('still captured');
      disabledChannels.logger.error(
        'failed',
        error: error,
        stackTrace: StackTrace.current,
      );
      expect(disabledChannels.structuredLogs.logs, isEmpty);
      expect(disabledChannels.breadcrumbs.breadcrumbs, isEmpty);
      expect(
        disabledChannels.events.events.single.event.throwable,
        same(error),
      );

      final disabledEvents = RecipeHarness(
        config: const SentryRecipeConfig(errorEventsEnabled: false),
      );
      disabledEvents.logger.error(
        'failed',
        error: error,
        stackTrace: StackTrace.current,
      );
      expect(disabledEvents.events.events, isEmpty);
      expect(disabledEvents.structuredLogs.logs.single.body, 'failed');
    });

    test('lossy event levels preserve original level identity in the logsmith '
        'context', () {
      final harness = RecipeHarness();
      const custom = Level.custom(100, 'PANIC');
      harness.bridge.handleRecord(
        Record(
          time: DateTime.utc(2026),
          level: custom,
          message: 'panic',
          error: StateError('boom'),
          stackTrace: StackTrace.current,
        ),
      );
      final event = harness.events.events.single.event;
      expect(event.level, SentryLevel.fatal);
      final context = event.contexts['logsmith'] as Map<String, Object?>;
      expect(context['level_name'], 'PANIC');
      expect(context['level_value'], 100);
    });
  });

  group('filtering, containment, and non-blocking capture', () {
    test(
      'synchronous filter runs before delivery and can suppress records',
      () {
        final seen = <Record>[];
        final harness = RecipeHarness(
          filter: (record) {
            seen.add(record);
            return record.message != 'drop';
          },
        );
        harness.logger.info('drop');
        harness.logger.info('keep', attrs: {'a': 1});

        expect(seen.map((record) => record.message), ['drop', 'keep']);
        expect(harness.structuredLogs.logs.single.body, 'keep');
        expect(harness.structuredLogs.logs.single.attributes['a']?.value, 1);
      },
    );

    test(
      'filter failure suppresses the record, is contained, and reported',
      () {
        final errors = <Object>[];
        final harness = RecipeHarness(
          filter: (_) => throw StateError('filter failed'),
          onError: (error, _) => errors.add(error),
        );
        expect(() => harness.logger.error('boom'), returnsNormally);
        expect(harness.structuredLogs.logs, isEmpty);
        expect(harness.breadcrumbs.breadcrumbs, isEmpty);
        expect(harness.events.events, isEmpty);
        expect(errors, [isA<StateError>()]);
      },
    );

    test('synchronous sink failures degrade locally and are reported without '
        'throwing', () {
      final errors = <Object>[];
      final structured = _ThrowingStructuredLogSink();
      final events = _ThrowingEventSink();
      final breadcrumbs = _ThrowingBreadcrumbSink();
      final bridge = SentryRecipeBridge(
        structuredLogSink: structured,
        eventSink: events,
        breadcrumbSink: breadcrumbs,
        onError: (error, _) => errors.add(error),
      );
      final logger = bridge.createLogger();

      expect(
        () => logger.error(
          'fails all',
          error: StateError('failure'),
          stackTrace: StackTrace.current,
        ),
        returnsNormally,
      );
      expect(structured.calls, 1);
      expect(events.calls, 1);
      expect(breadcrumbs.calls, 0);
      expect(errors, hasLength(2));

      expect(() => logger.debug('fails crumb'), returnsNormally);
      expect(breadcrumbs.calls, 1);
      expect(errors, hasLength(3));
    });

    test('event failure does not prevent structured-log delivery and '
        'structured-log failure does not prevent event delivery', () {
      final eventErrors = <Object>[];
      final eventFails = SentryRecipeBridge(
        eventSink: _ThrowingEventSink(),
        onError: (error, _) => eventErrors.add(error),
      );
      final eventFailsLogs = FakeStructuredLogSink();
      final eventFailsBridge = SentryRecipeBridge(
        eventSink: _ThrowingEventSink(),
        structuredLogSink: eventFailsLogs,
        onError: (error, _) => eventErrors.add(error),
      );
      eventFailsBridge.createLogger().error(
        'still logged',
        error: StateError('x'),
        stackTrace: StackTrace.current,
      );
      expect(eventFailsLogs.logs.single.body, 'still logged');
      expect(eventErrors, hasLength(1));
      expect(eventFails.createLogger(), isA<CallbackLogger>());

      final structuredErrors = <Object>[];
      final eventSink = FakeEventSink();
      final structuredFailsBridge = SentryRecipeBridge(
        structuredLogSink: _ThrowingStructuredLogSink(),
        eventSink: eventSink,
        onError: (error, _) => structuredErrors.add(error),
      );
      structuredFailsBridge.createLogger().error(
        'event still captured',
        error: StateError('x'),
        stackTrace: StackTrace.current,
      );
      expect(
        eventSink.events.single.event.message?.formatted,
        'event still captured',
      );
      expect(structuredErrors, hasLength(1));
    });

    test('asynchronous event and breadcrumb failures are guarded and '
        'reported', () async {
      final errors = <Object>[];
      final bridge = SentryRecipeBridge(
        eventSink: _AsyncFailingEventSink(),
        breadcrumbSink: _AsyncFailingBreadcrumbSink(),
        onError: (error, _) => errors.add(error),
      );
      final logger = bridge.createLogger();
      logger.error(
        'async event fails',
        error: StateError('x'),
        stackTrace: StackTrace.current,
      );
      logger.debug('async breadcrumb fails');
      await Future<void>.delayed(Duration.zero);
      expect(errors, hasLength(2));
    });

    test('error reporting failures are contained and never recurse through '
        'Sentry sinks', () {
      var errorCalls = 0;
      final structured = _ThrowingStructuredLogSink();
      final events = _ThrowingEventSink();
      final bridge = SentryRecipeBridge(
        structuredLogSink: structured,
        eventSink: events,
        onError: (_, _) {
          errorCalls++;
          throw StateError('reporter failed');
        },
      );
      expect(
        () => bridge.createLogger().error(
          'one record',
          error: StateError('failure'),
          stackTrace: StackTrace.current,
        ),
        returnsNormally,
      );
      expect(errorCalls, 2);
      expect(structured.calls, 1);
      expect(events.calls, 1);
    });

    test('event and breadcrumb capture are non-blocking', () async {
      final eventCompleter = Completer<void>();
      final crumbCompleter = Completer<void>();
      final eventSink = _CompleterEventSink(eventCompleter);
      final breadcrumbSink = _CompleterBreadcrumbSink(crumbCompleter);
      final bridge = SentryRecipeBridge(
        eventSink: eventSink,
        breadcrumbSink: breadcrumbSink,
      );
      final logger = bridge.createLogger();

      logger.error(
        'not blocked',
        error: StateError('x'),
        stackTrace: StackTrace.current,
      );
      logger.debug('crumb not blocked');
      expect(eventSink.calls, 1);
      expect(breadcrumbSink.calls, 1);
      expect(eventCompleter.isCompleted, isFalse);
      expect(crumbCompleter.isCompleted, isFalse);

      eventCompleter.complete();
      crumbCompleter.complete();
      await Future<void>.delayed(Duration.zero);
    });

    test(
      'production static sinks are safe no-ops before Sentry init',
      () async {
        final logger = createSentryLogger(name: 'pre-init');
        expect(() {
          logger.trace('trace');
          logger.debug('debug');
          logger.info('info');
          logger.error(
            'error',
            error: StateError('before init'),
            stackTrace: StackTrace.current,
          );
          logger.fatal('fatal');
        }, returnsNormally);
        await Future<void>.delayed(Duration.zero);
      },
    );

    test('withAttrs delivers persistent attrs through the callback logger', () {
      final harness = RecipeHarness();
      final derived = harness.logger.withAttrs({'request_id': 'r-1'});
      derived.info('derived', attrs: {'step': 2});
      final attrs = attrsOf(harness.structuredLogs.logs.single.attributes);
      expect(attrs['request_id'], 'r-1');
      expect(attrs['step'], 2);
    });
  });
}

final class _ThrowingStructuredLogSink implements SentryStructuredLogSink {
  int calls = 0;

  @override
  void log(
    SentryLogLevel level,
    String body,
    Map<String, SentryAttribute> attributes,
  ) {
    calls++;
    throw StateError('structured sink failed');
  }
}

final class _ThrowingEventSink implements SentryEventSink {
  int calls = 0;

  @override
  Future<void> captureEvent(
    SentryEvent event, {
    StackTrace? stackTrace,
    Hint? hint,
  }) {
    calls++;
    throw StateError('event sink failed');
  }
}

final class _ThrowingBreadcrumbSink implements SentryBreadcrumbSink {
  int calls = 0;

  @override
  Future<void> addBreadcrumb(Breadcrumb crumb, {Hint? hint}) {
    calls++;
    throw StateError('breadcrumb sink failed');
  }
}

final class _AsyncFailingEventSink implements SentryEventSink {
  @override
  Future<void> captureEvent(
    SentryEvent event, {
    StackTrace? stackTrace,
    Hint? hint,
  }) => Future<void>.error(StateError('async event failed'));
}

final class _AsyncFailingBreadcrumbSink implements SentryBreadcrumbSink {
  @override
  Future<void> addBreadcrumb(Breadcrumb crumb, {Hint? hint}) =>
      Future<void>.error(StateError('async breadcrumb failed'));
}

final class _CompleterEventSink implements SentryEventSink {
  _CompleterEventSink(this.completer);

  final Completer<void> completer;
  int calls = 0;

  @override
  Future<void> captureEvent(
    SentryEvent event, {
    StackTrace? stackTrace,
    Hint? hint,
  }) {
    calls++;
    return completer.future;
  }
}

final class _CompleterBreadcrumbSink implements SentryBreadcrumbSink {
  _CompleterBreadcrumbSink(this.completer);

  final Completer<void> completer;
  int calls = 0;

  @override
  Future<void> addBreadcrumb(Breadcrumb crumb, {Hint? hint}) {
    calls++;
    return completer.future;
  }
}
