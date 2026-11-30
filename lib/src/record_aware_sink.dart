import 'record.dart';

/// A [StringSink] that wants the [Record] context around each write —
/// e.g. `FileSink` flushes when `record.level >= flushOn` (spec §5).
///
/// `Handler.handle` calls [afterWrite] once per record, immediately
/// after the line has been written. Errors thrown by [afterWrite] are
/// reported through the same sink-error path — they never propagate.
abstract interface class RecordAwareSink implements StringSink {
  /// Called after the formatted line for [record] has been written.
  void afterWrite(Record record);
}
