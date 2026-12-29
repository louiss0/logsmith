import 'dart:io';

/// Writes an adapter fallback diagnostic to native `stderr`.
///
/// This is the native VM leaf selected by the conditional import in
/// `fallback_diagnostics.dart`.
void writePlatformDiagnostic(String message) {
  stderr.writeln(message);
}
