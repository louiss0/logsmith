import 'dart:developer';
import 'dart:isolate';

/// Structured identity of the isolate that produced a record.
///
/// Dart does not expose a guaranteed ordinal isolate ID. [id] is therefore
/// a stable process-local numeric token: the numeric component of the VM
/// service ID when available, otherwise the isolate control port's hash.
/// It is suitable for distinguishing simultaneously live isolates in
/// practice, but it is not specified as a monotonic sequence. [vmId], when
/// available, is the stronger canonical VM service token.
final class IsolateIdentity {
  /// Creates structured isolate identity metadata.
  const IsolateIdentity({required this.id, this.vmId, this.name});

  /// Captures the identity of [Isolate.current].
  factory IsolateIdentity.capture() {
    final isolate = Isolate.current;
    final vmId = Service.getIsolateId(isolate);
    return IsolateIdentity(
      id: _numericId(isolate, vmId),
      vmId: vmId,
      name: isolate.debugName,
    );
  }

  /// Stable process-local numeric token; see the class documentation.
  final int id;

  /// VM service isolate token, when the running environment exposes it.
  final String? vmId;

  /// Debug name, when one was assigned. Debug names are not unique.
  final String? name;

  /// Compact terminal representation. Machine formats use the structured
  /// fields rather than this presentation string.
  String get displayName {
    final label = name;
    return label == null || label.isEmpty ? '#$id' : '$label#$id';
  }

  static int _numericId(Isolate isolate, String? vmId) {
    final serviceNumber = vmId == null
        ? null
        : int.tryParse(vmId.split('/').last);
    return serviceNumber ?? isolate.controlPort.hashCode;
  }
}
