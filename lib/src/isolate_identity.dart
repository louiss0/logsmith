import 'isolate_identity_capture_unsupported.dart'
    if (dart.library.io) 'isolate_identity_capture_io.dart';

/// Structured identity of the isolate that produced a record.
///
/// Dart does not expose a guaranteed ordinal isolate ID. [id] is therefore
/// a stable process-local numeric token: the numeric component of the VM
/// service ID when available, otherwise the isolate control port's hash.
/// It is suitable for distinguishing simultaneously live isolates in
/// practice, but it is not specified as a monotonic sequence. [vmId], when
/// available, is the stronger canonical VM service token.
///
/// This type is portable immutable data. Capturing the current isolate is a
/// native capability isolated behind a same-API leaf implementation; see
/// [IsolateIdentity.capture].
final class IsolateIdentity {
  /// Creates structured isolate identity metadata.
  const IsolateIdentity({required this.id, this.vmId, this.name});

  /// Captures the identity of the current isolate.
  ///
  /// On native VM platforms this returns the current isolate's identity. On
  /// platforms without isolate support, including browser JavaScript and Wasm
  /// runtimes, this throws [UnsupportedError] because there is no isolate
  /// identity to capture.
  factory IsolateIdentity.capture() => captureIsolateIdentity();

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
}
