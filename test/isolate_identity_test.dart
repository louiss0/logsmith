import 'dart:convert';
import 'dart:isolate';

import 'package:logsmith/logsmith.dart';
import 'package:logsmith/serialization.dart' as serialization;
import 'package:logsmith/src/isolate_identity_capture_unsupported.dart';
import 'package:test/test.dart';

void _captureAndSend(SendPort sendPort) {
  final identity = IsolateIdentity.capture();
  sendPort.send({
    'id': identity.id,
    'vmId': identity.vmId,
    'name': identity.name,
  });
}

void main() {
  test('capture exposes layered identity fields', () {
    final identity = IsolateIdentity.capture();
    expect(identity.id, isA<int>());
    expect(identity.displayName, contains('#'));
    // VM service IDs depend on the execution environment, so availability
    // itself is not asserted; when present they use the canonical prefix.
    if (identity.vmId != null) {
      expect(identity.vmId, startsWith('isolates/'));
    }
  });

  test(
    'platforms without isolate support report a documented UnsupportedError',
    () {
      expect(
        captureIsolateIdentity,
        throwsA(
          isA<UnsupportedError>().having(
            (error) => error.message,
            'message',
            contains('IsolateIdentity.capture is not supported'),
          ),
        ),
      );
    },
  );

  test('spawned isolates capture distinct identities', () async {
    final receive = ReceivePort();
    await Isolate.spawn(
      _captureAndSend,
      receive.sendPort,
      debugName: 'logsmith-test-worker',
    );
    final child = Map<String, Object?>.from(
      await receive.first as Map<Object?, Object?>,
    );
    receive.close();

    final mainIdentity = IsolateIdentity.capture();
    expect(child['name'], 'logsmith-test-worker');
    final childToken = child['vmId'] ?? child['id'];
    final mainToken = mainIdentity.vmId ?? mainIdentity.id;
    expect(childToken, isNot(mainToken));
  });

  test('structured output carries isolate identity as data', () {
    final record = Record(
      time: DateTime.utc(2026),
      level: Level.info,
      message: 'hello',
      isolate: const IsolateIdentity(id: 7, vmId: 'isolates/7', name: 'worker'),
    );
    final decoded = jsonDecode(
      serialization.JsonRecordSerializer().encode(record),
    ) as Map<String, Object?>;
    expect(decoded['isolate'], {
      'id': 7,
      'vmId': 'isolates/7',
      'name': 'worker',
    });
  });
}
