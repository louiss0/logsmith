import 'dart:developer';
import 'dart:isolate';

import 'isolate_identity.dart';

/// Captures the identity of the current native isolate.
///
/// This is the native VM leaf selected by the conditional import in
/// `isolate_identity.dart`.
IsolateIdentity captureIsolateIdentity() {
  final isolate = Isolate.current;
  final vmId = Service.getIsolateId(isolate);
  return IsolateIdentity(
    id: _numericId(isolate, vmId),
    vmId: vmId,
    name: isolate.debugName,
  );
}

int _numericId(Isolate isolate, String? vmId) {
  final serviceNumber = vmId == null
      ? null
      : int.tryParse(vmId.split('/').last);
  return serviceNumber ?? isolate.controlPort.hashCode;
}
