import '../attr.dart';
import '../level.dart';
import 'fallback_diagnostics.dart';
import 'reserved_attrs.dart';

/// Shared semantic outcome for timer, operation, and visual scope lifecycles.
///
/// Timers, scoped operations, and visual scopes share the same outcome
/// vocabulary, severity mapping, and message verb. Each lifecycle supplies its
/// own subject word (`timer`, `operation`, or `scope`) so records keep their
/// exact existing schema, severity, and message text.
enum LifecycleOutcome {
  success('success', Level.success, 'completed'),
  failure('failure', Level.error, 'failed'),
  cancelled('cancelled', Level.warning, 'cancelled');

  const LifecycleOutcome(this.wireName, this.level, this.messageVerb);

  /// Wire value stored in lifecycle records.
  final String wireName;

  /// Severity used for the terminal lifecycle record.
  final Level level;

  /// Verb used in terminal lifecycle messages.
  final String messageVerb;

  /// Message prefix for [subject], such as `timer completed`.
  String messagePrefixFor(String subject) => '$subject $messageVerb';
}

/// Snapshots caller lifecycle attrs, dropping the reserved top-level `logsmith`
/// map so caller attrs cannot overwrite system-owned lifecycle payloads.
Map<String, Object?> snapshotLifecycleAttrs(Map<String, Object?> attrs) {
  final normalized = normalizeAttrs(attrs);
  normalized.remove(logsmithAttrKey);
  return Map<String, Object?>.unmodifiable(normalized);
}

/// Runs a contained lifecycle emission, reporting failures through guarded
/// fallback diagnostics so logging failures cannot mask callback results.
void emitLifecycleContained(String failureContext, void Function() emit) {
  try {
    emit();
  } catch (failure) {
    writeFallbackDiagnostic('logsmith: $failureContext: $failure');
  }
}
