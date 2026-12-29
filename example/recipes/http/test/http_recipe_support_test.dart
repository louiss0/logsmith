import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith_recipe_http/http_recipe_support.dart';
import 'package:test/test.dart';

void main() {
  group('HTTP outcome and severity policy', () {
    test('classifies status codes by status class', () {
      expect(httpOutcomeForStatus(100), HttpOutcome.success);
      expect(httpOutcomeForStatus(200), HttpOutcome.success);
      expect(httpOutcomeForStatus(302), HttpOutcome.success);
      expect(httpOutcomeForStatus(399), HttpOutcome.success);
      expect(httpOutcomeForStatus(400), HttpOutcome.clientStatus);
      expect(httpOutcomeForStatus(404), HttpOutcome.clientStatus);
      expect(httpOutcomeForStatus(499), HttpOutcome.clientStatus);
      expect(httpOutcomeForStatus(500), HttpOutcome.serverStatus);
      expect(httpOutcomeForStatus(503), HttpOutcome.serverStatus);
      expect(httpOutcomeForStatus(599), HttpOutcome.serverStatus);
      expect(httpOutcomeForStatus(600), HttpOutcome.unknown);
    });

    test('maps outcomes to the documented severity levels', () {
      expect(httpSeverityForOutcome(HttpOutcome.success), Level.info);
      expect(httpSeverityForOutcome(HttpOutcome.clientStatus), Level.warning);
      expect(httpSeverityForOutcome(HttpOutcome.cancelled), Level.warning);
      expect(httpSeverityForOutcome(HttpOutcome.serverStatus), Level.error);
      expect(httpSeverityForOutcome(HttpOutcome.transportError), Level.error);
      expect(httpSeverityForOutcome(HttpOutcome.timeout), Level.error);
      expect(httpSeverityForOutcome(HttpOutcome.unknown), Level.error);
    });

    test(
      'formats durations as millisecond numbers without losing precision',
      () {
        expect(httpDurationMilliseconds(const Duration(milliseconds: 42)), 42);
        expect(
          httpDurationMilliseconds(const Duration(microseconds: 1500)),
          1.5,
        );
        expect(httpDurationMilliseconds(Duration.zero), 0);
      },
    );
  });

  group('sanitized URL parts', () {
    test('omits user-info and query values', () {
      final uri = Uri.parse(
        'https://user:secret@Example.com:8443/a%20b/items'
        '?token=top-secret&page=2&page=3&empty=&flag',
      );

      final parts = httpUrlParts(uri);

      expect(parts, {
        'scheme': 'https',
        'host': 'example.com',
        'port': 8443,
        'path': '/a%20b/items',
        'query_keys': ['token', 'page', 'empty', 'flag'],
      });
      expect(parts.toString(), isNot(contains('secret')));
      expect(parts.toString(), isNot(contains('top-secret')));
      expect(parts.toString(), isNot(contains('user')));
    });

    test('uses default ports and omits empty path and query', () {
      final parts = httpUrlParts(Uri.parse('https://example.com'));
      expect(parts, {'scheme': 'https', 'host': 'example.com', 'port': 443});
    });

    test('prefixes redirect final URL parts', () {
      final parts = httpFinalUrlParts(
        Uri.parse('http://final.example:8080/done?code=secret'),
      );
      expect(parts, {
        'final_scheme': 'http',
        'final_host': 'final.example',
        'final_port': 8080,
        'final_path': '/done',
        'final_query_keys': ['code'],
      });
    });
  });

  group('shared summary schema', () {
    test('builds allowlisted normal attrs only', () {
      final summary = HttpOperationSummary(
        client: 'http',
        operationId: 'op-1',
        method: 'POST',
        uri: Uri.parse(
          'https://user:secret@api.example.com/v1/orders?token=top-secret',
        ),
        outcome: HttpOutcome.success,
        status: 201,
        duration: const Duration(milliseconds: 25),
        headersDuration: const Duration(milliseconds: 10),
        bodyDuration: const Duration(milliseconds: 15),
        request: const HttpBodyMetadata(
          present: true,
          type: 'bytes',
          contentType: 'application/json',
          contentLength: 18,
          debugPreviewValue: _previewValue,
        ),
        response: const HttpBodyMetadata(
          present: true,
          type: 'stream',
          contentType: 'application/json',
          contentLength: 9,
        ),
      );

      final attrs = summary.toAttrs(includeDebugDetail: false);

      expect(attrs, {
        'http': {
          'client': 'http',
          'operation_id': 'op-1',
          'method': 'POST',
          'scheme': 'https',
          'host': 'api.example.com',
          'port': 443,
          'path': '/v1/orders',
          'query_keys': ['token'],
          'status': 201,
          'outcome': 'success',
          'duration_ms': 25,
          'headers_ms': 10,
          'body_ms': 15,
          'request': {
            'body_present': true,
            'body_type': 'bytes',
            'content_type': 'application/json',
            'content_length': 18,
          },
          'response': {
            'body_present': true,
            'body_type': 'stream',
            'content_type': 'application/json',
            'content_length': 9,
          },
        },
      });
      expect(attrs.toString(), isNot(contains('secret')));
      expect(attrs.toString(), isNot(contains('body_preview')));
    });

    test('omits missing timing phases instead of zero-filling', () {
      final summary = HttpOperationSummary(
        client: 'http',
        method: 'GET',
        uri: Uri.parse('https://api.example.com/items'),
        outcome: HttpOutcome.success,
        status: 200,
      );

      final http =
          summary.toAttrs(includeDebugDetail: false)['http']!
              as Map<String, Object?>;

      expect(http.containsKey('duration_ms'), isFalse);
      expect(http.containsKey('headers_ms'), isFalse);
      expect(http.containsKey('body_ms'), isFalse);
    });

    test(
      'includes redirect, retry, attempt, and error facts when supplied',
      () {
        final summary = HttpOperationSummary(
          client: 'dio',
          operationId: 'op-2',
          attemptId: 'attempt-2',
          attempt: 2,
          method: 'GET',
          uri: Uri.parse('https://api.example.com/start?x=1'),
          outcome: HttpOutcome.serverStatus,
          status: 503,
          duration: const Duration(milliseconds: 100),
          retryDelay: const Duration(milliseconds: 500),
          redirectCount: 2,
          finalUri: Uri.parse('https://final.example.com/done?y=secret'),
          error: const HttpErrorFacts(
            type: 'DioException',
            category: HttpErrorCategory.status,
          ),
        );

        final http =
            summary.toAttrs(includeDebugDetail: false)['http']!
                as Map<String, Object?>;

        expect(http['attempt'], 2);
        expect(http['attempt_id'], 'attempt-2');
        expect(http['retry'], {'attempt': 2, 'delay_ms': 500});
        expect(http['redirect'], {
          'count': 2,
          'final_scheme': 'https',
          'final_host': 'final.example.com',
          'final_port': 443,
          'final_path': '/done',
          'final_query_keys': ['y'],
        });
        expect(http['error'], {'type': 'DioException', 'category': 'status'});
        expect(http.toString(), isNot(contains('secret')));
      },
    );

    test('includes debug previews only when debug detail is enabled', () {
      final summary = HttpOperationSummary(
        client: 'http',
        method: 'POST',
        uri: Uri.parse('https://api.example.com/items'),
        outcome: HttpOutcome.clientStatus,
        status: 400,
        request: const HttpBodyMetadata(
          present: true,
          type: 'bytes',
          debugPreviewValue: _previewValue,
        ),
        error: const HttpErrorFacts(
          type: 'ClientException',
          category: HttpErrorCategory.status,
          debugMessagePreviewValue: _messagePreviewValue,
        ),
      );
      Object? encode(Object? value) => const _TestEncoder().encode(value);

      final normal = summary.toAttrs(includeDebugDetail: false);
      final debug = summary.toAttrs(
        includeDebugDetail: true,
        previewEncoder: encode,
      );

      expect(normal.toString(), isNot(contains('body_preview')));
      expect(normal.toString(), isNot(contains('message_preview')));

      final debugHttp = debug['http']! as Map<String, Object?>;
      final request = debugHttp['request']! as Map<String, Object?>;
      final error = debugHttp['error']! as Map<String, Object?>;
      expect(request['body_preview'], {
        'password': '<redacted>',
        'note': 'hello',
      });
      expect(error['message_preview'], 'sanitized preview');
    });

    test(
      'drops preview detail and reports failures without losing metadata',
      () {
        final reported = <Object>[];
        final summary = HttpOperationSummary(
          client: 'http',
          method: 'POST',
          uri: Uri.parse('https://api.example.com/items'),
          outcome: HttpOutcome.success,
          status: 200,
          request: HttpBodyMetadata(
            present: true,
            type: 'bytes',
            debugPreviewValue: () => throw StateError('preview failed'),
          ),
        );

        final attrs = summary.toAttrs(
          includeDebugDetail: true,
          previewEncoder: const _TestEncoder().encode,
          onError: (error, _) => reported.add(error),
        );

        final http = attrs['http']! as Map<String, Object?>;
        final request = http['request']! as Map<String, Object?>;
        expect(request, {'body_present': true, 'body_type': 'bytes'});
        expect(request.containsKey('body_preview'), isFalse);
        expect(reported, hasLength(1));
        expect(reported.single, isA<StateError>());
      },
    );
  });

  group('shared record emitter', () {
    test('defaults to allow-all and emits with outcome severity', () {
      final records = <Record>[];
      final log = CallbackLogger(records.add);
      final emitter = HttpRecordEmitter(logger: log);
      final summary = HttpOperationSummary(
        client: 'http',
        method: 'GET',
        uri: Uri.parse('https://api.example.com/items'),
        outcome: HttpOutcome.clientStatus,
        status: 404,
      );

      emitter.emit(summary);

      expect(records, hasLength(1));
      expect(records.single.level, Level.warning);
      expect(records.single.message, 'http request');
      expect(records.single.attrs.keys, ['http']);
      expect(records.single.error, isNull);
      expect(records.single.stackTrace, isNull);
    });

    test('suppresses records when the predicate returns false', () {
      final records = <Record>[];
      final emitter = HttpRecordEmitter(
        logger: CallbackLogger(records.add),
        filter: (facts) => facts.status != 204,
      );

      emitter.emit(
        HttpOperationSummary(
          client: 'http',
          method: 'GET',
          uri: Uri.parse('https://api.example.com/items'),
          outcome: HttpOutcome.success,
          status: 204,
        ),
      );

      expect(records, isEmpty);
    });

    test('contains and reports predicate failures', () {
      final records = <Record>[];
      final reported = <Object>[];
      final emitter = HttpRecordEmitter(
        logger: CallbackLogger(records.add),
        filter: (facts) => throw StateError('filter failed'),
        onError: (error, _) => reported.add(error),
      );

      emitter.emit(
        HttpOperationSummary(
          client: 'http',
          method: 'GET',
          uri: Uri.parse('https://api.example.com/items'),
          outcome: HttpOutcome.success,
          status: 200,
        ),
      );

      expect(records, isEmpty);
      expect(reported.single, isA<StateError>());
    });

    test('contains logging failures and reporting hook failures', () {
      final reported = <Object>[];
      final emitter = HttpRecordEmitter(
        logger: _ThrowingLogger(),
        onError: (error, _) {
          reported.add(error);
          throw StateError('reporter failed');
        },
      );

      expect(
        () => emitter.emit(
          HttpOperationSummary(
            client: 'http',
            method: 'GET',
            uri: Uri.parse('https://api.example.com/items'),
            outcome: HttpOutcome.success,
            status: 200,
          ),
        ),
        returnsNormally,
      );
      expect(reported.single, isA<UnsupportedError>());
    });

    test('passes cheap facts to the synchronous predicate', () {
      HttpLogFacts? seen;
      final records = <Record>[];
      final emitter = HttpRecordEmitter(
        logger: CallbackLogger(records.add),
        filter: (facts) {
          seen = facts;
          return true;
        },
      );

      emitter.emit(
        HttpOperationSummary(
          client: 'http',
          operationId: 'op-9',
          method: 'DELETE',
          uri: Uri.parse('https://api.example.com/items/9?force=1'),
          outcome: HttpOutcome.serverStatus,
          status: 503,
          duration: const Duration(milliseconds: 12),
          error: const HttpErrorFacts(
            type: 'ClientException',
            category: HttpErrorCategory.transport,
          ),
        ),
      );

      expect(seen, isNotNull);
      expect(seen!.client, 'http');
      expect(seen!.operationId, 'op-9');
      expect(seen!.method, 'DELETE');
      expect(seen!.uri.path, '/items/9');
      expect(seen!.status, 503);
      expect(seen!.outcome, HttpOutcome.serverStatus);
      expect(seen!.duration, const Duration(milliseconds: 12));
      expect(seen!.errorType, 'ClientException');
      expect(seen!.errorCategory, HttpErrorCategory.transport);
    });

    test('uses the configured message and debug flag', () {
      final records = <Record>[];
      final emitter = HttpRecordEmitter(
        logger: CallbackLogger(records.add),
        message: emitterMessage,
        debug: true,
        previewEncoder: const _TestEncoder().encode,
      );

      emitter.emit(
        HttpOperationSummary(
          client: 'http',
          method: 'POST',
          uri: Uri.parse('https://api.example.com/items'),
          outcome: HttpOutcome.success,
          status: 200,
          request: const HttpBodyMetadata(
            present: true,
            type: 'bytes',
            debugPreviewValue: _previewValue,
          ),
        ),
      );

      final http = records.single.attrs['http']! as Map<String, Object?>;
      final request = http['request']! as Map<String, Object?>;
      expect(records.single.message, emitterMessage);
      expect(request['body_preview'], {
        'password': '<redacted>',
        'note': 'hello',
      });
    });
  });

  group('shared operation metadata and IDs', () {
    test('merges explicit call metadata over resolver metadata', () {
      const call = HttpOperationMetadata(
        operationId: 'call-id',
        attempt: 2,
        timeoutType: 'request',
      );
      const resolved = HttpOperationMetadata(
        operationId: 'resolver-id',
        attemptId: 'attempt-1',
        retryDelay: Duration(milliseconds: 25),
        cancellationType: 'user',
      );

      final merged = call.merge(resolved);

      expect(merged.operationId, 'call-id');
      expect(merged.attemptId, 'attempt-1');
      expect(merged.attempt, 2);
      expect(merged.retryDelay, const Duration(milliseconds: 25));
      expect(merged.timeoutType, 'request');
      expect(merged.cancellationType, 'user');
    });

    test('default generator produces opaque distinct IDs', () {
      final first = defaultHttpOperationIdGenerator();
      final second = defaultHttpOperationIdGenerator();

      expect(first, isNotEmpty);
      expect(second, isNotEmpty);
      expect(first, isNot(second));
      expect(first, isNot(contains('http://')));
      expect(first, isNot(contains('https://')));
    });
  });
}

const String emitterMessage = 'http request';

const Object? Function()? _previewValue = _preview;
const Object? Function()? _messagePreviewValue = _messagePreview;

Object? _preview() => <String, Object?>{'password': 'hunter2', 'note': 'hello'};

Object? _messagePreview() => 'sanitized preview';

final class _TestEncoder {
  const _TestEncoder();

  Object? encode(Object? value) {
    if (value is Map) {
      return <String, Object?>{
        for (final entry in value.entries)
          '${entry.key}': entry.key == 'password' ? '<redacted>' : entry.value,
      };
    }
    return value;
  }
}

final class _ThrowingLogger extends Logger {
  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    throw UnsupportedError('logger failed');
  }

  @override
  Logger withAttrs(Map<String, Object?> attrs) => this;
}
