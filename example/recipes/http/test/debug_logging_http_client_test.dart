import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith_recipe_http/logsmith_recipe_http.dart';
import 'package:test/test.dart';

import 'fake_http.dart';

void main() {
  group('DebugLoggingHttpClient', () {
    test(
      'previews already materialized JSON request bodies with redaction',
      () async {
        final records = <Record>[];
        final request =
            http.Request(
                'POST',
                Uri.parse('https://api.example.com/orders?token=top-secret'),
              )
              ..headers['content-type'] = 'application/json'
              ..bodyBytes = utf8.encode(
                jsonEncode(<String, Object?>{
                  'password': 'hunter2',
                  'nested': <String, Object?>{
                    'token': 'top-secret',
                    'note': 'ok',
                  },
                  'note': 'hello',
                }),
              );
        final fake = FakeHttpClient(
          (request) async => streamedResponse(
            statusCode: 200,
            body: Stream.value(<int>[1]),
            contentLength: 1,
            request: request,
          ),
        );
        final client = DebugLoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-debug-json',
        );

        final response = await client.send(request);
        await response.stream.drain<void>();

        expect(records, hasLength(1));
        final attrs = httpAttrs(records.single);
        final requestAttrs = nestedAttrs(attrs, 'request');
        expect(requestAttrs['body_present'], true);
        expect(requestAttrs['body_type'], 'bytes');
        expect(requestAttrs['content_type'], 'application/json');
        expect(requestAttrs['body_preview'], {
          'password': '<redacted>',
          'nested': {'token': '<redacted>', 'note': 'ok'},
          'note': 'hello',
        });
        final responseAttrs = nestedAttrs(attrs, 'response');
        expect(responseAttrs.containsKey('body_preview'), isFalse);
        expect(attrs.toString(), isNot(contains('hunter2')));
        expect(attrs.toString(), isNot(contains('top-secret')));
      },
    );

    test('bounds long textual request body previews', () async {
      final records = <Record>[];
      final request = http.Request(
        'POST',
        Uri.parse('https://api.example.com/notes'),
      )..body = 'x' * 2000;
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 200,
          body: Stream.value(<int>[1]),
          contentLength: 1,
          request: request,
        ),
      );
      final client = DebugLoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-debug-text',
      );

      final response = await client.send(request);
      await response.stream.drain<void>();

      final requestAttrs = nestedAttrs(httpAttrs(records.single), 'request');
      final preview = requestAttrs['body_preview'];
      expect(preview, isA<String>());
      final previewText = preview! as String;
      expect(previewText.length, 1024);
      expect(previewText.endsWith('<truncated>'), isTrue);
    });

    test('bounds binary request body previews as base64 metadata', () async {
      final records = <Record>[];
      final bytes = Uint8List.fromList(
        List<int>.generate(1100, (index) => index % 256),
      );
      final request =
          http.Request('POST', Uri.parse('https://api.example.com/binary'))
            ..headers['content-type'] = 'application/octet-stream'
            ..bodyBytes = bytes;
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 200,
          body: Stream.value(<int>[1]),
          contentLength: 1,
          request: request,
        ),
      );
      final client = DebugLoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-debug-binary',
      );

      final response = await client.send(request);
      await response.stream.drain<void>();

      final requestAttrs = nestedAttrs(httpAttrs(records.single), 'request');
      final preview = requestAttrs['body_preview']! as Map<String, Object?>;
      expect(preview['type'], 'Uint8List');
      expect(preview['length'], 1100);
      expect(preview['truncated'], '<truncated>');
      expect((preview['base64']! as String).length, 1368);
    });

    test('redacts form-urlencoded request body previews', () async {
      final records = <Record>[];
      final request = http.Request(
        'POST',
        Uri.parse('https://api.example.com/login'),
      )..bodyFields = <String, String>{'user': 'alice', 'password': 'hunter2'};
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 200,
          body: Stream.value(<int>[1]),
          contentLength: 1,
          request: request,
        ),
      );
      final client = DebugLoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-debug-form',
      );

      final response = await client.send(request);
      await response.stream.drain<void>();

      final requestAttrs = nestedAttrs(httpAttrs(records.single), 'request');
      expect(requestAttrs['body_preview'], {
        'user': 'alice',
        'password': '<redacted>',
      });
      expect(httpAttrs(records.single).toString(), isNot(contains('hunter2')));
    });

    test('uses a bounded binary preview for very large JSON bodies', () async {
      final records = <Record>[];
      final body = jsonEncode(<String, Object?>{
        'password': 'hunter2',
        'pad': 'x' * (debugMaxBodyPreviewParseBytes + 100),
      });
      final request =
          http.Request('POST', Uri.parse('https://api.example.com/large'))
            ..headers['content-type'] = 'application/json'
            ..bodyBytes = utf8.encode(body);
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 200,
          body: Stream.value(<int>[1]),
          contentLength: 1,
          request: request,
        ),
      );
      final client = DebugLoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-debug-large',
      );

      final response = await client.send(request);
      await response.stream.drain<void>();

      final requestAttrs = nestedAttrs(httpAttrs(records.single), 'request');
      final preview = requestAttrs['body_preview']! as Map<String, Object?>;
      expect(preview['type'], 'Uint8List');
      expect(preview['length'], utf8.encode(body).length);
      expect(preview['truncated'], '<truncated>');
      expect(httpAttrs(records.single).toString(), isNot(contains('hunter2')));
    });

    test(
      'never previews or consumes streamed or multipart request bodies',
      () async {
        final records = <Record>[];
        final streamed = http.StreamedRequest(
          'POST',
          Uri.parse('https://api.example.com/stream'),
        )..sink.add(<int>[1, 2, 3]);
        final multipart = http.MultipartRequest(
          'POST',
          Uri.parse('https://api.example.com/multipart'),
        )..fields['title'] = 'report';
        final fake = FakeHttpClient(
          (request) async => streamedResponse(
            statusCode: 200,
            body: Stream.value(<int>[1]),
            contentLength: 1,
            request: request,
          ),
        );
        final client = DebugLoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-debug-stream',
        );

        final first = await client.send(streamed);
        await first.stream.drain<void>();
        expect(streamed.finalized, isFalse);
        final firstRequest = nestedAttrs(httpAttrs(records.first), 'request');
        expect(firstRequest['body_type'], 'stream');
        expect(firstRequest.containsKey('body_preview'), isFalse);

        final second = await client.send(multipart);
        await second.stream.drain<void>();
        expect(multipart.finalized, isFalse);
        final secondRequest = nestedAttrs(httpAttrs(records.last), 'request');
        expect(secondRequest['body_type'], 'multipart');
        expect(secondRequest.containsKey('body_preview'), isFalse);

        unawaited(streamed.sink.close());
      },
    );

    test('never previews or consumes a live response body stream', () async {
      final records = <Record>[];
      final bytes = utf8.encode(
        jsonEncode(<String, Object?>{'token': 'body-secret'}),
      );
      final controller = StreamController<List<int>>();
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 200,
          body: controller.stream,
          contentLength: bytes.length,
          headers: const {'content-type': 'application/json'},
          request: request,
        ),
      );
      final client = DebugLoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-debug-response-stream',
      );

      final response = await client.send(
        http.Request('GET', Uri.parse('https://api.example.com/data')),
      );

      expect(controller.hasListener, isFalse);
      expect(records, isEmpty);

      final bodyFuture = response.stream.toBytes();
      controller.add(bytes);
      await controller.close();
      expect(await bodyFuture, bytes);

      expect(records, hasLength(1));
      final responseAttrs = nestedAttrs(httpAttrs(records.single), 'response');
      expect(responseAttrs, {
        'body_present': true,
        'body_type': 'stream',
        'content_type': 'application/json',
        'content_length': bytes.length,
      });
      expect(responseAttrs.containsKey('body_preview'), isFalse);
      expect(
        httpAttrs(records.single).toString(),
        isNot(contains('body-secret')),
      );
    });

    test('omits message previews without a caller sanitizer', () async {
      final records = <Record>[];
      final error = http.ClientException(
        'raw https://user:secret@api.example.com/items?token=top-secret',
      );
      final fake = FakeHttpClient((request) async => throw error);
      final client = DebugLoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-debug-no-sanitizer',
      );

      await expectLater(
        client.get(Uri.parse('https://api.example.com/items')),
        throwsA(same(error)),
      );

      final attrs = httpAttrs(records.single);
      final errorAttrs = nestedAttrs(attrs, 'error');
      expect(errorAttrs, {'type': 'ClientException', 'category': 'transport'});
      expect(errorAttrs.containsKey('message_preview'), isFalse);
      expect(attrs.toString(), isNot(contains('top-secret')));
      expect(attrs.toString(), isNot(contains('secret')));
    });

    test('includes bounded caller-sanitized error message previews', () async {
      final records = <Record>[];
      final error = http.ClientException(
        'raw https://user:secret@api.example.com/items?token=top-secret',
      );
      final fake = FakeHttpClient((request) async => throw error);
      StackTrace? seenStack;
      final client = DebugLoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-debug-sanitized',
        errorMessageSanitizer: (error, stackTrace) {
          seenStack = stackTrace;
          return 'ClientException: sanitized failure';
        },
      );

      await expectLater(
        client.get(Uri.parse('https://api.example.com/items')),
        throwsA(same(error)),
      );

      final errorAttrs = nestedAttrs(httpAttrs(records.single), 'error');
      expect(errorAttrs, {
        'type': 'ClientException',
        'category': 'transport',
        'message_preview': 'ClientException: sanitized failure',
      });
      expect(seenStack, isNotNull);
      expect(
        httpAttrs(records.single).toString(),
        isNot(contains('top-secret')),
      );
    });

    test('bounds long caller-sanitized error message previews', () async {
      final records = <Record>[];
      final fake = FakeHttpClient(
        (request) async => throw http.ClientException('raw failure'),
      );
      final client = DebugLoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-debug-long-message',
        errorMessageSanitizer: (error, stackTrace) => 'y' * 2000,
      );

      await expectLater(
        client.get(Uri.parse('https://api.example.com/items')),
        throwsA(isA<http.ClientException>()),
      );

      final errorAttrs = nestedAttrs(httpAttrs(records.single), 'error');
      final preview = errorAttrs['message_preview']! as String;
      expect(preview.length, 1024);
      expect(preview.endsWith('<truncated>'), isTrue);
    });

    test(
      'contains sanitizer failures while preserving safe metadata',
      () async {
        final records = <Record>[];
        final reported = <Object>[];
        final error = http.ClientException('raw secret failure');
        final fake = FakeHttpClient((request) async => throw error);
        final client = DebugLoggingHttpClient(
          fake,
          logger: CallbackLogger(records.add),
          operationIdGenerator: () => 'op-debug-sanitizer-fail',
          errorMessageSanitizer: (error, stackTrace) =>
              throw StateError('sanitizer failed'),
          onError: (error, _) => reported.add(error),
        );

        await expectLater(
          client.get(Uri.parse('https://api.example.com/items')),
          throwsA(same(error)),
        );

        expect(records, hasLength(1));
        final errorAttrs = nestedAttrs(httpAttrs(records.single), 'error');
        expect(errorAttrs, {
          'type': 'ClientException',
          'category': 'transport',
        });
        expect(errorAttrs.containsKey('message_preview'), isFalse);
        expect(reported.single, isA<StateError>());
        expect(httpAttrs(records.single).toString(), isNot(contains('secret')));
      },
    );

    test('runs filtering before error sanitization', () async {
      final records = <Record>[];
      var sanitizerCalls = 0;
      final error = http.ClientException('raw failure');
      final fake = FakeHttpClient((request) async => throw error);
      final client = DebugLoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-debug-filter-first',
        filter: (facts) => false,
        errorMessageSanitizer: (error, stackTrace) {
          sanitizerCalls++;
          return 'should not run';
        },
      );

      await expectLater(
        client.get(Uri.parse('https://api.example.com/items')),
        throwsA(same(error)),
      );

      expect(records, isEmpty);
      expect(sanitizerCalls, 0);
    });

    test('contains predicate failures before sanitization', () async {
      final records = <Record>[];
      final reported = <Object>[];
      var sanitizerCalls = 0;
      final error = http.ClientException('raw failure');
      final fake = FakeHttpClient((request) async => throw error);
      final client = DebugLoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-debug-filter-throw',
        filter: (facts) => throw StateError('filter failed'),
        errorMessageSanitizer: (error, stackTrace) {
          sanitizerCalls++;
          return 'should not run';
        },
        onError: (error, _) => reported.add(error),
      );

      await expectLater(
        client.get(Uri.parse('https://api.example.com/items')),
        throwsA(same(error)),
      );

      expect(records, isEmpty);
      expect(sanitizerCalls, 0);
      expect(reported.single, isA<StateError>());
    });

    test('never logs request headers or credential material', () async {
      final records = <Record>[];
      final request =
          http.Request(
              'GET',
              Uri.parse('https://api.example.com/items?api_key=top-secret'),
            )
            ..headers.addAll(<String, String>{
              'authorization': 'Bearer super-secret',
              'cookie': 'session=cookie-secret',
              'x-api-key': 'key-secret',
              'content-type': 'application/json',
            });
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 200,
          body: Stream.value(<int>[1]),
          contentLength: 1,
          request: request,
        ),
      );
      final client = DebugLoggingHttpClient(
        fake,
        logger: CallbackLogger(records.add),
        operationIdGenerator: () => 'op-debug-headers',
      );

      final response = await client.send(request);
      await response.stream.drain<void>();

      final attrs = httpAttrs(records.single);
      expect(nestedAttrs(attrs, 'request'), {
        'body_present': false,
        'body_type': 'bytes',
        'content_type': 'application/json',
        'content_length': 0,
      });
      final text = attrs.toString();
      for (final secret in [
        'super-secret',
        'cookie-secret',
        'key-secret',
        'top-secret',
      ]) {
        expect(text, isNot(contains(secret)));
      }
    });

    test('contains logger failures in the debug variant', () async {
      final reported = <Object>[];
      final fake = FakeHttpClient(
        (request) async => streamedResponse(
          statusCode: 200,
          body: Stream.value(<int>[1]),
          contentLength: 1,
          request: request,
        ),
      );
      final client = DebugLoggingHttpClient(
        fake,
        logger: _ThrowingLogger(),
        operationIdGenerator: () => 'op-debug-logger-fail',
        onError: (error, _) => reported.add(error),
      );

      final response = await client.get(
        Uri.parse('https://api.example.com/items'),
      );

      expect(response.statusCode, 200);
      expect(reported.single, isA<UnsupportedError>());
    });
  });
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
