import 'dart:async';

import 'fallback_diagnostics.dart';

/// Called when an environment-capture conversion or destination failure occurs.
///
/// Capture failures never propagate back through foreign `print` or stream
/// write calls. The hook receives the failure and its stack trace and runs on
/// the foreign call path, so it should return quickly. Exceptions thrown by
/// the hook are contained and reported through the guarded fallback
/// diagnostic path instead of escaping.
typedef CaptureErrorHandler = void Function(
  Object error,
  StackTrace stackTrace,
);

/// Reserved attr key that identifies the foreign output plane of a captured
/// record. Its value is `print`, `stdout`, or `stderr`.
const String captureSourceAttrKey = 'logsmith.capture.source';

/// Zone key holding the [CaptureRecursionGuard] shared by nested capture
/// scopes.
final Object captureRecursionGuardKey = Object();

/// Shared marker for capture-emission output.
///
/// While [guard] runs its action, output produced by the destination logger
/// or an error hook is not captured again. Nested capture scopes reuse the
/// same guard instance so an outer bridge does not immediately recapture
/// output emitted while an inner bridge converts a foreign call.
final class CaptureRecursionGuard {
  int _depth = 0;

  /// Whether capture-emission output is currently being produced.
  bool get isActive => _depth > 0;

  /// Runs [action] with the guard active and restores the previous depth even
  /// when [action] throws.
  R guard<R>(R Function() action) {
    _depth++;
    try {
      return action();
    } finally {
      _depth--;
    }
  }
}

/// Returns the recursion guard shared by the active capture scopes, creating a
/// fresh one when the current zone is not already inside a capture scope.
CaptureRecursionGuard captureGuardFor(Zone zone) {
  final existing = zone[captureRecursionGuardKey];
  if (existing is CaptureRecursionGuard) return existing;
  return CaptureRecursionGuard();
}

/// Reports a contained capture failure through [onError] or fallback
/// diagnostics.
///
/// Callers must run this while the capture recursion guard is active so
/// fallback diagnostics that use portable `print` are forwarded rather than
/// recaptured.
void reportCaptureFailure(
  CaptureErrorHandler? onError,
  Object error,
  StackTrace stackTrace,
) {
  final hook = onError;
  if (hook != null) {
    try {
      hook(error, stackTrace);
    } catch (hookError) {
      writeFallbackDiagnostic(
        'logsmith: capture failed: $error; '
        'onError hook failed: $hookError',
      );
    }
    return;
  }
  writeFallbackDiagnostic('logsmith: capture failed: $error');
}
