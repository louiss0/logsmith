import 'package:logsmith/logsmith_core.dart';
import 'package:riverpod/misc.dart' show ProviderBase;
import 'package:riverpod/riverpod.dart';

import '../debug_payload_encoder.dart';
import '../riverpod_recipe_support.dart';

/// Shared observer mechanics for the normal, debug, and experimental variants.
///
/// This file is internal to the copyable recipe package and is not exported
/// from the recipe barrel. Every entry point contains filtering, encoding, ID
/// generation, sanitization, and logging failures so nothing propagates back
/// into Riverpod.
final class RiverpodObserverCore {
  RiverpodObserverCore({
    required Logger logger,
    RiverpodCategoryMask categories = const RiverpodCategoryMask.all(),
    RiverpodLogFilter? filter,
    RiverpodIdGenerator? containerIdGenerator,
    RiverpodIdGenerator? providerIdGenerator,
    RiverpodErrorReporter? onError,
    bool debug = false,
    DebugPayloadEncoder? encoder,
    RiverpodErrorMessageSanitizer? errorMessageSanitizer,
  }) : _logger = logger,
       _categories = categories,
       _filter = filter,
       _containerIdGenerator =
           containerIdGenerator ?? defaultRiverpodContainerIdGenerator,
       _providerIdGenerator =
           providerIdGenerator ?? defaultRiverpodProviderIdGenerator,
       _onError = onError,
       _debug = debug,
       _encoder = debug ? (encoder ?? const DebugPayloadEncoder()) : null,
       _errorMessageSanitizer = errorMessageSanitizer;

  final Logger _logger;
  final RiverpodCategoryMask _categories;
  final RiverpodLogFilter? _filter;
  final RiverpodIdGenerator _containerIdGenerator;
  final RiverpodIdGenerator _providerIdGenerator;
  final RiverpodErrorReporter? _onError;
  final bool _debug;
  final DebugPayloadEncoder? _encoder;
  final RiverpodErrorMessageSanitizer? _errorMessageSanitizer;

  // ProviderContainer and non-family ProviderBase use identity equality.
  // Family provider instances override == by family + argument, so equal
  // family provider instances share one provider ID.
  final Map<ProviderContainer, String> _containerIds = {};
  final Map<ProviderBase<Object?>, String> _providerIds = {};
  int _fallbackIdCounter = 0;

  /// Reports a contained failure through the optional reporter.
  void reportError(Object error, StackTrace stackTrace) =>
      _report(error, stackTrace);

  /// Handles a container creation event.
  void containerCreated(ProviderContainer container) =>
      _containerEvent(RiverpodLogCategory.containerCreate, container);

  /// Handles a container disposal event.
  void containerDisposed(ProviderContainer container) =>
      _containerEvent(RiverpodLogCategory.containerDispose, container);

  /// Handles a provider add event.
  void providerAdded(ProviderObserverContext context, Object? value) {
    try {
      const category = RiverpodLogCategory.providerAdd;
      if (!_categories.includes(category)) return;
      final metadata = _providerMetadata(context);
      final summary = RiverpodValueSummary.of(value);
      final mutation = _contextMutationSummary(context);
      final facts = RiverpodLogFacts(
        category: category,
        containerId: metadata.containerId,
        providerId: metadata.providerId,
        providerType: metadata.providerType,
        providerName: metadata.providerName,
        isFamily: metadata.isFamily,
        familyArgumentType: metadata.familyArgumentType,
        value: summary,
        hasMutation: mutation != null,
        mutationLabel: mutation?.label,
        mutationLabelType: mutation?.labelType,
        mutationKeyType: mutation?.keyType,
      );
      if (!_admit(facts)) return;
      final riverpod = <String, Object?>{
        'kind': category.kind,
        ...metadata.toAttrs(),
        ..._valueAttrs(prefix: 'value', summary: summary, value: value),
        if (mutation != null) 'mutation': mutation.toAttrs(),
      };
      _emit(category: category, riverpod: riverpod);
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
  }

  /// Handles a provider update event.
  void providerUpdated(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) {
    try {
      const category = RiverpodLogCategory.providerUpdate;
      if (!_categories.includes(category)) return;
      final metadata = _providerMetadata(context);
      final previousSummary = RiverpodValueSummary.of(previousValue);
      final newSummary = RiverpodValueSummary.of(newValue);
      final mutation = _contextMutationSummary(context);
      final facts = RiverpodLogFacts(
        category: category,
        containerId: metadata.containerId,
        providerId: metadata.providerId,
        providerType: metadata.providerType,
        providerName: metadata.providerName,
        isFamily: metadata.isFamily,
        familyArgumentType: metadata.familyArgumentType,
        previous: previousSummary,
        newValue: newSummary,
        hasMutation: mutation != null,
        mutationLabel: mutation?.label,
        mutationLabelType: mutation?.labelType,
        mutationKeyType: mutation?.keyType,
      );
      if (!_admit(facts)) return;
      final riverpod = <String, Object?>{
        'kind': category.kind,
        ...metadata.toAttrs(),
        ..._valueAttrs(
          prefix: 'previous',
          summary: previousSummary,
          value: previousValue,
        ),
        ..._valueAttrs(prefix: 'new', summary: newSummary, value: newValue),
        if (mutation != null) 'mutation': mutation.toAttrs(),
      };
      _emit(category: category, riverpod: riverpod);
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
  }

  /// Handles a provider failure event.
  void providerFailed(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    try {
      const category = RiverpodLogCategory.providerFail;
      if (!_categories.includes(category)) return;
      final metadata = _providerMetadata(context);
      final mutation = _contextMutationSummary(context);
      final errorType = riverpodRuntimeType(error);
      final errorCategory = riverpodErrorCategory(error);
      final facts = RiverpodLogFacts(
        category: category,
        containerId: metadata.containerId,
        providerId: metadata.providerId,
        providerType: metadata.providerType,
        providerName: metadata.providerName,
        isFamily: metadata.isFamily,
        familyArgumentType: metadata.familyArgumentType,
        errorType: errorType,
        errorCategory: errorCategory,
        hasMutation: mutation != null,
        mutationLabel: mutation?.label,
        mutationLabelType: mutation?.labelType,
        mutationKeyType: mutation?.keyType,
      );
      if (!_admit(facts)) return;
      final riverpod = <String, Object?>{
        'kind': category.kind,
        ...metadata.toAttrs(),
        'error': _errorAttrs(error, stackTrace),
        if (mutation != null) 'mutation': mutation.toAttrs(),
      };
      _emit(category: category, riverpod: riverpod, stackTrace: stackTrace);
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
  }

  /// Handles a provider dispose event.
  void providerDisposed(ProviderObserverContext context) =>
      _providerLifecycleEvent(RiverpodLogCategory.providerDispose, context);

  /// Handles a provider unmount event.
  void providerUnmounted(ProviderObserverContext context) =>
      _providerLifecycleEvent(RiverpodLogCategory.providerUnmount, context);

  /// Handles one experimental mutation lifecycle event.
  ///
  /// The mutation label/key are passed as plain values so this core never
  /// imports the experimental Riverpod mutation library. The experimental
  /// observer variant supplies them from a typed `Mutation<Object?>`.
  void mutationEvent({
    required RiverpodLogCategory category,
    required ProviderObserverContext context,
    required Object? label,
    required Object? key,
    Object? result,
    Object? error,
    StackTrace? stackTrace,
  }) {
    try {
      if (!_categories.includes(category)) return;
      final containerId = _containerId(context.container);
      final providerId = _providerId(context.provider);
      final mutation = riverpodMutationSummary(label: label, key: key);
      final resultSummary = category == RiverpodLogCategory.mutationSuccess
          ? RiverpodValueSummary.of(result)
          : null;
      final errorType = error == null ? null : riverpodRuntimeType(error);
      final errorCategory = error == null ? null : riverpodErrorCategory(error);
      final facts = RiverpodLogFacts(
        category: category,
        containerId: containerId,
        providerId: providerId,
        result: resultSummary,
        errorType: errorType,
        errorCategory: errorCategory,
        hasMutation: true,
        mutationLabel: mutation.label,
        mutationLabelType: mutation.labelType,
        mutationKeyType: mutation.keyType,
      );
      if (!_admit(facts)) return;
      final riverpod = <String, Object?>{
        'kind': category.kind,
        'container_id': containerId,
        'provider_id': providerId,
        'mutation': mutation.toAttrs(),
        if (resultSummary != null)
          ..._valueAttrs(
            prefix: 'result',
            summary: resultSummary,
            value: result,
          ),
        if (error != null)
          'error': _errorAttrs(error, stackTrace ?? StackTrace.empty),
      };
      _emit(category: category, riverpod: riverpod, stackTrace: stackTrace);
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
  }

  void _containerEvent(
    RiverpodLogCategory category,
    ProviderContainer container,
  ) {
    try {
      if (!_categories.includes(category)) return;
      final containerId = _containerId(container);
      final facts = RiverpodLogFacts(
        category: category,
        containerId: containerId,
      );
      if (!_admit(facts)) return;
      final riverpod = <String, Object?>{
        'kind': category.kind,
        'container_id': containerId,
      };
      _emit(category: category, riverpod: riverpod);
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
  }

  void _providerLifecycleEvent(
    RiverpodLogCategory category,
    ProviderObserverContext context,
  ) {
    try {
      if (!_categories.includes(category)) return;
      final metadata = _providerMetadata(context);
      final mutation = _contextMutationSummary(context);
      final facts = RiverpodLogFacts(
        category: category,
        containerId: metadata.containerId,
        providerId: metadata.providerId,
        providerType: metadata.providerType,
        providerName: metadata.providerName,
        isFamily: metadata.isFamily,
        familyArgumentType: metadata.familyArgumentType,
        hasMutation: mutation != null,
        mutationLabel: mutation?.label,
        mutationLabelType: mutation?.labelType,
        mutationKeyType: mutation?.keyType,
      );
      if (!_admit(facts)) return;
      final riverpod = <String, Object?>{
        'kind': category.kind,
        ...metadata.toAttrs(),
        if (mutation != null) 'mutation': mutation.toAttrs(),
      };
      _emit(category: category, riverpod: riverpod);
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
  }

  _ProviderMetadata _providerMetadata(ProviderObserverContext context) {
    final provider = context.provider;
    final containerId = _containerId(context.container);
    final providerId = _providerId(provider);
    final isFamily = provider.from != null;
    return _ProviderMetadata(
      containerId: containerId,
      providerId: providerId,
      providerType: riverpodRuntimeType(provider),
      providerName: provider.name,
      isFamily: isFamily,
      familyArgumentType: isFamily
          ? riverpodRuntimeType(provider.argument)
          : null,
    );
  }

  RiverpodMutationSummary? _contextMutationSummary(
    ProviderObserverContext context,
  ) {
    try {
      final mutation = context.mutation;
      if (mutation == null) return null;
      return riverpodMutationSummary(label: mutation.label, key: mutation.key);
    } catch (error, stackTrace) {
      _report(error, stackTrace);
      return null;
    }
  }

  Map<String, Object?> _valueAttrs({
    required String prefix,
    required RiverpodValueSummary summary,
    required Object? value,
  }) {
    final attrs = <String, Object?>{'${prefix}_type': summary.type};
    final phase = summary.asyncPhase;
    if (phase != null) {
      attrs['${prefix}_async_phase'] = phase.value;
      if (summary.asyncErrorType != null) {
        attrs['${prefix}_async_error_type'] = summary.asyncErrorType;
      }
      if (summary.asyncErrorCategory != null) {
        attrs['${prefix}_async_error_category'] =
            summary.asyncErrorCategory!.value;
      }
    }
    if (_debug) {
      _addDebugPreview(attrs, prefix: prefix, summary: summary, value: value);
    }
    return attrs;
  }

  void _addDebugPreview(
    Map<String, Object?> attrs, {
    required String prefix,
    required RiverpodValueSummary summary,
    required Object? value,
  }) {
    final phase = summary.asyncPhase;
    if (phase == RiverpodAsyncPhase.loading) {
      // Loading phases carry no payload preview.
      return;
    }
    if (phase == RiverpodAsyncPhase.error) {
      if (value is! AsyncError) return;
      final error = value.error;
      final stackTrace = value.stackTrace;
      final message = _sanitizeErrorMessage(error, stackTrace);
      if (message == null) return;
      _addEncodedPreview(attrs, '${prefix}_async_message_preview', message);
      return;
    }
    if (phase == RiverpodAsyncPhase.data) {
      if (value is! AsyncValue) return;
      _addEncodedPreview(attrs, '${prefix}_preview', value.value);
      return;
    }
    _addEncodedPreview(attrs, '${prefix}_preview', value);
  }

  void _addEncodedPreview(
    Map<String, Object?> attrs,
    String key,
    Object? value,
  ) {
    final encoder = _encoder;
    if (encoder == null) return;
    final result = encoder.tryEncode(value);
    if (result.succeeded) {
      attrs[key] = result.value;
      return;
    }
    _report(
      result.error ?? StateError('encoding failed'),
      result.stackTrace ?? StackTrace.empty,
    );
  }

  Map<String, Object?> _errorAttrs(Object error, StackTrace stackTrace) {
    final attrs = <String, Object?>{
      'type': riverpodRuntimeType(error),
      'category': riverpodErrorCategory(error).value,
    };
    if (_debug) {
      final message = _sanitizeErrorMessage(error, stackTrace);
      if (message != null) {
        final encoder = _encoder;
        if (encoder != null) {
          final result = encoder.tryEncode(message);
          if (result.succeeded) {
            attrs['message_preview'] = result.value;
          } else {
            _report(
              result.error ?? StateError('encoding failed'),
              result.stackTrace ?? StackTrace.empty,
            );
          }
        }
      }
    }
    return attrs;
  }

  String? _sanitizeErrorMessage(Object error, StackTrace stackTrace) {
    final sanitizer = _errorMessageSanitizer;
    if (sanitizer == null) return null;
    try {
      return sanitizer(error, stackTrace);
    } catch (error, stackTrace) {
      _report(error, stackTrace);
      return null;
    }
  }

  bool _admit(RiverpodLogFacts facts) {
    final filter = _filter;
    if (filter == null) return true;
    try {
      return filter(facts);
    } catch (error, stackTrace) {
      _report(error, stackTrace);
      return false;
    }
  }

  void _emit({
    required RiverpodLogCategory category,
    required Map<String, Object?> riverpod,
    StackTrace? stackTrace,
  }) {
    try {
      _logger.log(
        category.level,
        category.message,
        attrs: <String, Object?>{'riverpod': riverpod},
        stackTrace: _debug ? stackTrace : null,
      );
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
  }

  String _containerId(ProviderContainer container) {
    try {
      final existing = _containerIds[container];
      if (existing != null) return existing;
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
    final id = _generateId(_containerIdGenerator, 'container');
    try {
      _containerIds[container] = id;
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
    return id;
  }

  String _providerId(ProviderBase<Object?> provider) {
    try {
      final existing = _providerIds[provider];
      if (existing != null) return existing;
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
    final id = _generateId(_providerIdGenerator, 'provider');
    try {
      _providerIds[provider] = id;
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
    return id;
  }

  String _generateId(RiverpodIdGenerator generator, String prefix) {
    try {
      return generator();
    } catch (error, stackTrace) {
      _report(error, stackTrace);
    }
    try {
      return prefix == 'container'
          ? defaultRiverpodContainerIdGenerator()
          : defaultRiverpodProviderIdGenerator();
    } catch (error, stackTrace) {
      _report(error, stackTrace);
      return '$prefix-fallback-${_fallbackIdCounter++}';
    }
  }

  void _report(Object error, StackTrace stackTrace) {
    final reporter = _onError;
    if (reporter == null) return;
    try {
      reporter(error, stackTrace);
    } catch (_) {
      // Reporter failures are contained.
    }
  }
}

final class _ProviderMetadata {
  const _ProviderMetadata({
    required this.containerId,
    required this.providerId,
    required this.providerType,
    required this.providerName,
    required this.isFamily,
    required this.familyArgumentType,
  });

  final String containerId;
  final String providerId;
  final String? providerType;
  final String? providerName;
  final bool isFamily;
  final String? familyArgumentType;

  Map<String, Object?> toAttrs() => <String, Object?>{
    'container_id': containerId,
    'provider_id': providerId,
    if (providerType != null) 'provider_type': providerType,
    if (providerName != null) 'provider_name': providerName,
    'family': isFamily,
    if (familyArgumentType != null) 'family_argument_type': familyArgumentType,
  };
}
