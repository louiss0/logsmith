/// Advanced v2 record serialization utilities.
///
/// Import this library when custom transport or storage machinery needs to
/// serialize immutable `Record` values without using logsmith's built-in
/// loggers. Serializers return complete event frames, including frame
/// terminators and document markers; opening files, routing streams, retrying
/// writes, and delivering bytes intentionally remain the caller's
/// responsibility.
///
/// This library is portable and independent of the primary logger API. It
/// deliberately does not expose handlers, sinks, stream policies, probes, or
/// delivery machinery. The abstract `RecordSerializer` seam is also exported
/// by the portable core (`package:logsmith/logsmith_core.dart`) so portable
/// output can accept caller-supplied serializers without importing concrete
/// implementations.
library;

export 'src/isolate_identity.dart';
export 'src/level.dart';
export 'src/v2/file_text_encoder.dart' show FileTextLayout;
export 'src/v2/logfmt_encoder.dart' show LogfmtNewlineMode;
export 'src/v2/machine_schema.dart' show machineRecordToValueTree;
export 'src/v2/record.dart';
export 'src/v2/serialization.dart';
