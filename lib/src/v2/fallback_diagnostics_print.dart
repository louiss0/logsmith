/// Writes an adapter fallback diagnostic through portable `print` output.
///
/// This is the portable leaf selected by the conditional import in
/// `fallback_diagnostics.dart` when native stderr is unavailable, including
/// browser JavaScript and Wasm runtimes.
void writePlatformDiagnostic(String message) {
  print(message);
}
