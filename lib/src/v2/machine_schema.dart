import '../value_tree.dart' show valueToTree;
import 'record.dart';

/// Converts a v2 [Record] to the machine-consumer structured schema.
///
/// The schema is stable-additive: existing fields keep their meanings, while
/// compatible future releases may add optional fields that consumers ignore.
Map<String, Object?> machineRecordToValueTree(Record record) => {
  'level': record.level.name,
  'levelValue': record.level.value,
  'time': record.time.toUtc().toIso8601String(),
  'message': record.message,
  if (record.name != null) 'name': record.name,
  'attrs': valueToTree(record.attrs),
  if (record.error != null) 'error': record.error.toString(),
  if (record.stackTrace != null) 'stackTrace': record.stackTrace.toString(),
  if (record.caller != null) 'caller': record.caller,
  if (record.isolate case final isolate?)
    'isolate': {
      'id': isolate.id,
      if (isolate.vmId != null) 'vmId': isolate.vmId,
      if (isolate.name != null) 'name': isolate.name,
    },
};
