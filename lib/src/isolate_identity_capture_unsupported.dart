import 'isolate_identity.dart';

/// Reports that isolate identity capture is unavailable on this platform.
///
/// This is the portable leaf selected by the conditional import in
/// `isolate_identity.dart` when the runtime has no native isolate support,
/// including browser JavaScript and Wasm runtimes. `IsolateIdentity` itself
/// remains portable immutable data; only capture is platform-dependent.
IsolateIdentity captureIsolateIdentity() {
  throw UnsupportedError(
    'IsolateIdentity.capture is not supported on this platform; '
    'isolate identity capture requires a native isolate runtime.',
  );
}
