/// logsmith — use-case-oriented structured logging for Dart.
///
/// This is the primary v2 API. Advanced record serialization utilities are
/// available separately from `package:logsmith/serialization.dart`.
///
/// The public v2 API follows semantic versioning. The machine structured
/// schema is stable-additive rather than frozen against additive fields.
library;

export 'src/border_theme.dart';
export 'src/color.dart' show Color, ColorProfile;
export 'src/isolate_identity.dart';
export 'src/level.dart';
export 'src/style.dart';
export 'src/theme.dart';
export 'src/themes.dart';
export 'src/v2/adapters.dart'
    show
        AsyncErrorHandler,
        AsyncLogger,
        CallbackErrorHandler,
        CallbackLogger,
        CompositeLogger,
        SilentLogger;
export 'src/v2/file_logger.dart'
    show FileErrorHandler, FileLogger, FileRotation, FileTimeRotationMode;
export 'src/v2/file_text_encoder.dart' show FileTextLayout;
export 'src/v2/logger.dart';
export 'src/v2/logfmt_encoder.dart' show LogfmtNewlineMode;
export 'src/v2/machine_logger.dart' show MachineLogger;
export 'src/v2/record.dart';
export 'src/v2/terminal_logger.dart'
    show TerminalColorMode, TerminalLogger, TerminalThemeMode;
