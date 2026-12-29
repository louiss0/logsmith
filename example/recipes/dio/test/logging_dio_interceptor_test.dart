import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith_recipe_dio/logsmith_recipe_dio.dart';
import 'package:test/test.dart';

import 'fake_dio.dart';

void main() {
  group('LoggingDioInterceptor', () {
    test('emits one compact success summary and no start record', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        time.advance(const Duration(milliseconds: 12));
        return jsonResponseBody({'ok': true});
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-test-1',
          timeSource: time,
        ),
      );

      final response = await dio.getUri(
        Uri.parse(
          'https://user:secret@api.example.com:8443/v1/items?token=top-secret&page=2',
        ),
      );

      expect(response.data, {'ok': true});
      expect(records, hasLength(1));
      final record = records.single;
      expect(record.level, Level.info);
      expect(record.message, 'http request');
      expect(record.error, isNull);
      expect(record.stackTrace, isNull);
      expect(record.attrs.keys, ['http']);
      expect(httpAttrs(record), {
        'client': 'dio',
        'operation_id': 'op-test-1',
        'method': 'GET',
        'scheme': 'https',
        'host': 'api.example.com',
        'port': 8443,
        'path': '/v1/items',
        'query_keys': ['token', 'page'],
        'status': 200,
        'outcome': 'success',
        'duration_ms': 12,
        'request': {'body_present': false},
        'response': {
          'body_present': true,
          'body_type': 'map',
          'content_type': 'application/json',
          'content_length': 11,
        },
      });
      expect(httpAttrs(record).containsKey('headers_ms'), isFalse);
      expect(httpAttrs(record).containsKey('body_ms'), isFalse);
      expect(record.attrs.toString(), isNot(contains('secret')));
      expect(record.attrs.toString(), isNot(contains('top-secret')));
    });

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
        final adapter = FakeHttpClientAdapter(
          (options, stream, cancelFuture) async =>
              emptyResponseBody(statusCode: entry.key),
        );
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-${entry.key}',
          ),
        );

        final response = await dio.getUri(
          Uri.parse('https://api.example.com/status'),
          options: Options(validateStatus: (_) => true),
        );

        expect(response.statusCode, entry.key);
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

    test(
      'classifies badResponse status-first from error hook evidence',
      () async {
        for (final entry in const <int, (String, Level)>{
          404: ('client_status', Level.warning),
          500: ('server_status', Level.error),
        }.entries) {
          final records = <Record>[];
          final adapter = FakeHttpClientAdapter(
            (options, stream, cancelFuture) async =>
                jsonResponseBody({'error': 'nope'}, statusCode: entry.key),
          );
          final dio = fakeDio(adapter);
          dio.interceptors.add(
            LoggingDioInterceptor(
              logger: CallbackLogger(records.add),
              operationIdGenerator: () => 'op-bad-${entry.key}',
            ),
          );

          await expectLater(
            dio.getUri(Uri.parse('https://api.example.com/items')),
            throwsA(isA<DioException>()),
          );

          expect(records, hasLength(1));
          final record = records.single;
          expect(record.level, entry.value.$2);
          final attrs = httpAttrs(record);
          expect(attrs['status'], entry.key);
          expect(attrs['outcome'], entry.value.$1);
          expect(attrs['error'], {'type': 'badResponse', 'category': 'status'});
          expect(nestedAttrs(attrs, 'response'), {
            'body_present': true,
            'body_type': 'map',
            'content_type': 'application/json',
            'content_length': 16,
          });
        }
      },
    );

    test(
      'accepts 4xx via custom validateStatus as client_status without error',
      () async {
        final records = <Record>[];
        final adapter = FakeHttpClientAdapter(
          (options, stream, cancelFuture) async =>
              jsonResponseBody({'error': 'missing'}, statusCode: 404),
        );
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-validated-404',
          ),
        );

        final response = await dio.getUri(
          Uri.parse('https://api.example.com/missing'),
          options: Options(validateStatus: (status) => status == 404),
        );

        expect(response.statusCode, 404);
        expect(records, hasLength(1));
        final record = records.single;
        expect(record.level, Level.warning);
        final attrs = httpAttrs(record);
        expect(attrs['status'], 404);
        expect(attrs['outcome'], 'client_status');
        expect(attrs.containsKey('error'), isFalse);
      },
    );

    test('maps typed Dio timeout types without parsing messages', () async {
      const cases = <DioExceptionType, String>{
        DioExceptionType.connectionTimeout: 'connection_timeout',
        DioExceptionType.sendTimeout: 'send_timeout',
        DioExceptionType.receiveTimeout: 'receive_timeout',
        DioExceptionType.transformTimeout: 'transform_timeout',
      };

      for (final entry in cases.entries) {
        final records = <Record>[];
        final adapter = FakeHttpClientAdapter((
          options,
          stream,
          cancelFuture,
        ) async {
          throw DioException(
            requestOptions: options,
            type: entry.key,
            message: 'secret timeout message https://user:pass@host',
          );
        });
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-${entry.key.name}',
          ),
        );

        await expectLater(
          dio.getUri(Uri.parse('https://api.example.com/slow')),
          throwsA(isA<DioException>()),
        );

        expect(records, hasLength(1));
        final record = records.single;
        expect(record.level, Level.error);
        final attrs = httpAttrs(record);
        expect(attrs['outcome'], 'timeout');
        expect(attrs['error'], {
          'type': entry.key.name,
          'category': 'timeout',
          'timeout_type': entry.value,
        });
        expect(attrs.toString(), isNot(contains('secret')));
        expect(attrs.containsKey('headers_ms'), isFalse);
        expect(attrs.containsKey('body_ms'), isFalse);
      }
    });

    test('never infers timeout or cancellation from exception text', () async {
      final records = <Record>[];
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.unknown,
          error: Exception('timeout cancelled deadline exceeded'),
          message: 'timeout cancelled deadline exceeded by user',
        );
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-text',
        ),
      );

      await expectLater(
        dio.getUri(Uri.parse('https://api.example.com/items')),
        throwsA(isA<DioException>()),
      );

      final attrs = httpAttrs(records.single);
      expect(attrs['outcome'], 'unknown');
      expect(attrs['error'], {'type': 'unknown', 'category': 'unknown'});
      expect(attrs.toString(), isNot(contains('timeout cancelled')));
    });

    test('explicit timeout metadata overrides typed cancel evidence', () async {
      final records = <Record>[];
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        throw DioException.requestCancelled(
          requestOptions: options,
          reason: 'secret reason',
        );
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-meta-timeout',
        ),
      );

      final options = RequestOptions(
        path: '/slow',
        baseUrl: 'https://api.example.com',
        extra: {
          dioHttpExtraKey: const DioHttpOperationControl(
            timeoutType: 'request',
          ),
        },
      );
      await expectLater(dio.fetch(options), throwsA(isA<DioException>()));

      final attrs = httpAttrs(records.single);
      expect(attrs['outcome'], 'timeout');
      expect(attrs['error'], {
        'type': 'cancel',
        'category': 'timeout',
        'timeout_type': 'request',
      });
      expect(records.single.level, Level.error);
      expect(attrs.toString(), isNot(contains('secret reason')));
    });

    test(
      'status-first classification wins over explicit timeout metadata',
      () async {
        final records = <Record>[];
        final adapter = FakeHttpClientAdapter(
          (options, stream, cancelFuture) async =>
              jsonResponseBody({'error': 'down'}, statusCode: 503),
        );
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-status-first',
          ),
        );

        final options = RequestOptions(
          path: '/down',
          baseUrl: 'https://api.example.com',
          extra: {
            dioHttpExtraKey: const DioHttpOperationControl(
              timeoutType: 'request',
            ),
          },
        );
        await expectLater(dio.fetch(options), throwsA(isA<DioException>()));

        final attrs = httpAttrs(records.single);
        expect(attrs['status'], 503);
        expect(attrs['outcome'], 'server_status');
        expect(attrs['error'], {'type': 'badResponse', 'category': 'status'});
        expect((attrs['error']! as Map).containsKey('timeout_type'), isFalse);
      },
    );

    test('classifies transport, certificate, and unknown failures', () async {
      const cases = <DioExceptionType, (String, String)>{
        DioExceptionType.connectionError: ('transport_error', 'transport'),
        DioExceptionType.badCertificate: ('transport_error', 'transport'),
        DioExceptionType.unknown: ('unknown', 'unknown'),
      };

      for (final entry in cases.entries) {
        final records = <Record>[];
        final adapter = FakeHttpClientAdapter((
          options,
          stream,
          cancelFuture,
        ) async {
          throw DioException(
            requestOptions: options,
            type: entry.key,
            error: StateError('secret cause'),
            message: 'secret transport message',
          );
        });
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-${entry.key.name}',
          ),
        );

        await expectLater(
          dio.getUri(Uri.parse('https://api.example.com/items')),
          throwsA(isA<DioException>()),
        );

        final record = records.single;
        expect(record.level, Level.error);
        final attrs = httpAttrs(record);
        expect(attrs['outcome'], entry.value.$1);
        expect(attrs['error'], {
          'type': entry.key.name,
          'category': entry.value.$2,
        });
        expect(attrs.toString(), isNot(contains('secret')));
      }
    });

    test(
      'classifies typed cancellation and records reason type only',
      () async {
        const cases = <Object?, String>{
          null: 'cancel_token',
          'secret cancellation reason': 'String',
          _CancelReason('secret cancellation reason'): '_CancelReason',
        };

        for (final entry in cases.entries) {
          final records = <Record>[];
          final adapter = FakeHttpClientAdapter((
            options,
            stream,
            cancelFuture,
          ) async {
            throw DioException.requestCancelled(
              requestOptions: options,
              reason: entry.key,
            );
          });
          final dio = fakeDio(adapter);
          dio.interceptors.add(
            LoggingDioInterceptor(
              logger: CallbackLogger(records.add),
              operationIdGenerator: () => 'op-cancel-${entry.value}',
            ),
          );

          await expectLater(
            dio.getUri(Uri.parse('https://api.example.com/items')),
            throwsA(isA<DioException>()),
          );

          final record = records.single;
          expect(record.level, Level.warning);
          final attrs = httpAttrs(record);
          expect(attrs['outcome'], 'cancelled');
          expect(attrs['error'], {
            'type': 'cancel',
            'category': 'cancelled',
            'cancellation_type': entry.value,
          });
          expect(attrs.toString(), isNot(contains('secret')));
        }
      },
    );

    test(
      'explicit cancellation metadata overrides transport evidence',
      () async {
        final records = <Record>[];
        final adapter = FakeHttpClientAdapter((
          options,
          stream,
          cancelFuture,
        ) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
            message: 'socket closed',
          );
        });
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-meta-cancel',
          ),
        );

        final options = RequestOptions(
          path: '/items',
          baseUrl: 'https://api.example.com',
          extra: {
            dioHttpExtraKey: const DioHttpOperationControl(
              cancellationType: 'user',
            ),
          },
        );
        await expectLater(dio.fetch(options), throwsA(isA<DioException>()));

        final attrs = httpAttrs(records.single);
        expect(attrs['outcome'], 'cancelled');
        expect(attrs['error'], {
          'type': 'connectionError',
          'category': 'cancelled',
          'cancellation_type': 'user',
        });
        expect(records.single.level, Level.warning);
      },
    );

    test('measures duration from passive onRequest to terminal hook', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        time.advance(const Duration(milliseconds: 7));
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          message: 'socket closed',
        );
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-duration',
          timeSource: time,
        ),
      );

      await expectLater(
        dio.getUri(Uri.parse('https://api.example.com/items')),
        throwsA(isA<DioException>()),
      );

      final attrs = httpAttrs(records.single);
      expect(attrs['duration_ms'], 7);
      expect(attrs.containsKey('headers_ms'), isFalse);
      expect(attrs.containsKey('body_ms'), isFalse);
    });

    test('records request body metadata without previews', () async {
      final records = <Record>[];
      final formData = FormData.fromMap({'field': 'value'});
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        await stream?.drain<void>();
        return jsonResponseBody({'ok': true});
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-body',
        ),
      );

      await dio.postUri(
        Uri.parse('https://api.example.com/upload'),
        data: formData,
      );

      final attrs = httpAttrs(records.single);
      expect(nestedAttrs(attrs, 'request'), {
        'body_present': true,
        'body_type': 'multipart',
        'content_type': 'multipart/form-data',
        'content_length': formData.length,
      });
      expect(attrs.toString(), isNot(contains('field')));
      expect(attrs.toString(), isNot(contains('body_preview')));
    });

    test(
      'records declared request content metadata and simple body types',
      () async {
        final records = <Record>[];
        final adapter = FakeHttpClientAdapter((
          options,
          stream,
          cancelFuture,
        ) async {
          await stream?.drain<void>();
          return emptyResponseBody(statusCode: 204);
        });
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-req-meta',
          ),
        );

        await dio.postUri(
          Uri.parse('https://api.example.com/items'),
          data: Uint8List.fromList(<int>[1, 2, 3, 4]),
          options: Options(
            contentType: 'application/octet-stream',
            headers: {'content-length': '4'},
          ),
        );

        final attrs = httpAttrs(records.single);
        expect(nestedAttrs(attrs, 'request'), {
          'body_present': true,
          'body_type': 'bytes',
          'content_type': 'application/octet-stream',
          'content_length': 4,
        });
        expect(nestedAttrs(attrs, 'response'), {'body_present': false});
      },
    );

    test('never reads a request body stream', () async {
      final records = <Record>[];
      final tracked = TrackingStream<List<int>>(Stream.value(<int>[1, 2, 3]));
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        await stream?.drain<void>();
        return emptyResponseBody(statusCode: 204);
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-req-stream',
        ),
      );

      await dio.postUri(
        Uri.parse('https://api.example.com/stream'),
        data: tracked,
      );

      expect(tracked.listenCalls, 1);
      final attrs = httpAttrs(records.single);
      expect(nestedAttrs(attrs, 'request'), {
        'body_present': true,
        'body_type': 'stream',
      });
      expect(attrs.toString(), isNot(contains('body_preview')));
    });

    test('never consumes a streamed response body', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final controller = StreamController<Uint8List>();
      final tracked = TrackingStream<Uint8List>(controller.stream);
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        time.advance(const Duration(milliseconds: 5));
        return ResponseBody(
          tracked,
          200,
          headers: {
            'content-type': ['text/plain'],
            'content-length': ['3'],
          },
        );
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-resp-stream',
          timeSource: time,
        ),
      );

      final response = await dio.get<ResponseBody>(
        'https://api.example.com/stream',
        options: Options(responseType: ResponseType.stream),
      );

      // Dio's own response stream handler listens once; the recipe adds no
      // listener of its own.
      expect(tracked.listenCalls, 1);
      expect(records, hasLength(1));
      final attrs = httpAttrs(records.single);
      expect(attrs['duration_ms'], 5);
      expect(nestedAttrs(attrs, 'response'), {
        'body_present': true,
        'body_type': 'stream',
        'content_type': 'text/plain',
        'content_length': 3,
      });

      time.advance(const Duration(milliseconds: 100));
      final dataFuture = response.data!.stream.toList();
      controller.add(Uint8List.fromList(<int>[1, 2, 3]));
      await controller.close();
      expect(await dataFuture, hasLength(1));
      expect(tracked.listenCalls, 1);
      expect(records, hasLength(1));
      expect(httpAttrs(records.single)['duration_ms'], 5);
    });

    test('records redirect count and sanitized final URL parts', () async {
      final records = <Record>[];
      final adapter = FakeHttpClientAdapter(
        (options, stream, cancelFuture) async => jsonResponseBody(
          {'ok': true},
          isRedirect: true,
          redirects: [
            RedirectRecord(
              302,
              'GET',
              Uri.parse(
                'https://user:secret@final.example.com:9443/done?code=top-secret&page=2',
              ),
            ),
          ],
        ),
      );
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-redirect',
        ),
      );

      await dio.getUri(
        Uri.parse('https://api.example.com/start?token=top-secret'),
      );

      final attrs = httpAttrs(records.single);
      expect(attrs['scheme'], 'https');
      expect(attrs['host'], 'api.example.com');
      expect(attrs['query_keys'], ['token']);
      expect(attrs['redirect'], {
        'count': 1,
        'final_scheme': 'https',
        'final_host': 'final.example.com',
        'final_port': 9443,
        'final_path': '/done',
        'final_query_keys': ['code', 'page'],
      });
      expect(attrs.toString(), isNot(contains('top-secret')));
      expect(attrs.toString(), isNot(contains('secret')));
    });

    test('omits redirect metadata when no redirects were observed', () async {
      final records = <Record>[];
      final adapter = FakeHttpClientAdapter(
        (options, stream, cancelFuture) async => jsonResponseBody({'ok': true}),
      );
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-no-redirect',
        ),
      );

      await dio.getUri(Uri.parse('https://api.example.com/items'));
      expect(httpAttrs(records.single).containsKey('redirect'), isFalse);
    });

    test(
      'generates opaque default IDs and uses the configured client label',
      () async {
        final records = <Record>[];
        final adapter = FakeHttpClientAdapter(
          (options, stream, cancelFuture) async =>
              emptyResponseBody(statusCode: 204),
        );
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            clientName: 'orders-api',
          ),
        );

        await dio.getUri(Uri.parse('https://api.example.com/first'));
        await dio.getUri(Uri.parse('https://api.example.com/second'));

        expect(records, hasLength(2));
        final first = httpAttrs(records[0]);
        final second = httpAttrs(records[1]);
        expect(first['client'], 'orders-api');
        final firstId = first['operation_id']! as String;
        final secondId = second['operation_id']! as String;
        expect(firstId, isNotEmpty);
        expect(secondId, isNotEmpty);
        expect(firstId, isNot(secondId));
      },
    );

    test('uses injectable operation IDs and caller IDs win', () async {
      final records = <Record>[];
      final adapter = FakeHttpClientAdapter(
        (options, stream, cancelFuture) async =>
            emptyResponseBody(statusCode: 204),
      );
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-generated',
        ),
      );

      await dio.getUri(Uri.parse('https://api.example.com/first'));
      expect(httpAttrs(records.single)['operation_id'], 'op-generated');

      final options = RequestOptions(
        path: '/second',
        baseUrl: 'https://api.example.com',
        extra: {
          dioHttpExtraKey: const DioHttpOperationControl(
            operationId: 'caller-op',
          ),
        },
      );
      await dio.fetch(options);
      expect(httpAttrs(records.last)['operation_id'], 'caller-op');
    });

    test('propagates control state through copied options', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      RequestOptions? capturedCopy;
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        time.advance(const Duration(milliseconds: 9));
        return emptyResponseBody(statusCode: 204);
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-copied',
          timeSource: time,
        ),
      );
      dio.interceptors.add(
        RecordingInterceptor(
          onRequestAction: (options, handler) {
            final copy = options.copyWith();
            capturedCopy = copy;
            handler.next(copy);
          },
        ),
      );

      await dio.getUri(Uri.parse('https://api.example.com/copied'));

      expect(capturedCopy, isNotNull);
      final control =
          capturedCopy!.extra[dioHttpExtraKey] as DioHttpOperationControl;
      expect(control.operationId, 'op-copied');
      expect(control.startedAt, Duration.zero);
      final attrs = httpAttrs(records.single);
      expect(attrs['operation_id'], 'op-copied');
      expect(attrs['duration_ms'], 9);
    });

    test('reusing options shares control state', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        time.advance(const Duration(milliseconds: 5));
        return emptyResponseBody(statusCode: 204);
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-reused',
          timeSource: time,
        ),
      );

      final options = RequestOptions(
        path: '/reused',
        baseUrl: 'https://api.example.com',
      );
      await dio.fetch(options);
      time.advance(const Duration(milliseconds: 10));
      await dio.fetch(options);

      expect(records, hasLength(2));
      expect(records.map((record) => httpAttrs(record)['operation_id']), [
        'op-reused',
        'op-reused',
      ]);
      expect(records.map((record) => httpAttrs(record)['duration_ms']), [
        5,
        20,
      ]);
    });

    test(
      'includes explicit attempt and retry metadata only when supplied',
      () async {
        final records = <Record>[];
        final adapter = FakeHttpClientAdapter(
          (options, stream, cancelFuture) async =>
              emptyResponseBody(statusCode: 204),
        );
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-generated',
          ),
        );

        final options = RequestOptions(
          path: '/retry',
          baseUrl: 'https://api.example.com',
          extra: {
            dioHttpExtraKey: DioHttpOperationControl.fromMetadata(
              const HttpOperationMetadata(
                operationId: 'op-explicit',
                attemptId: 'attempt-2',
                attempt: 2,
                retryDelay: Duration(milliseconds: 500),
              ),
            ),
          },
        );
        await dio.fetch(options);

        final attrs = httpAttrs(records.single);
        expect(attrs['operation_id'], 'op-explicit');
        expect(attrs['attempt_id'], 'attempt-2');
        expect(attrs['attempt'], 2);
        expect(attrs['retry'], {'attempt': 2, 'delay_ms': 500});
      },
    );

    test(
      'never fabricates attempts when a retry interceptor retries',
      () async {
        final records = <Record>[];
        var adapterCalls = 0;
        final adapter = FakeHttpClientAdapter((
          options,
          stream,
          cancelFuture,
        ) async {
          adapterCalls++;
          return jsonResponseBody({
            'attempt': adapterCalls,
          }, statusCode: adapterCalls == 1 ? 503 : 200);
        });
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-retry-generated',
          ),
        );
        final retry = _RetryOnceInterceptor(dio);
        dio.interceptors.add(retry);

        final response = await dio.getUri(
          Uri.parse('https://api.example.com/retry'),
        );

        expect(response.statusCode, 200);
        expect(adapterCalls, 2);
        expect(retry.retryCount, 1);
        expect(records, hasLength(2));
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
        expect(records.map((record) => httpAttrs(record)['operation_id']), [
          'op-retry-generated',
          'op-retry-generated',
        ]);
      },
    );

    test(
      'includes explicit retry metadata when a retry interceptor supplies it',
      () async {
        final records = <Record>[];
        var adapterCalls = 0;
        final adapter = FakeHttpClientAdapter((
          options,
          stream,
          cancelFuture,
        ) async {
          adapterCalls++;
          return jsonResponseBody({
            'attempt': adapterCalls,
          }, statusCode: adapterCalls == 1 ? 503 : 200);
        });
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-retry-explicit',
          ),
        );
        dio.interceptors.add(
          _RetryOnceInterceptor(dio, supplyAttemptMetadata: true),
        );

        final response = await dio.getUri(
          Uri.parse('https://api.example.com/retry'),
        );

        expect(response.statusCode, 200);
        expect(records, hasLength(2));
        final second = httpAttrs(records.last);
        expect(second['operation_id'], 'op-retry-explicit');
        expect(second['attempt'], 2);
        expect(second['attempt_id'], 'attempt-2');
        expect(second['retry'], {'attempt': 2, 'delay_ms': 500});
        final first = httpAttrs(records.first);
        expect(first.containsKey('attempt'), isFalse);
        expect(first.containsKey('retry'), isFalse);
      },
    );

    test('canonical ordering observes mutation interceptors and pre-recovery errors', () async {
      final records = <Record>[];
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        throw DioException.badResponse(
          statusCode: 503,
          requestOptions: options,
          response: Response(
            requestOptions: options,
            statusCode: 503,
            data: 'unavailable',
          ),
        );
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        RecordingInterceptor(
          onRequestAction: (options, handler) {
            options.path = '/v2/items';
            options.headers['x-auth'] = 'secret-auth';
            handler.next(options);
          },
        ),
      );
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-order',
        ),
      );
      dio.interceptors.add(_RecoveryInterceptor());

      final response = await dio.getUri(
        Uri.parse('https://api.example.com/start'),
      );

      expect(response.statusCode, 200);
      expect(response.data, 'recovered');
      expect(records, hasLength(1));
      final attrs = httpAttrs(records.single);
      expect(attrs['path'], '/v2/items');
      expect(attrs['status'], 503);
      expect(attrs['outcome'], 'server_status');
      expect(attrs['error'], {'type': 'badResponse', 'category': 'status'});
      expect(attrs.toString(), isNot(contains('secret-auth')));
    });

    test('keeps concurrent operations independent', () async {
      final records = <Record>[];
      final time = ManualTimeSource();
      final first = Completer<ResponseBody>();
      final second = Completer<ResponseBody>();
      final adapter = FakeHttpClientAdapter((options, stream, cancelFuture) {
        return options.uri.path == '/first' ? first.future : second.future;
      });
      var counter = 0;
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-${++counter}',
          timeSource: time,
        ),
      );

      final firstFuture = dio.getUri(
        Uri.parse('https://api.example.com/first'),
      );
      final secondFuture = dio.getUri(
        Uri.parse('https://api.example.com/second'),
      );
      while (adapter.fetchCalls < 2) {
        await Future<void>.delayed(Duration.zero);
      }

      time.advance(const Duration(milliseconds: 10));
      first.complete(jsonResponseBody({'which': 'first'}));
      await firstFuture;

      time.advance(const Duration(milliseconds: 20));
      second.complete(jsonResponseBody({'which': 'second'}));
      await secondFuture;

      expect(records, hasLength(2));
      final byPath = {
        for (final record in records)
          httpAttrs(record)['path']: httpAttrs(record),
      };
      expect(byPath['/first']!['operation_id'], 'op-1');
      expect(byPath['/first']!['duration_ms'], 10);
      expect(byPath['/second']!['operation_id'], 'op-2');
      expect(byPath['/second']!['duration_ms'], 30);
    });

    test('cancellation before request creation produces no record', () async {
      final records = <Record>[];
      final adapter = FakeHttpClientAdapter(
        (options, stream, cancelFuture) async =>
            emptyResponseBody(statusCode: 204),
      );
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-precancel',
        ),
      );
      final token = CancelToken()..cancel('secret pre-cancel reason');

      await expectLater(
        dio.getUri(
          Uri.parse('https://api.example.com/cancelled'),
          cancelToken: token,
        ),
        throwsA(
          isA<DioException>().having(
            (error) => error.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );

      expect(adapter.fetchCalls, 0);
      expect(records, isEmpty);
    });

    test('cancellation after pipeline start reaches the error hook', () async {
      final records = <Record>[];
      final started = Completer<void>();
      final adapterResult = Completer<ResponseBody>();
      final adapter = FakeHttpClientAdapter((options, stream, cancelFuture) {
        started.complete();
        return adapterResult.future;
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-cancel-live',
        ),
      );
      final token = CancelToken();
      final future = dio.getUri(
        Uri.parse('https://api.example.com/cancel'),
        cancelToken: token,
      );
      await started.future;
      token.cancel(_CancelReason('secret live cancel reason'));

      await expectLater(
        future,
        throwsA(
          isA<DioException>().having(
            (error) => error.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );
      adapterResult.complete(emptyResponseBody(statusCode: 204));

      expect(records, hasLength(1));
      final record = records.single;
      expect(record.level, Level.warning);
      final attrs = httpAttrs(record);
      expect(attrs['outcome'], 'cancelled');
      expect(attrs['error'], {
        'type': 'cancel',
        'category': 'cancelled',
        'cancellation_type': '_CancelReason',
      });
      expect(attrs.toString(), isNot(contains('secret')));
    });

    test(
      'filtering defaults allow-all and false suppresses the record',
      () async {
        final records = <Record>[];
        final adapter = FakeHttpClientAdapter(
          (options, stream, cancelFuture) async =>
              emptyResponseBody(statusCode: 204),
        );
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-filter',
            filter: (facts) => facts.uri.path == '/keep',
          ),
        );

        await dio.getUri(Uri.parse('https://api.example.com/keep'));
        await dio.getUri(Uri.parse('https://api.example.com/drop'));

        expect(records, hasLength(1));
        expect(httpAttrs(records.single)['path'], '/keep');
      },
    );

    test('filtering failure suppresses the record and is contained', () async {
      final records = <Record>[];
      final errors = <Object>[];
      final adapter = FakeHttpClientAdapter(
        (options, stream, cancelFuture) async =>
            emptyResponseBody(statusCode: 204),
      );
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-filter-fail',
          filter: (facts) => throw StateError('filter failed'),
          onError: (error, stackTrace) => errors.add(error),
        ),
      );

      final response = await dio.getUri(
        Uri.parse('https://api.example.com/items'),
      );

      expect(response.statusCode, 204);
      expect(records, isEmpty);
      expect(errors, hasLength(1));
      expect(errors.single, isA<StateError>());
    });

    test('filtering sees cheap terminal facts before serialization', () async {
      final records = <Record>[];
      HttpLogFacts? seen;
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.receiveTimeout,
          message: 'secret timeout',
        );
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-facts',
          filter: (facts) {
            seen = facts;
            return true;
          },
        ),
      );

      await expectLater(
        dio.getUri(Uri.parse('https://api.example.com/items?token=secret')),
        throwsA(isA<DioException>()),
      );

      expect(seen, isNotNull);
      expect(seen!.client, 'dio');
      expect(seen!.method, 'GET');
      expect(seen!.uri.queryParameters['token'], 'secret');
      expect(seen!.operationId, 'op-facts');
      expect(seen!.outcome, HttpOutcome.timeout);
      expect(seen!.status, isNull);
      expect(seen!.errorType, 'receiveTimeout');
      expect(seen!.errorCategory, HttpErrorCategory.timeout);
      expect(seen!.timeoutType, 'receive_timeout');
      expect(seen!.headersDuration, isNull);
      expect(seen!.bodyDuration, isNull);
      expect(records, hasLength(1));
    });

    test(
      'contains logger destination failures and continues exactly once',
      () async {
        final errors = <Object>[];
        final adapter = FakeHttpClientAdapter(
          (options, stream, cancelFuture) async =>
              emptyResponseBody(statusCode: 204),
        );
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: _ThrowingLogger(),
            operationIdGenerator: () => 'op-sink',
            onError: (error, stackTrace) => errors.add(error),
          ),
        );
        final after = RecordingInterceptor();
        dio.interceptors.add(after);

        final response = await dio.getUri(
          Uri.parse('https://api.example.com/items'),
        );

        expect(response.statusCode, 204);
        expect(errors, hasLength(1));
        expect(errors.single, isA<StateError>());
        expect(after.events, ['request', 'response']);
      },
    );

    test(
      'contains ID generator and time source failures with safe metadata',
      () async {
        final records = <Record>[];
        final errors = <Object>[];
        final adapter = FakeHttpClientAdapter(
          (options, stream, cancelFuture) async =>
              emptyResponseBody(statusCode: 204),
        );
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => throw StateError('id failed'),
            timeSource: _ThrowingTimeSource(),
            onError: (error, stackTrace) => errors.add(error),
          ),
        );

        final response = await dio.getUri(
          Uri.parse('https://api.example.com/items'),
        );

        expect(response.statusCode, 204);
        expect(records, hasLength(1));
        final attrs = httpAttrs(records.single);
        expect(attrs['outcome'], 'success');
        expect(attrs['status'], 204);
        expect(attrs.containsKey('operation_id'), isFalse);
        expect(attrs.containsKey('duration_ms'), isFalse);
        expect(errors, hasLength(2));
      },
    );

    test('contains error reporter failures', () async {
      final adapter = FakeHttpClientAdapter(
        (options, stream, cancelFuture) async =>
            emptyResponseBody(statusCode: 204),
      );
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: _ThrowingLogger(),
          operationIdGenerator: () => 'op-reporter',
          onError: (error, stackTrace) => throw StateError('reporter failed'),
        ),
      );

      final response = await dio.getUri(
        Uri.parse('https://api.example.com/items'),
      );
      expect(response.statusCode, 204);
    });

    test(
      'contains unmodifiable extra maps and still emits safe metadata',
      () async {
        final records = <Record>[];
        final errors = <Object>[];
        final adapter = FakeHttpClientAdapter(
          (options, stream, cancelFuture) async =>
              emptyResponseBody(statusCode: 204),
        );
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-extra',
            onError: (error, stackTrace) => errors.add(error),
          ),
        );
        final options = RequestOptions(
          path: '/locked',
          baseUrl: 'https://api.example.com',
          extra: Map<String, dynamic>.unmodifiable(<String, dynamic>{}),
        );

        final response = await dio.fetch(options);

        expect(response.statusCode, 204);
        expect(records, hasLength(1));
        final attrs = httpAttrs(records.single);
        expect(attrs['path'], '/locked');
        expect(attrs['outcome'], 'success');
        expect(attrs.containsKey('operation_id'), isFalse);
        expect(errors, isNotEmpty);
      },
    );

    test('never alters traffic besides reserved extra state', () async {
      final records = <Record>[];
      final payload = <String, Object?>{'name': 'widget'};
      final sendProgress = (int count, int total) {};
      final receiveProgress = (int count, int total) {};
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        await stream?.drain<void>();
        return jsonResponseBody({'ok': true});
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-traffic',
        ),
      );

      final options = RequestOptions(
        path: '/items',
        baseUrl: 'https://api.example.com',
        method: 'POST',
        data: payload,
        onSendProgress: sendProgress,
        onReceiveProgress: receiveProgress,
        extra: {'tenant': 'acme', 'trace': 'secret-trace'},
      );
      await dio.fetch(options);

      final seen = adapter.requests.single;
      expect(identical(seen, options), isTrue);
      expect(identical(seen.data, payload), isTrue);
      expect(seen.method, 'POST');
      expect(seen.path, '/items');
      expect(seen.extra['tenant'], 'acme');
      expect(seen.extra['trace'], 'secret-trace');
      expect(seen.extra[dioHttpExtraKey], isA<DioHttpOperationControl>());
      expect(seen.onSendProgress, sendProgress);
      expect(seen.onReceiveProgress, receiveProgress);
      final attrs = httpAttrs(records.single);
      expect(attrs.containsKey('extra'), isFalse);
      expect(attrs.toString(), isNot(contains('acme')));
      expect(attrs.toString(), isNot(contains('secret-trace')));
    });

    test('does not replace progress callbacks', () async {
      final records = <Record>[];
      final sendProgress = (int count, int total) {};
      final receiveProgress = (int count, int total) {};
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        await stream?.drain<void>();
        return jsonResponseBody({'ok': true});
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        LoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-cb',
        ),
      );

      await dio.postUri(
        Uri.parse('https://api.example.com/items'),
        data: {'name': 'widget'},
        onSendProgress: sendProgress,
        onReceiveProgress: receiveProgress,
      );

      final seen = adapter.requests.single;
      expect(seen.onSendProgress, sendProgress);
      expect(seen.onReceiveProgress, receiveProgress);
      expect(httpAttrs(records.single).toString(), isNot(contains('progress')));
    });

    test(
      'passes original error and response objects onward exactly once',
      () async {
        final records = <Record>[];
        late DioException thrownError;
        final adapter = FakeHttpClientAdapter((
          options,
          stream,
          cancelFuture,
        ) async {
          thrownError = DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
            message: 'socket closed',
          );
          throw thrownError;
        });
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          LoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-original',
          ),
        );
        final after = RecordingInterceptor();
        dio.interceptors.add(after);

        Object? caught;
        try {
          await dio.getUri(Uri.parse('https://api.example.com/items'));
        } on DioException catch (error) {
          caught = error;
        }
        expect(identical(caught, thrownError), isTrue);
        expect(after.events, ['request', 'error']);
        expect(records, hasLength(1));
        expect(httpAttrs(records.single)['operation_id'], 'op-original');
      },
    );
  });
}

final class _CancelReason {
  const _CancelReason(this.message);

  final String message;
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
    throw StateError('sink down');
  }

  @override
  Logger withAttrs(Map<String, Object?> attrs) => this;
}

final class _ThrowingTimeSource implements TimeSource {
  @override
  Duration monotonicNow() => throw StateError('clock down');

  @override
  ScheduledCallback schedule(Duration delay, void Function() callback) =>
      throw StateError('clock down');
}

final class _RetryOnceInterceptor extends Interceptor {
  _RetryOnceInterceptor(this.dio, {this.supplyAttemptMetadata = false});

  final Dio dio;
  final bool supplyAttemptMetadata;
  int retryCount = 0;

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (retryCount == 0 && err.response?.statusCode == 503) {
      retryCount++;
      final options = err.requestOptions;
      if (supplyAttemptMetadata) {
        final previous =
            options.extra[dioHttpExtraKey] as DioHttpOperationControl?;
        options.extra[dioHttpExtraKey] = DioHttpOperationControl(
          operationId: previous?.operationId,
          attempt: 2,
          attemptId: 'attempt-2',
          retryDelay: const Duration(milliseconds: 500),
        );
      }
      dio
          .fetch<dynamic>(options)
          .then(
            (response) => handler.resolve(response),
            onError: (Object error, StackTrace stackTrace) => handler.next(err),
          );
      return;
    }
    handler.next(err);
  }
}

final class _RecoveryInterceptor extends Interceptor {
  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    handler.resolve(
      Response<dynamic>(
        requestOptions: err.requestOptions,
        statusCode: 200,
        data: 'recovered',
      ),
    );
  }
}
