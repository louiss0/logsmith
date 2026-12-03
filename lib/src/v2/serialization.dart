import 'dart:convert';

import 'document_encoders.dart';
import 'file_text_encoder.dart';
import 'logfmt_encoder.dart';
import 'mace_file_encoder.dart';
import 'machine_schema.dart';
import 'record.dart';

/// Serializes one v2 [Record] into a complete event frame.
///
/// Frame terminators and document markers are part of the serialized result;
/// delivery machinery is intentionally outside this seam.
abstract interface class RecordSerializer {
  /// Encodes [record] as one complete event frame.
  String encode(Record record);
}

/// Serializes a v2 [Record] as a JSON event frame.
///
/// Null [indent] emits compact JSON Lines. A non-null indent is the number of
/// spaces per indentation level and explicitly emits multiline JSON. Every
/// frame ends with one newline.
final class JsonRecordSerializer implements RecordSerializer {
  /// Creates a JSON serializer with optional pretty-print indentation.
  ///
  /// Null [indent] emits compact JSON Lines. A negative indent throws
  /// [ArgumentError].
  factory JsonRecordSerializer({int? indent}) {
    if (indent != null && indent < 0) {
      throw ArgumentError.value(indent, 'indent', 'must be nonnegative');
    }
    return JsonRecordSerializer._(
      indent,
      JsonEncoder.withIndent(indent == null ? null : ' ' * indent),
    );
  }

  const JsonRecordSerializer._(this.indent, this._encoder);

  /// Number of spaces per indentation level; null emits compact JSON.
  final int? indent;

  final JsonEncoder _encoder;

  /// Encodes [record] as one newline-terminated JSON event frame.
  @override
  String encode(Record record) =>
      '${_encoder.convert(machineRecordToValueTree(record))}\n';
}

/// Serializes a v2 [Record] as a logfmt event frame.
///
/// Maps flatten with dotted keys, lists use compact JSON values, explicit
/// nulls are retained, and [newlineMode] controls embedded newline
/// representation. Every frame ends with one newline.
final class LogfmtRecordSerializer implements RecordSerializer {
  /// Creates a logfmt serializer using [newlineMode] for embedded newlines.
  const LogfmtRecordSerializer({this.newlineMode = LogfmtNewlineMode.visual});

  /// How embedded newline characters are represented.
  final LogfmtNewlineMode newlineMode;

  /// Encodes [record] as one newline-terminated logfmt event frame.
  @override
  String encode(Record record) =>
      '${encodeLogfmtRecord(record, newlineMode: newlineMode)}\n';
}

/// Serializes a v2 [Record] as a plain human-readable text event frame.
///
/// This is the fully plain text representation used for file artifacts: no
/// ANSI or OSC sequences are generated. [layout] controls embedded newline
/// representation. Every frame ends with one newline.
final class TextRecordSerializer implements RecordSerializer {
  /// Creates a plain text serializer using [layout].
  const TextRecordSerializer({this.layout = FileTextLayout.singleLine});

  /// Whether embedded newlines are escaped or use visual continuations.
  final FileTextLayout layout;

  /// Encodes [record] as one newline-terminated plain-text event frame.
  @override
  String encode(Record record) => '${encodeFileTextRecord(record, layout)}\n';
}

/// Serializes a v2 [Record] as a YAML document frame.
///
/// Every frame begins with `---` and ends with a newline, so concatenating
/// frames produces a valid multi-document YAML stream. Null attributes are
/// preserved and multiline strings use format-native YAML representations.
final class YamlRecordSerializer implements RecordSerializer {
  /// Creates a YAML document serializer.
  const YamlRecordSerializer();

  /// Encodes [record] as one YAML document frame beginning with `---`.
  @override
  String encode(Record record) => encodeYamlFileEvent(record);
}

/// Serializes a v2 [Record] as a TOML array-of-tables event frame.
///
/// Concatenating frames keeps the artifact one valid TOML document. TOML has
/// no null literal, so null attributes and null list entries are recursively
/// omitted.
final class TomlRecordSerializer implements RecordSerializer {
  /// Creates a TOML event serializer.
  const TomlRecordSerializer();

  /// Encodes [record] as one TOML array-of-tables event frame.
  @override
  String encode(Record record) => encodeTomlFileEvent(record);
}

/// Serializes a v2 [Record] as a canonical multiline Mace document frame.
///
/// Concatenating frames produces a balanced-document sequence. Mace has no
/// nested null representation, so null attributes and null list entries are
/// omitted; keys are sanitized and sorted canonically.
final class MaceRecordSerializer implements RecordSerializer {
  /// Creates a canonical multiline Mace serializer.
  const MaceRecordSerializer();

  /// Encodes [record] as one canonical multiline Mace document frame.
  @override
  String encode(Record record) => encodeMaceFileEvent(record);
}
