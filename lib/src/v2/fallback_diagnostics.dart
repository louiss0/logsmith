import 'dart:async';

import 'fallback_diagnostics_print.dart'
    if (dart.library.io) 'fallback_diagnostics_io.dart';

final _diagnosticSinkKey = Object();

/// Runs [body] with adapter fallback diagnostics redirected to a test sink.
///
/// This is an internal test seam: adapter fallback diagnostics normally go to
/// native stderr where available, or to the platform's portable `print` output
/// on runtimes without native stderr. Neither destination is part of the
/// public logging interface.
R runWithAdapterDiagnosticSink<R>({
  required StringSink diagnosticSink,
  required R Function() body,
}) => runZoned(body, zoneValues: {_diagnosticSinkKey: diagnosticSink});

/// Writes an adapter fallback diagnostic through the active diagnostic path.
///
/// A zone-installed diagnostic sink takes precedence. Without one, the
/// platform leaf writes to native stderr where available or portable `print`
/// otherwise. Output failures never escape the logging call.
void writeFallbackDiagnostic(String message) {
  final zoned = Zone.current[_diagnosticSinkKey];
  if (zoned is StringSink) {
    try {
      zoned.writeln(message);
    } catch (_) {
      // Output failures never escape the logging call.
    }
    return;
  }
  try {
    writePlatformDiagnostic(message);
  } catch (_) {
    // Output failures never escape the logging call.
  }
}
