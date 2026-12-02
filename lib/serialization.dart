/// Advanced v2 Record serialization utilities.
///
/// This import is independent of the primary logger API and deliberately does
/// not expose handlers, sinks, stream policies, probes, or delivery machinery.
library;

export 'src/isolate_identity.dart';
export 'src/level.dart';
export 'src/v2/file_text_encoder.dart' show FileTextLayout;
export 'src/v2/logfmt_encoder.dart' show LogfmtNewlineMode;
export 'src/v2/machine_schema.dart' show machineRecordToValueTree;
export 'src/v2/record.dart';
export 'src/v2/serialization.dart';
