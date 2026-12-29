import 'record.dart';

/// Serializes one v2 [Record] into a complete event frame.
///
/// Frame terminators and document markers are part of the serialized result;
/// delivery machinery is intentionally outside this seam.
///
/// The abstract seam is exported by the portable core so sink-based output can
/// accept caller-supplied serializers without importing concrete serializer
/// implementations. Concrete serializers are documented through
/// `package:logsmith/serialization.dart`.
abstract interface class RecordSerializer {
  /// Encodes [record] as one complete event frame.
  String encode(Record record);
}
