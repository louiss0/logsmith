import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';

import '../../example/recipes/shared/debug_payload_encoder.dart';

void main() {
  group('DebugPayloadEncoder', () {
    const encoder = DebugPayloadEncoder();

    test('passes through already materialized simple values', () {
      expect(encoder.encode(null), isNull);
      expect(encoder.encode(true), isTrue);
      expect(encoder.encode(false), isFalse);
      expect(encoder.encode(42), 42);
      expect(encoder.encode(3.5), 3.5);
      expect(encoder.encode('hello'), 'hello');

      final time = DateTime.utc(2026, 1, 2, 3, 4, 5);
      final duration = const Duration(milliseconds: 250);
      final uri = Uri.parse('https://example.test/path?q=1');
      expect(encoder.encode(time), same(time));
      expect(encoder.encode(duration), same(duration));
      expect(encoder.encode(uri), same(uri));
    });

    test('snapshots maps and iterables synchronously', () {
      final nested = <Object?>[1, 2];
      final payload = <String, Object?>{
        'headers': <String, Object?>{'x-request-id': 'req-1'},
        'items': nested,
      };

      final encoded = encoder.encode(payload) as Map<String, Object?>;
      payload['headers'] = 'changed';
      nested.add(3);

      expect(encoded['headers'], {'x-request-id': 'req-1'});
      expect(encoded['items'], [1, 2]);
      expect(encoded, isNot(same(payload)));
      expect(encoded['items'], isNot(same(nested)));
    });

    test('bounds long strings with a stable truncation marker', () {
      final long = 'a' * (DebugPayloadEncoder.defaultMaxStringLength + 50);

      final encoded = encoder.encode(long) as String;

      expect(
        encoded.length,
        DebugPayloadEncoder.defaultMaxStringLength,
        reason: 'encoded strings must stay within the 1024-character bound',
      );
      expect(encoded, endsWith(DebugPayloadEncoder.truncatedMarker));
      expect(
        encoded,
        startsWith('a' * (DebugPayloadEncoder.defaultMaxStringLength - 11)),
      );

      final exact = 'b' * DebugPayloadEncoder.defaultMaxStringLength;
      expect(encoder.encode(exact), exact);
    });

    test('bounds map and iterable entries with a stable marker', () {
      final payload = <String, Object?>{
        for (var i = 0; i < 40; i++) 'key$i': i,
      };
      final encodedMap = encoder.encode(payload) as Map<String, Object?>;
      expect(encodedMap.length, DebugPayloadEncoder.defaultMaxEntries);
      expect(encodedMap['key0'], 0);
      expect(
        encodedMap[DebugPayloadEncoder.truncatedMarker],
        DebugPayloadEncoder.truncatedMarker,
      );
      expect(encodedMap.containsKey('key39'), isFalse);

      final list = List<Object?>.generate(40, (i) => i);
      final encodedList = encoder.encode(list) as List<Object?>;
      expect(encodedList.length, DebugPayloadEncoder.defaultMaxEntries);
      expect(encodedList.first, 0);
      expect(encodedList.last, DebugPayloadEncoder.truncatedMarker);
      expect(encodedList, isNot(contains(39)));

      final exactList = List<Object?>.generate(32, (i) => i);
      expect(encoder.encode(exactList), exactList);

      Iterable<int> infinite() sync* {
        var value = 0;
        while (true) {
          yield value++;
        }
      }

      final encodedInfinite = encoder.encode(infinite()) as List<Object?>;
      expect(encodedInfinite.length, DebugPayloadEncoder.defaultMaxEntries);
      expect(encodedInfinite.last, DebugPayloadEncoder.truncatedMarker);
    });

    test('bounds nested container depth with a stable marker', () {
      final payload = <String, Object?>{
        'a': <String, Object?>{
          'b': <String, Object?>{
            'c': <String, Object?>{
              'd': <String, Object?>{'e': 1},
              'scalar': 2,
            },
          },
        },
      };

      final encoded = encoder.encode(payload);

      expect(encoded, {
        'a': {
          'b': {
            'c': {'d': DebugPayloadEncoder.truncatedMarker, 'scalar': 2},
          },
        },
      });
    });

    test('detects cycles without suppressing shared references', () {
      final cyclicMap = <String, Object?>{};
      cyclicMap['self'] = cyclicMap;
      expect(encoder.encode(cyclicMap), {
        'self': DebugPayloadEncoder.cycleMarker,
      });

      final cyclicList = <Object?>[];
      cyclicList.add(cyclicList);
      expect(encoder.encode(cyclicList), [DebugPayloadEncoder.cycleMarker]);

      final shared = <Object?>[1, 2];
      expect(encoder.encode({'a': shared, 'b': shared}), {
        'a': [1, 2],
        'b': [1, 2],
      });
    });

    test('recursively redacts sensitive keys case-insensitively', () {
      final payload = <String, Object?>{
        'authorization': 'Bearer secret-token',
        'headers': <String, Object?>{
          'Set-Cookie': 'session=abc',
          'X-Api-Key': 'key-123',
          'access_token': 'tok-1',
          'client_secret': 'shh',
          'Password': 'hunter2',
          'credentials': {'user': 'a', 'pass': 'b'},
          'nested': <Object?>[
            {'refreshToken': 'tok-2', 'ok': true},
          ],
          'author': 'safe',
          'x-request-id': 'req-1',
        },
      };

      final encoded = encoder.encode(payload);

      expect(encoded, {
        'authorization': DebugPayloadEncoder.redactedMarker,
        'headers': {
          'Set-Cookie': DebugPayloadEncoder.redactedMarker,
          'X-Api-Key': DebugPayloadEncoder.redactedMarker,
          'access_token': DebugPayloadEncoder.redactedMarker,
          'client_secret': DebugPayloadEncoder.redactedMarker,
          'Password': DebugPayloadEncoder.redactedMarker,
          'credentials': DebugPayloadEncoder.redactedMarker,
          'nested': [
            {'refreshToken': DebugPayloadEncoder.redactedMarker, 'ok': true},
          ],
          'author': 'safe',
          'x-request-id': 'req-1',
        },
      });
    });

    test('recognizes the conservative sensitive-key vocabulary', () {
      for (final key in [
        'authorization',
        'Authorization',
        'proxy-authorization',
        'cookie',
        'Set-Cookie',
        'token',
        'access_token',
        'refresh-token',
        'client_secret',
        'password',
        'passwordConfirmation',
        'credential',
        'credentials',
        'api_key',
        'api-key',
        'x-api-key',
        'APIKEY',
        'oauth',
        'auth',
      ]) {
        expect(
          DebugPayloadEncoder.isSensitiveKey(key),
          isTrue,
          reason: '$key must be treated as sensitive',
        );
      }
      for (final key in ['author', 'message', 'status', 'x-request-id']) {
        expect(
          DebugPayloadEncoder.isSensitiveKey(key),
          isFalse,
          reason: '$key must not be treated as sensitive',
        );
      }
    });

    test('bounds binary payloads and preserves type and length metadata', () {
      final bytes = Uint8List.fromList(
        List<int>.generate(1500, (i) => i % 256),
      );
      final encoded = encoder.encode(bytes) as Map<String, Object?>;

      expect(encoded['type'], 'Uint8List');
      expect(encoded['length'], 1500);
      expect(encoded['truncated'], DebugPayloadEncoder.truncatedMarker);
      final decoded = base64Decode(encoded['base64'] as String);
      expect(decoded.length, DebugPayloadEncoder.defaultMaxBinaryBytes);
      expect(decoded.first, 0);
      expect(decoded.last, 1023 % 256);

      final small = Uint8List.fromList([1, 2, 3]);
      final encodedSmall = encoder.encode(small) as Map<String, Object?>;
      expect(encodedSmall['length'], 3);
      expect(encodedSmall.containsKey('truncated'), isFalse);
      expect(base64Decode(encodedSmall['base64'] as String), [1, 2, 3]);
    });

    test('represents custom objects by runtime type only', () {
      final value = _CustomValue();

      expect(encoder.encode(value), '<_CustomValue>');
    });

    test('contains encoding failures for optional payload detail', () {
      final throwing = Iterable<Object?>.generate(5, (index) {
        if (index == 2) throw StateError('boom');
        return index;
      });

      final result = encoder.tryEncode({'items': throwing});

      expect(result.succeeded, isFalse);
      expect(result.value, isNull);
      expect(result.error, isA<StateError>());
      expect(result.stackTrace, isNotNull);
      expect(() => encoder.encode({'items': throwing}), throwsStateError);
    });
  });
}

final class _CustomValue {
  @override
  String toString() => throw StateError('custom toString must not be called');
}
