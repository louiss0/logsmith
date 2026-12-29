import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:http/retry.dart';
import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith_recipe_http/logsmith_recipe_http.dart';
import 'package:test/test.dart';

import 'fake_http.dart';

void main() {
  group('LoggingHttpClient', () {
    test('emits one compact phase-aware success summary', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final controller = StreamController<List<int>>();
      final fake = FakeHttpClient((request) async {
        time.advance(const Duration(milliseconds: 12));
        return streamedResponse(
          statusCode: 200,
          body: controller.stream,
          contentLength: 3,
          headers: const {'content-type': 'text/plain'},
          request: request,
        );
      });
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-test-1',
        timeSource: time,
      );
      final request = http.Request(
        'GET',
        Uri.parse(
          'https://user:secret@api.example.com:8443/v1/items?token=top-secret&page=2',
        ),
      );

      final responseFuture = client.send(request);
      final response = await responseFuture;

      expect(records, isEmpty);

      final bodyFuture = response.stream.toBytes();
      time.advance(const Duration(milliseconds: 30));
      controller.add(<int>[1, 2, 3]);
      await controller.close();
      expect(await bodyFuture, <int>[1, 2, 3]);

      expect(records, hasLength(1));
      final record = records.single;
      expect(record.level, Level.info);
      expect(record.message, 'http request');
      expect(record.error, isNull);
      expect(record.stackTrace, isNull);
      expect(record.attrs.keys, ['http']);
      expect(httpAttrs(record), {
        'client': 'http',
        'operation_id': 'op-test-1',
        'method': 'GET',
        'scheme': 'https',
        'host': 'api.example.com',
        'port': 8443,
        'path': '/v1/items',
        'query_keys': ['token', 'page'],
        'status': 200,
        'outcome': 'success',
        'duration_ms': 42,
        'headers_ms': 12,
        'body_ms': 30,
        'request': {
          'body_present': false,
          'body_type': 'bytes',
          'content_length': 0,
        },
        'response': {
          'body_present': true,
          'body_type': 'stream',
          'content_type': 'text/plain',
          'content_length': 3,
        },
      });
      expect(record.attrs.toString(), isNot(contains('secret')));
      expect(record.attrs.toString(), isNot(contains('top-secret')));
    });

    test(
      'inherited convenience methods flow through the wrapper once',
      () async {
        final records = <Record>[];
        final fake = FakeHttpClient(
          (request) async => streamedResponse(
            statusCode: 200,
            body: Stream<List<int>>.value(<int>[104, 105]),
            contentLength: 2,
            headers: const {'content-type': 'text/plain'},
            request: request,
          ),
        );
        final client = LoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-get',
        );

        final response = await client.get(
          Uri.parse('https://api.example.com/greet'),
        );

        expect(response.body, 'hi');
        expect(records, hasLength(1));
        final attrs = httpAttrs(records.single);
        expect(attrs['operation_id'], 'op-get');
        expect(attrs['method'], 'GET');
        expect(attrs['status'], 200);
        expect(attrs['outcome'], 'success');
        expect(attrs['duration_ms'], isA<num>());
        expect(attrs['headers_ms'], isA<num>());
        expect(attrs['body_ms'], isA<num>());
      },
    );

    test('maps completed status classes to outcomes and severity', () async {
      const cases = <int, (String, Level)>{
        204: ('success', Level.info),
        302: ('success', Level.info),
        400: ('client_status', Level.warning),
        404: ('client_status', Level.warning),
        499: ('client_status', Level.warning),
        500: ('server_status', Level.error),
        503: ('server_status', Level.error),
        599: ('server_status', Level.error),
        600: ('unknown', Level.error),
      };

      for (final entry in cases.entries) {
        final records = <Record>[];
        final fake = FakeHttpClient(
          (request) async => streamedResponse(
            statusCode: entry.key,
            body: Stream<List<int>>.empty(),
            contentLength: 0,
            request: request,
          ),
        );
        final client = LoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-${entry.key}',
        );

        await client.get(Uri.parse('https://api.example.com/status'));

        expect(records, hasLength(1), reason: 'status ${entry.key}');
        final attrs = httpAttrs(records.single);
        expect(attrs['status'], entry.key);
        expect(attrs['outcome'], entry.value.$1, reason: 'status ${entry.key}');
        expect(
          records.single.level,
          entry.value.$2,
          reason: 'status ${entry.key}',
        );
        expect(attrs.containsKey('error'), isFalse);
      }
    });

    test('classifies a transport failure and rethrows it unchanged', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final error = http.ClientException(
        'secret-token failed for https://user:pass@api.example.com/items?token=top-secret',
        Uri.parse('https://api.example.com/items?token=top-secret'),
      );
      final fake = FakeHttpClient((request) async {
        time.advance(const Duration(milliseconds: 7));
        throw error;
      });
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-fail',
        timeSource: time,
      );

      await expectLater(
        client.get(Uri.parse('https://api.example.com/items?token=top-secret')),
        throwsA(same(error)),
      );

      expect(records, hasLength(1));
      final record = records.single;
      expect(record.level, Level.error);
      final attrs = httpAttrs(record);
      expect(attrs, {
        'client': 'http',
        'operation_id': 'op-fail',
        'method': 'GET',
        'scheme': 'https',
        'host': 'api.example.com',
        'port': 443,
        'path': '/items',
        'query_keys': ['token'],
        'outcome': 'transport_error',
        'duration_ms': 7,
        'headers_ms': 7,
        'request': {
          'body_present': false,
          'body_type': 'bytes',
          'content_length': 0,
        },
        'error': {'type': 'ClientException', 'category': 'transport'},
      });
      expect(attrs.containsKey('status'), isFalse);
      expect(attrs.containsKey('body_ms'), isFalse);
      expect(attrs.containsKey('message_preview'), isFalse);
      expect(attrs.toString(), isNot(contains('secret')));
      expect(attrs.toString(), isNot(contains('top-secret')));
    });

    test(
      'classifies typed timeout evidence without parsing messages',
      () async {
        final records = <Record>[];
        final fake = FakeHttpClient(
          (request) async => throw TimeoutException('secret timeout message'),
        );
        final client = LoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-timeout',
        );

        await expectLater(
          client.get(Uri.parse('https://api.example.com/slow')),
          throwsA(isA<TimeoutException>()),
        );

        expect(records, hasLength(1));
        final record = records.single;
        expect(record.level, Level.error);
        final attrs = httpAttrs(record);
        expect(attrs['outcome'], 'timeout');
        expect(attrs['error'], {
          'type': 'TimeoutException',
          'category': 'timeout',
          'timeout_type': 'timeout_exception',
        });
        expect(attrs.toString(), isNot(contains('secret timeout message')));
      },
    );

    test('classifies typed abort evidence as cancelled warning', () async {
      final records = <Record>[];
      final error = http.RequestAbortedException(
        Uri.parse('https://user:secret@api.example.com/items?token=top-secret'),
      );
      final fake = FakeHttpClient((request) async => throw error);
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-abort',
      );

      await expectLater(
        client.get(Uri.parse('https://api.example.com/items')),
        throwsA(same(error)),
      );

      expect(records, hasLength(1));
      final record = records.single;
      expect(record.level, Level.warning);
      final attrs = httpAttrs(record);
      expect(attrs['outcome'], 'cancelled');
      expect(attrs['error'], {
        'type': 'RequestAbortedException',
        'category': 'cancelled',
        'cancellation_type': 'abort_trigger',
      });
      expect(attrs.toString(), isNot(contains('top-secret')));
    });

    test('never infers timeout or cancellation from exception text', () async {
      final records = <Record>[];
      final fake = FakeHttpClient(
        (request) async => throw http.ClientException(
          'timeout cancelled deadline exceeded by user',
        ),
      );
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-text',
      );

      await expectLater(
        client.get(Uri.parse('https://api.example.com/items')),
        throwsA(isA<http.ClientException>()),
      );

      final attrs = httpAttrs(records.single);
      expect(attrs['outcome'], 'transport_error');
      expect(attrs['error'], {
        'type': 'ClientException',
        'category': 'transport',
      });
    });

    test('explicit timeout metadata overrides abort evidence', () async {
      final records = <Record>[];
      final fake = FakeHttpClient(
        (request) async => throw http.RequestAbortedException(request.url),
      );
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-meta-timeout',
      );

      await expectLater(
        client.sendWithMetadata(
          http.Request('GET', Uri.parse('https://api.example.com/slow')),
          metadata: const HttpOperationMetadata(timeoutType: 'request'),
        ),
        throwsA(isA<http.RequestAbortedException>()),
      );

      final attrs = httpAttrs(records.single);
      expect(attrs['outcome'], 'timeout');
      expect(attrs['error'], {
        'type': 'RequestAbortedException',
        'category': 'timeout',
        'timeout_type': 'request',
      });
      expect(records.single.level, Level.error);
    });

    test(
      'explicit cancellation metadata overrides transport evidence',
      () async {
        final records = <Record>[];
        final fake = FakeHttpClient(
          (request) async => throw http.ClientException('socket closed'),
        );
        final client = LoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-meta-cancel',
        );

        await expectLater(
          client.sendWithMetadata(
            http.Request('GET', Uri.parse('https://api.example.com/items')),
            metadata: const HttpOperationMetadata(cancellationType: 'user'),
          ),
          throwsA(isA<http.ClientException>()),
        );

        final attrs = httpAttrs(records.single);
        expect(attrs['outcome'], 'cancelled');
        expect(attrs['error'], {
          'type': 'ClientException',
          'category': 'cancelled',
          'cancellation_type': 'user',
        });
        expect(records.single.level, Level.warning);
      },
    );

    test(
      'observes a fired Abortable trigger as cancellation evidence',
      () async {
        final records = <Record>[];
        final trigger = Completer<void>();
        final request = http.AbortableRequest(
          'GET',
          Uri.parse('https://api.example.com/items'),
          abortTrigger: trigger.future,
        );
        final fake = FakeHttpClient((request) async {
          await trigger.future;
          throw http.ClientException('connection aborted');
        });
        final client = LoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-trigger',
        );

        final future = client.send(request);
        trigger.complete();
        await expectLater(future, throwsA(isA<http.ClientException>()));

        final attrs = httpAttrs(records.single);
        expect(attrs['outcome'], 'cancelled');
        expect(attrs['error'], {
          'type': 'ClientException',
          'category': 'cancelled',
          'cancellation_type': 'abort_trigger',
        });
        expect(records.single.level, Level.warning);
      },
    );

    test('reports initial and final sanitized redirect metadata', () async {
      final records = <Record>[];
      final finalUri = Uri.parse(
        'https://user:secret@final.example.com:9443/done?code=top-secret&page=2',
      );
      final fake = FakeHttpClient(
        (request) async => _UrlStreamedResponse(
          Stream<List<int>>.empty(),
          200,
          url: finalUri,
          contentLength: 0,
          request: request,
        ),
      );
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-redirect',
      );

      final response = await client.send(
        http.Request(
          'GET',
          Uri.parse('https://api.example.com/start?token=top-secret'),
        ),
      );
      await response.stream.drain<void>();

      expect(response, isA<http.BaseResponseWithUrl>());
      expect((response as http.BaseResponseWithUrl).url, finalUri);
      final attrs = httpAttrs(records.single);
      expect(attrs['scheme'], 'https');
      expect(attrs['host'], 'api.example.com');
      expect(attrs['query_keys'], ['token']);
      expect(attrs['redirect'], {
        'final_scheme': 'https',
        'final_host': 'final.example.com',
        'final_port': 9443,
        'final_path': '/done',
        'final_query_keys': ['code', 'page'],
      });
      expect((attrs['redirect']! as Map).containsKey('count'), isFalse);
      expect(attrs.toString(), isNot(contains('top-secret')));
      expect(attrs.toString(), isNot(contains('secret')));
    });

    test('omits redirect metadata when the final URL is unchanged', () async {
      final records = <Record>[];
      final uri = Uri.parse('https://api.example.com/items');
      final fake = FakeHttpClient(
        (request) async => _UrlStreamedResponse(
          Stream<List<int>>.empty(),
          200,
          url: uri,
          contentLength: 0,
          request: request,
        ),
      );
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-same-url',
      );

      final response = await client.send(http.Request('GET', uri));
      await response.stream.drain<void>();

      expect(httpAttrs(records.single).containsKey('redirect'), isFalse);
    });

    test(
      'does not fabricate attempts for internal or composed retries',
      () async {
        final records = <Record>[];
        final fake = FakeHttpClient((request) async {
          // Simulate an inner client that retries internally before returning.
          final first = streamedResponse(
            statusCode: 503,
            body: Stream.value(<int>[1]),
            contentLength: 1,
          );
          await first.stream.drain<void>();
          return streamedResponse(
            statusCode: 200,
            body: Stream.value(<int>[2]),
            contentLength: 1,
            request: request,
          );
        });
        final client = LoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-inner-retry',
        );

        final response = await client.get(
          Uri.parse('https://api.example.com/items'),
        );

        expect(response.bodyBytes, [2]);
        expect(records, hasLength(1));
        final attrs = httpAttrs(records.single);
        expect(attrs['status'], 200);
        expect(attrs['outcome'], 'success');
        expect(attrs.containsKey('attempt'), isFalse);
        expect(attrs.containsKey('attempt_id'), isFalse);
        expect(attrs.containsKey('retry'), isFalse);
      },
    );

    test(
      'composes inside RetryClient without fabricating attempt identity',
      () async {
        final records = <Record>[];
        var attempts = 0;
        var operationCounter = 0;
        final fake = FakeHttpClient((request) async {
          attempts++;
          return streamedResponse(
            statusCode: attempts == 1 ? 503 : 200,
            body: Stream.value(<int>[attempts]),
            contentLength: 1,
            request: request,
          );
        });
        final logging = LoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-${++operationCounter}',
        );
        final retrying = RetryClient(
          logging,
          retries: 1,
          when: (response) => response.statusCode == 503,
          delay: (_) => Duration.zero,
        );

        final response = await retrying.get(
          Uri.parse('https://api.example.com/retry'),
        );

        expect(response.bodyBytes, [2]);
        expect(records, hasLength(2));
        expect(records.map((record) => httpAttrs(record)['operation_id']), [
          'op-1',
          'op-2',
        ]);
        expect(records.map((record) => httpAttrs(record)['status']), [
          503,
          200,
        ]);
        expect(records.map((record) => httpAttrs(record)['outcome']), [
          'server_status',
          'success',
        ]);
        expect(records.map((record) => record.level), [
          Level.error,
          Level.info,
        ]);
        for (final record in records) {
          final attrs = httpAttrs(record);
          expect(attrs.containsKey('attempt'), isFalse);
          expect(attrs.containsKey('attempt_id'), isFalse);
          expect(attrs.containsKey('retry'), isFalse);
        }
      },
    );

    test('emits explicit attempt and retry metadata when supplied', () async {
      final records = <Record>[];
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 200,
          body: Stream.value(<int>[1]),
          contentLength: 1,
          request: request,
        ),
      );
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-generated',
      );

      final response = await client.sendWithMetadata(
        http.Request('GET', Uri.parse('https://api.example.com/items')),
        metadata: const HttpOperationMetadata(
          operationId: 'op-explicit',
          attemptId: 'attempt-2',
          attempt: 2,
          retryDelay: Duration(milliseconds: 500),
        ),
      );
      await response.stream.drain<void>();

      final attrs = httpAttrs(records.single);
      expect(attrs['operation_id'], 'op-explicit');
      expect(attrs['attempt_id'], 'attempt-2');
      expect(attrs['attempt'], 2);
      expect(attrs['retry'], {'attempt': 2, 'delay_ms': 500});
    });

    test('never finalizes or reads a StreamedRequest body', () async {
      final records = <Record>[];
      final request = http.StreamedRequest(
        'POST',
        Uri.parse('https://api.example.com/upload'),
      )..contentLength = 4;
      request.sink.add(<int>[1, 2, 3, 4]);
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 200,
          body: Stream.value(<int>[1]),
          contentLength: 1,
          request: request,
        ),
      );
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-stream-request',
      );

      final response = await client.send(request);

      expect(request.finalized, isFalse);
      await response.stream.drain<void>();
      expect(request.finalized, isFalse);
      final attrs = httpAttrs(records.single);
      expect(attrs['request'], {
        'body_present': true,
        'body_type': 'stream',
        'content_length': 4,
      });
      expect((attrs['request']! as Map).containsKey('body_preview'), isFalse);
      unawaited(request.sink.close());
    });

    test('never finalizes or reads a MultipartRequest body', () async {
      final records = <Record>[];
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('https://api.example.com/upload'),
      )..fields['title'] = 'report';
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 200,
          body: Stream.value(<int>[1]),
          contentLength: 1,
          request: request,
        ),
      );
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-multipart',
      );

      final response = await client.send(request);
      await response.stream.drain<void>();

      expect(request.finalized, isFalse);
      final attrs = httpAttrs(records.single);
      final requestAttrs = nestedAttrs(attrs, 'request');
      expect(requestAttrs['body_present'], true);
      expect(requestAttrs['body_type'], 'multipart');
      expect(requestAttrs.containsKey('body_preview'), isFalse);
    });

    test(
      'does not listen to a response body before the application does',
      () async {
        final records = <Record>[];
        final controller = StreamController<List<int>>();
        final fake = FakeHttpClient(
          (request) async => streamedResponse(
            statusCode: 200,
            body: controller.stream,
            contentLength: 3,
            headers: const {'content-type': 'text/plain'},
            request: request,
          ),
        );
        final client = LoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-lazy-body',
        );

        final response = await client.send(
          http.Request('GET', Uri.parse('https://api.example.com/items')),
        );

        expect(controller.hasListener, isFalse);
        expect(records, isEmpty);

        final bodyFuture = response.stream.toBytes();
        expect(controller.hasListener, isTrue);
        controller.add(<int>[1, 2, 3]);
        await controller.close();

        expect(await bodyFuture, <int>[1, 2, 3]);
        expect(records, hasLength(1));
      },
    );

    test('omits unknown response body presence for chunked bodies', () async {
      final records = <Record>[];
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 200,
          body: Stream.value(<int>[1, 2]),
          headers: const {'content-type': 'application/octet-stream'},
          request: request,
        ),
      );
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-chunked',
      );

      await client.get(Uri.parse('https://api.example.com/stream'));

      final responseAttrs = nestedAttrs(httpAttrs(records.single), 'response');
      expect(responseAttrs, {
        'body_type': 'stream',
        'content_type': 'application/octet-stream',
      });
      expect(responseAttrs.containsKey('body_present'), isFalse);
      expect(responseAttrs.containsKey('content_length'), isFalse);
    });

    test('records a body error after headers without masking it', () async {
      final records = <Record>[];
      final controller = StreamController<List<int>>();
      final error = http.ClientException('secret body failure');
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 200,
          body: controller.stream,
          contentLength: 10,
          request: request,
        ),
      );
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-body-error',
      );

      final response = await client.send(
        http.Request('GET', Uri.parse('https://api.example.com/items')),
      );
      final errorFuture = Completer<Object>();
      response.stream.listen(
        (_) {},
        onError: (Object error, StackTrace stackTrace) {
          errorFuture.complete(error);
        },
        cancelOnError: true,
      );
      controller.addError(error);

      expect(await errorFuture.future, same(error));
      await controller.close();

      expect(records, hasLength(1));
      final attrs = httpAttrs(records.single);
      expect(attrs['status'], 200);
      expect(attrs['outcome'], 'success');
      expect(records.single.level, Level.info);
      expect(attrs['error'], {
        'type': 'ClientException',
        'category': 'transport',
      });
      expect(attrs.containsKey('body_ms'), isTrue);
      expect(attrs.toString(), isNot(contains('secret body failure')));
    });

    test('records terminal summary when the caller cancels the body', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      var sourceCancelled = false;
      final controller = StreamController<List<int>>(
        onCancel: () {
          sourceCancelled = true;
        },
      );
      final fake = FakeHttpClient((request) async {
        time.advance(const Duration(milliseconds: 5));
        return streamedResponse(
          statusCode: 200,
          body: controller.stream,
          contentLength: 10,
          request: request,
        );
      });
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-cancel-body',
        timeSource: time,
      );

      final response = await client.send(
        http.Request('GET', Uri.parse('https://api.example.com/items')),
      );
      final subscription = response.stream.listen((_) {});
      time.advance(const Duration(milliseconds: 8));
      await subscription.cancel();

      expect(sourceCancelled, isTrue);
      expect(records, hasLength(1));
      final attrs = httpAttrs(records.single);
      expect(attrs['status'], 200);
      expect(attrs['outcome'], 'success');
      expect(attrs['headers_ms'], 5);
      expect(attrs['body_ms'], 8);
      expect(attrs['duration_ms'], 13);
      await controller.close();
    });

    test('records client_status for read() status errors without duplicate records', () async {
      final records = <Record>[];
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 404,
          body: Stream.value(<int>[110, 111]),
          contentLength: 2,
          request: request,
        ),
      );
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-read-404',
      );

      await expectLater(
        client.read(
          Uri.parse('https://api.example.com/items?token=top-secret'),
        ),
        throwsA(isA<http.ClientException>()),
      );

      expect(records, hasLength(1));
      final attrs = httpAttrs(records.single);
      expect(attrs['status'], 404);
      expect(attrs['outcome'], 'client_status');
      expect(records.single.level, Level.warning);
      expect(attrs.toString(), isNot(contains('top-secret')));
    });

    test(
      'defaults filtering to allow-all and suppresses on false or throw',
      () async {
        final records = <Record>[];
        final errors = <Object>[];
        var allow = false;
        final fake = FakeHttpClient(
          (request) async => streamedResponse(
            statusCode: 200,
            body: Stream.value(<int>[1]),
            contentLength: 1,
            request: request,
          ),
        );
        final client = LoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-filter',
          filter: (facts) => allow,
          onError: (error, _) => errors.add(error),
        );

        await client.get(Uri.parse('https://api.example.com/items'));
        expect(records, isEmpty);
        expect(errors, isEmpty);

        allow = true;
        await client.get(Uri.parse('https://api.example.com/items'));
        expect(records, hasLength(1));
        expect(errors, isEmpty);

        final throwingClient = LoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-filter-throw',
          filter: (facts) => throw StateError('filter failed'),
          onError: (error, _) => errors.add(error),
        );
        await throwingClient.get(Uri.parse('https://api.example.com/items'));
        expect(records, hasLength(1));
        expect(errors.single, isA<StateError>());
      },
    );

    test('passes status, outcome, and URI facts to the predicate', () async {
      final records = <Record>[];
      HttpLogFacts? seen;
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 500,
          body: Stream.value(<int>[1]),
          contentLength: 1,
          request: request,
        ),
      );
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-facts',
        filter: (facts) {
          seen = facts;
          return facts.status == 500 &&
              facts.outcome == HttpOutcome.serverStatus;
        },
      );

      await client.get(Uri.parse('https://api.example.com/items?page=2'));

      expect(seen, isNotNull);
      expect(seen!.client, 'http');
      expect(seen!.operationId, 'op-facts');
      expect(seen!.method, 'GET');
      expect(seen!.uri.toString(), 'https://api.example.com/items?page=2');
      expect(seen!.status, 500);
      expect(seen!.outcome, HttpOutcome.serverStatus);
      expect(records, hasLength(1));
    });

    test('contains logger failures on success and failure paths', () async {
      final reported = <Object>[];
      final fakeSuccess = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 200,
          body: Stream.value(<int>[1]),
          contentLength: 1,
          request: request,
        ),
      );
      final successClient = LoggingHttpClient(
        fakeSuccess,
        logger: _ThrowingLogger(),
        operationIdGenerator: () => 'op-log-fail',
        onError: (error, _) => reported.add(error),
      );

      final response = await successClient.get(
        Uri.parse('https://api.example.com/items'),
      );
      expect(response.statusCode, 200);
      expect(reported.single, isA<UnsupportedError>());

      reported.clear();
      final original = http.ClientException('network failed');
      final fakeFailure = FakeHttpClient((request) async => throw original);
      final failureClient = LoggingHttpClient(
        fakeFailure,
        logger: _ThrowingLogger(),
        operationIdGenerator: () => 'op-log-fail-2',
        onError: (error, _) {
          reported.add(error);
          throw StateError('reporter failed');
        },
      );

      await expectLater(
        failureClient.get(Uri.parse('https://api.example.com/items')),
        throwsA(same(original)),
      );
      expect(reported, isNotEmpty);
      expect(reported.every((error) => error is UnsupportedError), isTrue);
    });

    test(
      'contains ID generation, resolver, and time source failures',
      () async {
        final records = <Record>[];
        final reported = <Object>[];
        final fake = FakeHttpClient(
          (request) async => streamedResponse(
            statusCode: 200,
            body: Stream.value(<int>[1]),
            contentLength: 1,
            request: request,
          ),
        );
        final client = LoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => throw StateError('id failed'),
          metadataResolver: (request) => throw StateError('resolver failed'),
          timeSource: _ThrowingTimeSource(),
          onError: (error, _) => reported.add(error),
        );

        final response = await client.get(
          Uri.parse('https://api.example.com/items'),
        );

        expect(response.statusCode, 200);
        expect(records, hasLength(1));
        final attrs = httpAttrs(records.single);
        expect(attrs.containsKey('operation_id'), isFalse);
        expect(attrs.containsKey('duration_ms'), isFalse);
        expect(attrs.containsKey('headers_ms'), isFalse);
        expect(attrs.containsKey('body_ms'), isFalse);
        expect(
          reported.whereType<StateError>().map((error) => error.message),
          containsAll(<String>['resolver failed', 'id failed']),
        );
      },
    );

    test(
      'injectable, resolver, and per-call IDs follow override precedence',
      () async {
        final records = <Record>[];
        final fake = FakeHttpClient(
          (request) async => streamedResponse(
            statusCode: 200,
            body: Stream.value(<int>[1]),
            contentLength: 1,
            request: request,
          ),
        );
        var counter = 0;
        final client = LoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'generated-${++counter}',
          metadataResolver: (request) =>
              const HttpOperationMetadata(operationId: 'resolver-id'),
        );

        await client.get(Uri.parse('https://api.example.com/one'));
        expect(httpAttrs(records.last)['operation_id'], 'resolver-id');
        expect(counter, 0);

        final response = await client.sendWithMetadata(
          http.Request('GET', Uri.parse('https://api.example.com/two')),
          metadata: const HttpOperationMetadata(operationId: 'call-id'),
        );
        await response.stream.drain<void>();
        expect(httpAttrs(records.last)['operation_id'], 'call-id');
        expect(counter, 0);

        final generatedRecords = <Record>[];
        final generatedClient = LoggingHttpClient(
          fake,
          logger: CallbackLogger(generatedRecords.add),
          operationIdGenerator: () => 'generated-${++counter}',
        );
        await generatedClient.get(Uri.parse('https://api.example.com/three'));
        await generatedClient.get(Uri.parse('https://api.example.com/four'));
        expect(
          generatedRecords.map((record) => httpAttrs(record)['operation_id']),
          ['generated-1', 'generated-2'],
        );
      },
    );

    test('uses a configurable client label and opaque default IDs', () async {
      final records = <Record>[];
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 200,
          body: Stream.value(<int>[1]),
          contentLength: 1,
          request: request,
        ),
      );
      final client = LoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        clientName: 'orders-api',
      );

      await client.get(Uri.parse('https://api.example.com/one'));
      await client.get(Uri.parse('https://api.example.com/two'));

      expect(records, hasLength(2));
      final first = httpAttrs(records.first);
      final second = httpAttrs(records.last);
      expect(first['client'], 'orders-api');
      expect(second['client'], 'orders-api');
      expect(first['operation_id'], isA<String>());
      expect((first['operation_id']! as String).isNotEmpty, isTrue);
      expect(second['operation_id'], isNot(first['operation_id']));
    });

    test('delegates close to the application-supplied client', () {
      final fake = FakeHttpClient((request) async => streamedResponse());
      final client = LoggingHttpClient(
        fake,
        logger: SilentLogger(),
        operationIdGenerator: () => 'op-close',
      );

      client.close();

      expect(fake.closeCalls, 1);
    });
  });
}

final class _UrlStreamedResponse extends http.StreamedResponse
    implements http.BaseResponseWithUrl {
  _UrlStreamedResponse(
    super.stream,
    super.statusCode, {
    required this.url,
    super.contentLength,
    super.request,
  });

  @override
  final Uri url;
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

final class _ThrowingTimeSource implements TimeSource {
  @override
  Duration monotonicNow() => throw StateError('time failed');

  @override
  ScheduledCallback schedule(Duration delay, void Function() callback) =>
      throw StateError('time failed');
}
