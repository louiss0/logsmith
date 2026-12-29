import 'dart:async';

import '../level.dart';
import 'fallback_diagnostics.dart';
import 'logger.dart';
import 'reserved_attrs.dart';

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

/// Builds the reserved capture payload identifying a foreign output plane.
///
/// Captured source identity is nested under the reserved `logsmith` map at the
/// logical path `logsmith.capture.source`, matching the nested reserved
/// structure used by timers and scopes. The value is `print`, `stdout`, or
/// `stderr`. Grouping wrappers keep top-level `logsmith` structure top-level,
/// so captured records remain correctly attributed through grouped loggers.
Map<String, Object?> captureSourceAttrs(String source) =>
    Map<String, Object?>.unmodifiable(<String, Object?>{
      logsmithAttrKey: Map<String, Object?>.unmodifiable(<String, Object?>{
        logsmithCaptureAttrKey: Map<String, Object?>.unmodifiable(
          <String, Object?>{'source': source},
        ),
      }),
    });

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

/// Builds the zone print hook shared by print capture and the combined
/// environment bridge.
///
/// The hook converts each `print` line into one record for [destination] with
/// [severity] and capture source `print`. While [guard] is active, output
/// bypasses capture and is forwarded to the parent print delegate. When [tee]
/// is true, the line is converted first and then forwarded to the parent print
/// delegate.
ZoneSpecification printCaptureZoneSpecification({
  required Logger destination,
  required Level severity,
  required bool tee,
  required CaptureErrorHandler? onError,
  required CaptureRecursionGuard guard,
}) {
  return ZoneSpecification(
    print: (self, parent, zone, line) {
      if (guard.isActive) {
        parent.print(zone, line);
        return;
      }
      guard.guard(() {
        try {
          destination.log(severity, line, attrs: captureSourceAttrs('print'));
        } catch (error, stackTrace) {
          reportCaptureFailure(onError, error, stackTrace);
        }
      });
      if (tee) {
        parent.print(zone, line);
      }
    },
  );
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
