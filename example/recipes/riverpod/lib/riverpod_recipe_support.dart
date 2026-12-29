/// Example-private shared Riverpod schema, policy, and filtering vocabulary.
///
/// Copy this file alongside the copyable Riverpod recipes. It is not public
/// logsmith core API. It owns the stable nested `riverpod` attr vocabulary,
/// the immutable category mask, severity and fixed-message policy, typed
/// value/error/mutation summaries, opaque container/provider ID generation,
/// and the synchronous pre-encoding predicate facts.
///
/// Tested dependency: exact `riverpod: 3.5.0`. Riverpod 2.x is unsupported
/// because the observer signatures are source-incompatible.
library;

import 'dart:math';

import 'package:logsmith/logsmith_core.dart';
import 'package:riverpod/riverpod.dart';

/// Stable event categories emitted by the Riverpod recipes.
///
/// Container create/dispose and provider add/update/fail/dispose/unmount are
/// the stable categories. Mutation categories belong to the separate
/// experimental mutation variant that imports
/// `package:riverpod/experimental/mutation.dart`.
enum RiverpodLogCategory {
  /// A `ProviderContainer` was created.
  containerCreate('container_create', 1 << 0),

  /// A `ProviderContainer` was disposed.
  containerDispose('container_dispose', 1 << 1),

  /// A provider was initialized.
  providerAdd('provider_add', 1 << 2),

  /// A provider emitted a notification-worthy state transition.
  providerUpdate('provider_update', 1 << 3),

  /// A provider threw during initialization or its future/stream failed.
  providerFail('provider_fail', 1 << 4),

  /// `Ref.onDispose` listeners ran for a provider.
  ///
  /// This can represent rebuild/invalidation cleanup as well as final
  /// teardown. It is distinct from [providerUnmount].
  providerDispose('provider_dispose', 1 << 5),

  /// A provider element was fully unmounted and removed.
  ///
  /// This occurs once per element lifetime and is distinct from
  /// [providerDispose].
  providerUnmount('provider_unmount', 1 << 6),

  /// A mutation started (experimental variant only).
  mutationStart('mutation_start', 1 << 7),

  /// A mutation succeeded (experimental variant only).
  mutationSuccess('mutation_success', 1 << 8),

  /// A mutation failed (experimental variant only).
  mutationError('mutation_error', 1 << 9),

  /// A mutation reset (experimental variant only).
  mutationReset('mutation_reset', 1 << 10);

  const RiverpodLogCategory(this.kind, this._bit);

  /// Stable snake_case `riverpod.kind` attr value.
  final String kind;

  final int _bit;
}

/// Fixed severity mapping for [RiverpodLogCategory].
extension RiverpodLogCategoryPolicy on RiverpodLogCategory {
  /// Container create/dispose use `info`; provider add/update/dispose/unmount
  /// use `debug`; provider failure uses `error`; mutation start/success/reset
  /// use `debug`; mutation error uses `error`.
  Level get level => switch (this) {
    RiverpodLogCategory.containerCreate ||
    RiverpodLogCategory.containerDispose => Level.info,
    RiverpodLogCategory.providerAdd ||
    RiverpodLogCategory.providerUpdate ||
    RiverpodLogCategory.providerDispose ||
    RiverpodLogCategory.providerUnmount => Level.debug,
    RiverpodLogCategory.providerFail => Level.error,
    RiverpodLogCategory.mutationStart ||
    RiverpodLogCategory.mutationSuccess ||
    RiverpodLogCategory.mutationReset => Level.debug,
    RiverpodLogCategory.mutationError => Level.error,
  };

  /// Fixed low-cardinality event phrase.
  ///
  /// Messages never interpolate provider values, object `toString()`, error
  /// messages, or high-cardinality data. Types, names, and IDs remain
  /// structured attrs.
  String get message => switch (this) {
    RiverpodLogCategory.containerCreate => 'riverpod container created',
    RiverpodLogCategory.containerDispose => 'riverpod container disposed',
    RiverpodLogCategory.providerAdd => 'riverpod provider added',
    RiverpodLogCategory.providerUpdate => 'riverpod provider updated',
    RiverpodLogCategory.providerFail => 'riverpod provider failed',
    RiverpodLogCategory.providerDispose => 'riverpod provider disposed',
    RiverpodLogCategory.providerUnmount => 'riverpod provider unmounted',
    RiverpodLogCategory.mutationStart => 'riverpod mutation started',
    RiverpodLogCategory.mutationSuccess => 'riverpod mutation succeeded',
    RiverpodLogCategory.mutationError => 'riverpod mutation failed',
    RiverpodLogCategory.mutationReset => 'riverpod mutation reset',
  };
}

/// Lightweight immutable category selection for observer callbacks.
///
/// The mask is evaluated before the synchronous predicate and before any ID,
/// metadata, or payload work. It adds no mutable observer control plane;
/// dynamic level/off/pause/repeat behavior belongs to a downstream
/// `RuntimeController`.
final class RiverpodCategoryMask {
  const RiverpodCategoryMask._(this._bits);

  /// Selects every stable and experimental category.
  const RiverpodCategoryMask.all() : _bits = _allBits;

  /// Selects no category.
  const RiverpodCategoryMask.none() : _bits = 0;

  /// Selects exactly [categories].
  factory RiverpodCategoryMask.only(Iterable<RiverpodLogCategory> categories) {
    var bits = 0;
    for (final category in categories) {
      bits |= category._bit;
    }
    return RiverpodCategoryMask._(bits);
  }

  /// Selects every category except [categories].
  factory RiverpodCategoryMask.excluding(
    Iterable<RiverpodLogCategory> categories,
  ) {
    var bits = _allBits;
    for (final category in categories) {
      bits &= ~category._bit;
    }
    return RiverpodCategoryMask._(bits);
  }

  // One bit for each of the eleven RiverpodLogCategory values.
  static const int _allBits = (1 << 11) - 1;

  final int _bits;

  /// Whether [category] is selected by this mask.
  bool includes(RiverpodLogCategory category) => (_bits & category._bit) != 0;

  /// Whether this mask selects no category.
  bool get isEmpty => _bits == 0;

  /// Returns a mask selecting categories in either this mask or [other].
  RiverpodCategoryMask union(RiverpodCategoryMask other) =>
      RiverpodCategoryMask._(_bits | other._bits);

  @override
  bool operator ==(Object other) =>
      other is RiverpodCategoryMask && other._bits == _bits;

  @override
  int get hashCode => _bits.hashCode;

  @override
  String toString() {
    final selected = RiverpodLogCategory.values
        .where(includes)
        .map((category) => category.kind)
        .join(', ');
    return 'RiverpodCategoryMask($selected)';
  }
}

/// AsyncValue phase metadata recognized in normal and debug records.
enum RiverpodAsyncPhase {
  /// Loading phase. Debug records carry no payload preview.
  loading('loading'),

  /// Data phase. Debug records recursively encode the inner value.
  data('data'),

  /// Error phase. Normal records carry typed facts only; debug records may
  /// carry a caller-sanitized bounded message preview.
  error('error');

  const RiverpodAsyncPhase(this.value);

  /// Stable snake_case attr value.
  final String value;
}

/// Low-cardinality typed error category.
enum RiverpodErrorCategory {
  /// A Dart `Error`.
  error('error'),

  /// A Dart `Exception`.
  exception('exception'),

  /// An arbitrary thrown object that is neither `Error` nor `Exception`.
  unknown('unknown');

  const RiverpodErrorCategory(this.value);

  /// Stable snake_case attr value.
  final String value;
}

/// Returns the runtime type name of [value] without calling `toString()`.
///
/// `null` is reported as the `Null` runtime type.
String riverpodRuntimeType(Object? value) =>
    value == null ? 'Null' : value.runtimeType.toString();

/// Classifies an error object by Dart type family without parsing messages.
RiverpodErrorCategory riverpodErrorCategory(Object error) {
  if (error is Error) return RiverpodErrorCategory.error;
  if (error is Exception) return RiverpodErrorCategory.exception;
  return RiverpodErrorCategory.unknown;
}

/// Returns the phase of [value] when it is a Riverpod `AsyncValue`.
RiverpodAsyncPhase? riverpodAsyncPhaseOf(Object? value) {
  if (value is! AsyncValue) return null;
  if (value is AsyncLoading) return RiverpodAsyncPhase.loading;
  if (value is AsyncError) return RiverpodAsyncPhase.error;
  return RiverpodAsyncPhase.data;
}

/// Typed, phase-only summary of one observed provider or mutation value.
///
/// Normal records expose only this metadata: runtime type names, `AsyncValue`
/// phase, and typed error facts for `AsyncError` values. Raw values, object
/// graphs, `toString()` output, raw error messages, and stack traces stay out.
final class RiverpodValueSummary {
  const RiverpodValueSummary({
    required this.type,
    this.asyncPhase,
    this.asyncErrorType,
    this.asyncErrorCategory,
  });

  /// Summarizes [value] without calling `toString()` on it.
  factory RiverpodValueSummary.of(Object? value) {
    final type = riverpodRuntimeType(value);
    final phase = riverpodAsyncPhaseOf(value);
    if (phase == RiverpodAsyncPhase.error) {
      final error = (value as AsyncError).error;
      return RiverpodValueSummary(
        type: type,
        asyncPhase: phase,
        asyncErrorType: riverpodRuntimeType(error),
        asyncErrorCategory: riverpodErrorCategory(error),
      );
    }
    return RiverpodValueSummary(type: type, asyncPhase: phase);
  }

  /// Runtime type name of the value itself.
  final String type;

  /// Recognized `AsyncValue` phase, or `null` for non-async values.
  final RiverpodAsyncPhase? asyncPhase;

  /// Runtime type of the inner error for an `AsyncError` phase.
  final String? asyncErrorType;

  /// Typed category of the inner error for an `AsyncError` phase.
  final RiverpodErrorCategory? asyncErrorCategory;
}

/// Typed, safe mutation metadata.
///
/// String labels are logged when present. Non-string labels are represented by
/// runtime type only; `toString()` is never called. Keys are represented by
/// runtime type only and never by raw key data.
final class RiverpodMutationSummary {
  const RiverpodMutationSummary({this.label, this.labelType, this.keyType});

  /// String mutation label when the mutation exposes one.
  final String? label;

  /// Runtime type of a non-string mutation label when present.
  final String? labelType;

  /// Runtime type of a non-null mutation key.
  final String? keyType;

  /// Serializes this mutation metadata for the nested `riverpod.mutation` map.
  Map<String, Object?> toAttrs() => <String, Object?>{
    if (label != null) 'label': label,
    if (labelType != null) 'label_type': labelType,
    if (keyType != null) 'key_type': keyType,
  };
}

/// Summarizes mutation label and key safely without `toString()`.
RiverpodMutationSummary riverpodMutationSummary({
  required Object? label,
  required Object? key,
}) {
  String? labelText;
  String? labelType;
  if (label is String) {
    labelText = label;
  } else if (label != null) {
    labelType = riverpodRuntimeType(label);
  }
  return RiverpodMutationSummary(
    label: labelText,
    labelType: labelType,
    keyType: key == null ? null : riverpodRuntimeType(key),
  );
}

/// Synchronous caller-supplied filtering predicate.
///
/// The predicate runs after the category mask and before payload encoding or
/// record construction. A `null` filter defaults to allow-all. Returning
/// `false` suppresses the record. Throwing suppresses the record, is
/// contained, and is reported through the optional error reporter.
typedef RiverpodLogFilter = bool Function(RiverpodLogFacts facts);

/// Optional reporter for contained recipe failures.
typedef RiverpodErrorReporter = void Function(
  Object error,
  StackTrace stackTrace,
);

/// Generates opaque container or provider IDs.
typedef RiverpodIdGenerator = String Function();

/// Optional caller-supplied sanitizer for debug error message previews.
///
/// The returned value must already be safe to log. It is bounded by the
/// shared conservative encoder. Returning `null` omits the preview. When no
/// sanitizer is configured, debug records omit error message previews.
typedef RiverpodErrorMessageSanitizer = String? Function(
  Object error,
  StackTrace stackTrace,
);

/// Cheap, safe facts available to the synchronous pre-encoding predicate.
///
/// The predicate can inspect event kind, container/provider/mutation context,
/// value runtime types and `AsyncValue` phases, and typed error facts. It
/// never receives raw values, raw family arguments, raw mutation keys, raw
/// error objects, or stack traces.
final class RiverpodLogFacts {
  const RiverpodLogFacts({
    required this.category,
    this.containerId,
    this.providerId,
    this.providerType,
    this.providerName,
    this.isFamily = false,
    this.familyArgumentType,
    this.value,
    this.previous,
    this.newValue,
    this.result,
    this.errorType,
    this.errorCategory,
    this.hasMutation = false,
    this.mutationLabel,
    this.mutationLabelType,
    this.mutationKeyType,
  });

  /// Event category being considered.
  final RiverpodLogCategory category;

  /// Stable snake_case event kind; same as `category.kind`.
  String get kind => category.kind;

  /// Generated container ID when the event has a container.
  final String? containerId;

  /// Generated provider ID when the event has a provider.
  final String? providerId;

  /// Provider runtime type name when meaningful.
  final String? providerType;

  /// Provider name when the provider exposes one.
  final String? providerName;

  /// Whether the provider belongs to a family.
  final bool isFamily;

  /// Runtime type of the family argument when this is a family provider.
  final String? familyArgumentType;

  /// Typed summary of a provider add value.
  final RiverpodValueSummary? value;

  /// Typed summary of a provider update's previous value.
  final RiverpodValueSummary? previous;

  /// Typed summary of a provider update's new value.
  final RiverpodValueSummary? newValue;

  /// Typed summary of a mutation success result.
  final RiverpodValueSummary? result;

  /// Runtime type of the error for `providerFail`/`mutationError`.
  final String? errorType;

  /// Typed category of the error for `providerFail`/`mutationError`.
  final RiverpodErrorCategory? errorCategory;

  /// Whether a mutation context is attached to this event.
  final bool hasMutation;

  /// String mutation label when available.
  final String? mutationLabel;

  /// Runtime type of a non-string mutation label when available.
  final String? mutationLabelType;

  /// Runtime type of a non-null mutation key when available.
  final String? mutationKeyType;
}

int _riverpodIdCounter = 0;
final Random _riverpodIdRandom = Random();

/// Generates an opaque best-effort-unique process-local container ID.
///
/// IDs are not parsed by the recipe and make no global or cross-process
/// uniqueness claim. Inject a deterministic generator for tests or to align
/// with an application correlation convention.
String defaultRiverpodContainerIdGenerator() => _defaultRiverpodId('container');

/// Generates an opaque best-effort-unique process-local provider ID.
String defaultRiverpodProviderIdGenerator() => _defaultRiverpodId('provider');

String _defaultRiverpodId(String prefix) {
  final time = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final counter = (_riverpodIdCounter++).toRadixString(36);
  final random = _riverpodIdRandom.nextInt(1 << 32).toRadixString(36);
  return '$prefix-$time-$counter-$random';
}
