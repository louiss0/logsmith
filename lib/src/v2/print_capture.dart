import 'dart:async';

import '../level.dart';
import 'capture_support.dart';
import 'logger.dart';

/// Converts Dart `print` output inside a scoped dynamic region into ordinary
/// structured records.
///
/// Print capture is explicit composition: [run] installs a zone print hook for
/// [body] and its zone-compatible asynchronous work. Nothing is patched
/// globally, and code running outside the installed dynamic region keeps
/// printing through its original path. Capture applies only in the isolate
/// where it is installed; isolate entry points must install it separately.
///
/// Each `print` call becomes one record delivered synchronously at the print
/// boundary to [destination]. Records use [severity] (default [Level.info])
/// and carry the source identity `logsmith.capture.source` set to `print`.
/// Dart's `print` passes its argument to the zone print hook without adding a
/// terminator, so the message is the exact printed string: blank prints become
/// empty messages and embedded newlines, whitespace, ANSI sequences, and
/// control characters are preserved without sanitizing or normalization.
///
/// Redirection is the default: captured output is not forwarded to the parent
/// print path. Pass `tee: true` to convert the line and then forward it to the
/// parent print delegate, which supports debugging and gradual adoption.
///
/// Nested capture scopes are lexical innermost-wins. An inner scope owns
/// capture inside its dynamic region, and the outer scope sees that output
/// only when the inner scope tees into it. Output produced while emitting a
/// captured record is recursion-protected: it bypasses capture and is
/// forwarded to the parent print path, and the guard is shared across nested
/// scopes.
///
/// Conversion and destination failures never propagate back through `print`.
/// They are reported to [onError] when supplied, or through guarded fallback
/// diagnostics otherwise.
///
/// Print capture covers Dart `print` only. It does not intercept direct
/// `dart:io` `stdout`/`stderr` writes or direct browser `console.*` calls.
///
/// ```dart
/// import 'package:logsmith/logsmith_core.dart';
///
/// void main() {
///   final log = CallbackLogger((record) {
///     // Handle captured print records.
///   });
///
///   PrintCapture.run(log, () {
///     print('legacy diagnostic');
///   });
/// }
/// ```
abstract final class PrintCapture {
  /// Runs [body] with Dart `print` output captured into [destination].
  ///
  /// [severity] is the level of every captured record and defaults to
  /// [Level.info]. With `tee: false` (the default), captured output is
  /// redirected: it is converted to a record and suppressed from the parent
  /// print path. With `tee: true`, the line is converted first and then
  /// forwarded to the parent print delegate, preserving conversion-then-output
  /// ordering.
  ///
  /// [onError] observes conversion and destination failures, which are never
  /// rethrown through `print`.
  ///
  /// Returns the value returned by [body], including a [Future] for
  /// asynchronous bodies. The helper does not flush or close [destination];
  /// the caller retains logger lifecycle ownership.
  static T run<T>(
    Logger destination,
    T Function() body, {
    Level severity = Level.info,
    bool tee = false,
    CaptureErrorHandler? onError,
  }) {
    final guard = captureGuardFor(Zone.current);
    return runZoned(
      body,
      zoneValues: {captureRecursionGuardKey: guard},
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) {
          if (guard.isActive) {
            parent.print(zone, line);
            return;
          }
          guard.guard(() {
            try {
              destination.log(
                severity,
                line,
                attrs: const {captureSourceAttrKey: 'print'},
              );
            } catch (error, stackTrace) {
              reportCaptureFailure(onError, error, stackTrace);
            }
          });
          if (tee) {
            parent.print(zone, line);
          }
        },
      ),
    );
  }
}
