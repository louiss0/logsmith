import 'dart:typed_data';

import 'package:logsmith/logsmith.dart';

import 'debug_payload_encoder.dart';

/// Demonstrates copying the shared conservative encoder alongside a debug
/// recipe and passing its attr-safe output to an ordinary logsmith logger.
void main() {
  const encoder = DebugPayloadEncoder();

  final cyclic = <String, Object?>{};
  cyclic['self'] = cyclic;

  final payload = <String, Object?>{
    'headers': <String, Object?>{
      'Authorization': 'Bearer super-secret',
      'x-request-id': 'req-42',
    },
    'body': <String, Object?>{'password': 'hunter2', 'note': 'x' * 1100},
    'bytes': Uint8List.fromList(<int>[1, 2, 3]),
    'cycle': cyclic,
    'custom': _CustomObject(),
  };

  final log = CallbackLogger((record) {
    print('${record.level.name}: ${record.message}');
    print('payload: ${record.attrs['payload']}');
  }, name: 'debug-payload-example');

  final result = encoder.tryEncode(payload);
  if (result.succeeded) {
    log.debug('encoded debug payload', attrs: {'payload': result.value});
  } else {
    // Encoding failure drops optional payload detail while safe metadata stays.
    log.debug('debug payload omitted');
  }
}

final class _CustomObject {
  @override
  String toString() => 'custom toString is never used by the encoder';
}
