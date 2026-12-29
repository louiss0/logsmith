/// logsmith — use-case-oriented structured logging for Dart.
///
/// This is the native-oriented superset API. It exports the portable core from
/// `package:logsmith/logsmith_core.dart` plus native destinations and terminal
/// presentation types:
///
/// - [TerminalLogger] writes human-oriented terminal text.
/// - [MachineLogger] writes explicit JSON or logfmt for machine consumers.
/// - [FileLogger] writes complete event frames to JSON, text, logfmt, YAML,
///   TOML, or Mace artifacts.
/// - [CompositeLogger], [AsyncLogger], [CallbackLogger], [SilentLogger],
///   [SinkLogger], and [TimerLogger] cover fan-out, bounded asynchronous
///   delivery, custom output, disabled logging, caller-supplied text sinks,
///   and named timer and scoped operation measurement.
/// - [PrintCapture] converts Dart `print` output inside a scoped dynamic
///   region into ordinary records.
/// - [StdioCapture] and [EnvironmentCapture] are native-only scoped capture
///   helpers for `dart:io` `stdout`/`stderr` writes and combined print plus
///   stdio capture.
///
/// Applications that only need the portable event model and composition can
/// import `package:logsmith/logsmith_core.dart` instead. Native usage keeps
/// this import unchanged.
///
/// Advanced record serialization utilities are available separately from
/// `package:logsmith/serialization.dart`. That import is intended for custom
/// file or transport machinery and deliberately does not expose delivery
/// pipeline internals. The abstract [RecordSerializer] seam is exported by the
/// portable core and re-exported here, so [SinkLogger] custom serializers can
/// be typed from this import alone; concrete serializers remain in the
/// advanced import.
///
/// The public API follows semantic versioning. The machine structured
/// schema is stable-additive rather than frozen against additive fields.
library;

export 'logsmith_core.dart';
export 'src/border_theme.dart';
export 'src/color.dart' show Color, ColorProfile;
export 'src/style.dart';
export 'src/theme.dart';
export 'src/themes.dart';
export 'src/v2/file_logger.dart'
    show FileErrorHandler, FileLogger, FileRotation, FileTimeRotationMode;
export 'src/v2/file_text_encoder.dart' show FileTextLayout;
export 'src/v2/logfmt_encoder.dart' show LogfmtNewlineMode;
export 'src/v2/machine_logger.dart' show MachineLogger;
export 'src/v2/stdio_capture.dart' show EnvironmentCapture, StdioCapture;
export 'src/v2/terminal_logger.dart'
    show TerminalColorMode, TerminalLogger, TerminalThemeMode;
