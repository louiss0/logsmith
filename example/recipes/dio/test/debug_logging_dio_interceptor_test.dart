import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith_recipe_dio/logsmith_recipe_dio.dart';
import 'package:test/test.dart';

import 'fake_dio.dart';

void main() {
  group('DebugLoggingDioInterceptor', () {
    test('previews redacted simple request and response maps', () async {
      final records = <Record>[];
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        await stream?.drain<void>();
        return jsonResponseBody({
          'user': 'bob',
          'Authorization': 'Bearer secret-auth',
          'cookie': 'session=secret-cookie',
          'nested': {
            'password': 'secret-password',
            'x-api-key': 'secret-api-key',
            'safe': 1,
          },
        });
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        DebugLoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-debug',
        ),
      );

      await dio.postUri(
        Uri.parse('https://api.example.com/items'),
        data: {
          'name': 'widget',
          'token': 'secret-token',
          'credentials': {'user': 'alice', 'passwd': 'secret-pass'},
          'set-cookie': 'secret-set-cookie',
        },
        options: Options(contentType: 'application/json'),
      );

      expect(records, hasLength(1));
      final attrs = httpAttrs(records.single);
      expect(nestedAttrs(attrs, 'request')['body_preview'], {
        'name': 'widget',
        'token': '<redacted>',
        'credentials': '<redacted>',
        'set-cookie': '<redacted>',
      });
      expect(nestedAttrs(attrs, 'response')['body_preview'], {
        'user': 'bob',
        'Authorization': '<redacted>',
        'cookie': '<redacted>',
        'nested': {
          'password': '<redacted>',
          'x-api-key': '<redacted>',
          'safe': 1,
        },
      });
      expect(attrs.toString(), isNot(contains('secret')));
      expect(attrs.toString(), isNot(contains('alice')));
    });

    test('bounds strings and binary previews', () async {
      final records = <Record>[];
      final longString = 'a' * 2000;
      final longBytes = Uint8List.fromList(
        List<int>.generate(2048, (index) => index % 256),
      );
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        await stream?.drain<void>();
        return jsonResponseBody({'text': longString});
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        DebugLoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-bounds',
        ),
      );

      await dio.postUri(
        Uri.parse('https://api.example.com/bounds'),
        data: longBytes,
        options: Options(contentType: 'application/octet-stream'),
      );

      final attrs = httpAttrs(records.single);
      final requestPreview =
          nestedAttrs(attrs, 'request')['body_preview']!
              as Map<String, Object?>;
      expect(requestPreview['type'], 'Uint8List');
      expect(requestPreview['length'], 2048);
      expect(requestPreview['truncated'], '<truncated>');
      expect(
        base64Decode(requestPreview['base64']! as String),
        hasLength(1024),
      );

      final responsePreview =
          nestedAttrs(attrs, 'response')['body_preview']!
              as Map<String, Object?>;
      final text = responsePreview['text']! as String;
      expect(text.length, 1024);
      expect(text, endsWith('<truncated>'));
    });

    test(
      'parses already materialized JSON strings and bytes for redaction',
      () async {
        final records = <Record>[];
        final adapter = FakeHttpClientAdapter((
          options,
          stream,
          cancelFuture,
        ) async {
          await stream?.drain<void>();
          return bytesResponseBody(
            utf8.encode('{"token":"secret-response-token","ok":true}'),
            headers: const {
              'content-type': ['application/json'],
            },
          );
        });
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          DebugLoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-json',
          ),
        );

        await dio.postUri(
          Uri.parse('https://api.example.com/json'),
          data: '{"password":"secret-request-password","user":"bob"}',
          options: Options(
            contentType: 'application/json',
            responseType: ResponseType.bytes,
          ),
        );

        final attrs = httpAttrs(records.single);
        expect(nestedAttrs(attrs, 'request')['body_preview'], {
          'password': '<redacted>',
          'user': 'bob',
        });
        expect(nestedAttrs(attrs, 'response')['body_preview'], {
          'token': '<redacted>',
          'ok': true,
        });
        expect(attrs.toString(), isNot(contains('secret')));
      },
    );

    test('previews form-urlencoded bytes as redacted maps', () async {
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
        DebugLoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-form-url',
        ),
      );

      await dio.postUri(
        Uri.parse('https://api.example.com/form'),
        data: Uint8List.fromList(
          utf8.encode('user=bob&access_token=secret-form-token'),
        ),
        options: Options(contentType: 'application/x-www-form-urlencoded'),
      );

      final attrs = httpAttrs(records.single);
      expect(nestedAttrs(attrs, 'request')['body_preview'], {
        'user': 'bob',
        'access_token': '<redacted>',
      });
      expect(attrs.toString(), isNot(contains('secret')));
    });

    test(
      'never previews FormData, request streams, or live response streams',
      () async {
        final records = <Record>[];
        final formData = FormData.fromMap({'field': 'secret-field'});
        final requestStream = TrackingStream<List<int>>(
          Stream.value(<int>[1, 2]),
        );
        final responseController = StreamController<Uint8List>();
        final responseStream = TrackingStream<Uint8List>(
          responseController.stream,
        );
        var call = 0;
        var operationCounter = 0;
        final adapter = FakeHttpClientAdapter((
          options,
          stream,
          cancelFuture,
        ) async {
          call++;
          if (call == 1) {
            await stream?.drain<void>();
            return jsonResponseBody({'ok': true});
          }
          if (call == 2) {
            await stream?.drain<void>();
            return jsonResponseBody({'ok': true});
          }
          return ResponseBody(
            responseStream,
            200,
            headers: {
              'content-type': ['text/plain'],
              'content-length': ['3'],
            },
          );
        });
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          DebugLoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-nonpreview-${++operationCounter}',
          ),
        );

        await dio.postUri(
          Uri.parse('https://api.example.com/form'),
          data: formData,
        );
        await dio.postUri(
          Uri.parse('https://api.example.com/stream'),
          data: requestStream,
        );
        final response = await dio.get<ResponseBody>(
          'https://api.example.com/response-stream',
          options: Options(responseType: ResponseType.stream),
        );

        expect(records, hasLength(3));
        for (final record in records) {
          expect(httpAttrs(record).toString(), isNot(contains('secret-field')));
        }
        final formRequest = nestedAttrs(httpAttrs(records[0]), 'request');
        expect(formRequest['body_type'], 'multipart');
        expect(formRequest.containsKey('body_preview'), isFalse);
        final streamRequest = nestedAttrs(httpAttrs(records[1]), 'request');
        expect(streamRequest['body_type'], 'stream');
        expect(streamRequest.containsKey('body_preview'), isFalse);
        final streamResponse = nestedAttrs(httpAttrs(records[2]), 'response');
        expect(streamResponse['body_type'], 'stream');
        expect(streamResponse.containsKey('body_preview'), isFalse);
        expect(requestStream.listenCalls, 1);
        expect(responseStream.listenCalls, 1);

        final dataFuture = response.data!.stream.toList();
        responseController.add(Uint8List.fromList(<int>[1, 2, 3]));
        await responseController.close();
        expect(await dataFuture, hasLength(1));
        expect(responseStream.listenCalls, 1);
      },
    );

    test('adds caller-sanitized error message previews only', () async {
      final records = <Record>[];
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'secret connection reason https://user:pass@host',
        );
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        DebugLoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-error-preview',
          errorMessageSanitizer: (error, stackTrace) => 'client failure',
        ),
      );

      await expectLater(
        dio.getUri(Uri.parse('https://api.example.com/items')),
        throwsA(isA<DioException>()),
      );

      final record = records.single;
      expect(record.level, Level.error);
      final attrs = httpAttrs(record);
      expect(attrs['outcome'], 'transport_error');
      expect(attrs['error'], {
        'type': 'connectionError',
        'category': 'transport',
        'message_preview': 'client failure',
      });
      expect(attrs.toString(), isNot(contains('secret')));
      expect(attrs.toString(), isNot(contains('user:pass')));
    });

    test('omits message previews without a sanitizer', () async {
      final records = <Record>[];
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        throw DioException.requestCancelled(
          requestOptions: options,
          reason: 'secret cancellation reason',
        );
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        DebugLoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-no-preview',
        ),
      );

      await expectLater(
        dio.getUri(Uri.parse('https://api.example.com/items')),
        throwsA(isA<DioException>()),
      );

      final attrs = httpAttrs(records.single);
      expect(attrs['error'], {
        'type': 'cancel',
        'category': 'cancelled',
        'cancellation_type': 'String',
      });
      expect(attrs.toString(), isNot(contains('message_preview')));
      expect(attrs.toString(), isNot(contains('secret')));
    });

    test('bounds sanitized previews and contains sanitizer failures', () async {
      final records = <Record>[];
      final errors = <Object>[];
      var mode = 0;
      final adapter = FakeHttpClientAdapter((
        options,
        stream,
        cancelFuture,
      ) async {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'secret',
        );
      });
      final dio = fakeDio(adapter);
      dio.interceptors.add(
        DebugLoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-sanitizer',
          errorMessageSanitizer: (error, stackTrace) {
            if (mode == 0) return 'b' * 2000;
            throw StateError('sanitizer failed');
          },
          onError: (error, stackTrace) => errors.add(error),
        ),
      );

      await expectLater(
        dio.getUri(Uri.parse('https://api.example.com/items')),
        throwsA(isA<DioException>()),
      );
      final bounded = httpAttrs(records.last)['error']! as Map<String, Object?>;
      final preview = bounded['message_preview']! as String;
      expect(preview.length, 1024);
      expect(preview, endsWith('<truncated>'));

      mode = 1;
      await expectLater(
        dio.getUri(Uri.parse('https://api.example.com/items')),
        throwsA(isA<DioException>()),
      );
      expect(records, hasLength(2));
      final attrs = httpAttrs(records.last);
      expect(attrs['outcome'], 'transport_error');
      expect(attrs['error'], {
        'type': 'connectionError',
        'category': 'transport',
      });
      expect(errors, hasLength(1));
      expect(errors.single, isA<StateError>());
      expect(attrs.toString(), isNot(contains('secret')));
    });

    test(
      'fails closed on preview encoding failure while keeping safe metadata',
      () async {
        final records = <Record>[];
        final errors = <Object>[];
        final adapter = FakeHttpClientAdapter(
          (options, stream, cancelFuture) async =>
              emptyResponseBody(statusCode: 204),
        );
        final dio = fakeDio(adapter);
        dio.transformer = _ThrowingResponseTransformer();
        dio.interceptors.add(
          DebugLoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-encode-fail',
            onError: (error, stackTrace) => errors.add(error),
          ),
        );

        final response = await dio.getUri(
          Uri.parse('https://api.example.com/items'),
        );

        expect(response.statusCode, 204);
        expect(records, hasLength(1));
        final record = records.single;
        expect(record.level, Level.info);
        final attrs = httpAttrs(record);
        expect(attrs['status'], 204);
        expect(attrs['outcome'], 'success');
        expect(nestedAttrs(attrs, 'response'), {
          'body_present': true,
          'body_type': 'list',
        });
        expect(attrs.toString(), isNot(contains('body_preview')));
        expect(errors, hasLength(1));
        expect(errors.single, isA<StateError>());
      },
    );

    test('filters before preview encoding work', () async {
      final records = <Record>[];
      final errors = <Object>[];
      final adapter = FakeHttpClientAdapter(
        (options, stream, cancelFuture) async =>
            emptyResponseBody(statusCode: 204),
      );
      final dio = fakeDio(adapter);
      dio.transformer = _ThrowingResponseTransformer();
      dio.interceptors.add(
        DebugLoggingDioInterceptor(
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-filter-preview',
          filter: (facts) => false,
          onError: (error, stackTrace) => errors.add(error),
        ),
      );

      final response = await dio.getUri(
        Uri.parse('https://api.example.com/items'),
      );

      expect(response.statusCode, 204);
      expect(records, isEmpty);
      expect(errors, isEmpty);
    });

    test(
      'normalizes explicit metadata and keeps cancellation reasons out',
      () async {
        final records = <Record>[];
        final adapter = FakeHttpClientAdapter((
          options,
          stream,
          cancelFuture,
        ) async {
          throw DioException.requestCancelled(
            requestOptions: options,
            reason: 'secret cancel',
          );
        });
        final dio = fakeDio(adapter);
        dio.interceptors.add(
          DebugLoggingDioInterceptor(
            logger: CallbackLogger(records.add),
            operationIdGenerator: () => 'op-cancel-debug',
            errorMessageSanitizer: (error, stackTrace) =>
                error.type == DioExceptionType.cancel
                ? 'cancelled by caller'
                : null,
          ),
        );

        final options = RequestOptions(
          path: '/items',
          baseUrl: 'https://api.example.com',
          extra: {
            dioHttpExtraKey: const DioHttpOperationControl(
              operationId: 'op-explicit',
              attempt: 3,
              attemptId: 'attempt-3',
              retryDelay: Duration(milliseconds: 250),
            ),
          },
        );
        await expectLater(dio.fetch(options), throwsA(isA<DioException>()));

        final attrs = httpAttrs(records.single);
        expect(attrs['operation_id'], 'op-explicit');
        expect(attrs['attempt'], 3);
        expect(attrs['attempt_id'], 'attempt-3');
        expect(attrs['retry'], {'attempt': 3, 'delay_ms': 250});
        expect(attrs['error'], {
          'type': 'cancel',
          'category': 'cancelled',
          'cancellation_type': 'String',
          'message_preview': 'cancelled by caller',
        });
        expect(attrs.toString(), isNot(contains('secret')));
      },
    );
  });
}

final class _ThrowingIterable extends Iterable<Object?> {
  @override
  Iterator<Object?> get iterator => throw StateError('preview failed');
}

final class _ThrowingResponseTransformer extends Transformer {
  @override
  Future<String> transformRequest(RequestOptions options) async => '';

  @override
  Future<dynamic> transformResponse(
    RequestOptions options,
    ResponseBody responseBody,
  ) async => _ThrowingIterable();
}
