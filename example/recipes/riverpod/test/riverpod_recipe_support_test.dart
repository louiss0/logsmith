import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith_recipe_riverpod/riverpod_recipe_support.dart';
import 'package:riverpod/riverpod.dart';
import 'package:test/test.dart';

final class _ThrowingLabel {
  @override
  String toString() => throw StateError('label toString must not be called');
}

final class _UnknownFailure {
  @override
  String toString() => throw StateError('failure toString must not be called');
}

void main() {
  group('RiverpodCategoryMask', () {
    test('all includes every stable and mutation category', () {
      const mask = RiverpodCategoryMask.all();
      for (final category in RiverpodLogCategory.values) {
        expect(mask.includes(category), isTrue, reason: category.kind);
      }
    });

    test('none includes no category', () {
      const mask = RiverpodCategoryMask.none();
      for (final category in RiverpodLogCategory.values) {
        expect(mask.includes(category), isFalse, reason: category.kind);
      }
    });

    test('only includes exactly the selected categories', () {
      final mask = RiverpodCategoryMask.only({
        RiverpodLogCategory.containerCreate,
        RiverpodLogCategory.providerFail,
      });
      expect(mask.includes(RiverpodLogCategory.containerCreate), isTrue);
      expect(mask.includes(RiverpodLogCategory.providerFail), isTrue);
      expect(mask.includes(RiverpodLogCategory.providerAdd), isFalse);
      expect(mask.includes(RiverpodLogCategory.mutationStart), isFalse);
    });

    test('excluding removes exactly the selected categories', () {
      final mask = RiverpodCategoryMask.excluding({
        RiverpodLogCategory.providerUpdate,
        RiverpodLogCategory.mutationError,
      });
      expect(mask.includes(RiverpodLogCategory.providerUpdate), isFalse);
      expect(mask.includes(RiverpodLogCategory.mutationError), isFalse);
      expect(mask.includes(RiverpodLogCategory.providerAdd), isTrue);
      expect(mask.includes(RiverpodLogCategory.containerDispose), isTrue);
    });

    test('equality is bitmask equality', () {
      final a = RiverpodCategoryMask.only({RiverpodLogCategory.providerAdd});
      final b = RiverpodCategoryMask.only({RiverpodLogCategory.providerAdd});
      final c = RiverpodCategoryMask.only({RiverpodLogCategory.providerFail});
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(equals(c)));
    });
  });

  group('category policy', () {
    test('maps severity exactly as specified', () {
      expect(RiverpodLogCategory.containerCreate.level, Level.info);
      expect(RiverpodLogCategory.containerDispose.level, Level.info);
      expect(RiverpodLogCategory.providerAdd.level, Level.debug);
      expect(RiverpodLogCategory.providerUpdate.level, Level.debug);
      expect(RiverpodLogCategory.providerDispose.level, Level.debug);
      expect(RiverpodLogCategory.providerUnmount.level, Level.debug);
      expect(RiverpodLogCategory.providerFail.level, Level.error);
      expect(RiverpodLogCategory.mutationStart.level, Level.debug);
      expect(RiverpodLogCategory.mutationSuccess.level, Level.debug);
      expect(RiverpodLogCategory.mutationReset.level, Level.debug);
      expect(RiverpodLogCategory.mutationError.level, Level.error);
    });

    test('uses fixed low-cardinality phrases', () {
      final messages = {
        for (final category in RiverpodLogCategory.values)
          category: category.message,
      };
      expect(messages.values.toSet().length, RiverpodLogCategory.values.length);
      for (final message in messages.values) {
        expect(message, startsWith('riverpod '));
      }
      expect(
        RiverpodLogCategory.providerFail.message,
        'riverpod provider failed',
      );
      expect(
        RiverpodLogCategory.providerDispose.message,
        'riverpod provider disposed',
      );
      expect(
        RiverpodLogCategory.providerUnmount.message,
        'riverpod provider unmounted',
      );
    });
  });

  group('RiverpodValueSummary', () {
    test('describes plain runtime types without toString', () {
      final summary = RiverpodValueSummary.of(_ThrowingLabel());
      expect(summary.type, '_ThrowingLabel');
      expect(summary.asyncPhase, isNull);
      expect(summary.asyncErrorType, isNull);
      expect(summary.asyncErrorCategory, isNull);
    });

    test('describes null as the Null runtime type', () {
      final summary = RiverpodValueSummary.of(null);
      expect(summary.type, 'Null');
      expect(summary.asyncPhase, isNull);
    });

    test('recognizes AsyncValue phases', () {
      final loading = RiverpodValueSummary.of(const AsyncLoading<int>());
      expect(loading.asyncPhase, RiverpodAsyncPhase.loading);
      expect(loading.type, 'AsyncLoading<int>');

      final data = RiverpodValueSummary.of(const AsyncData<int>(42));
      expect(data.asyncPhase, RiverpodAsyncPhase.data);
      expect(data.type, 'AsyncData<int>');
      expect(data.asyncErrorType, isNull);

      final error = RiverpodValueSummary.of(
        AsyncError<int>(StateError('boom'), StackTrace.empty),
      );
      expect(error.asyncPhase, RiverpodAsyncPhase.error);
      expect(error.type, 'AsyncError<int>');
      expect(error.asyncErrorType, 'StateError');
      expect(error.asyncErrorCategory, RiverpodErrorCategory.error);
    });
  });

  group('riverpodErrorCategory', () {
    test('classifies Error, Exception, and unknown thrown objects', () {
      expect(
        riverpodErrorCategory(StateError('x')),
        RiverpodErrorCategory.error,
      );
      expect(
        riverpodErrorCategory(const FormatException('x')),
        RiverpodErrorCategory.exception,
      );
      expect(
        riverpodErrorCategory(_UnknownFailure()),
        RiverpodErrorCategory.unknown,
      );
    });
  });

  group('riverpodMutationSummary', () {
    test('logs string labels and key runtime types only', () {
      final summary = riverpodMutationSummary(label: 'save', key: 'raw-key');
      expect(summary.label, 'save');
      expect(summary.labelType, isNull);
      expect(summary.keyType, 'String');
      expect(summary.toAttrs(), {'label': 'save', 'key_type': 'String'});
    });

    test('keeps non-string labels type-only without toString', () {
      final summary = riverpodMutationSummary(label: _ThrowingLabel(), key: 7);
      expect(summary.label, isNull);
      expect(summary.labelType, '_ThrowingLabel');
      expect(summary.keyType, 'int');
      expect(summary.toAttrs(), {
        'label_type': '_ThrowingLabel',
        'key_type': 'int',
      });
    });

    test('omits absent label and key metadata', () {
      final summary = riverpodMutationSummary(label: null, key: null);
      expect(summary.label, isNull);
      expect(summary.labelType, isNull);
      expect(summary.keyType, isNull);
      expect(summary.toAttrs(), isEmpty);
    });
  });

  group('default ID generators', () {
    test('produce prefixed opaque process-local values', () {
      final containerId = defaultRiverpodContainerIdGenerator();
      final providerId = defaultRiverpodProviderIdGenerator();
      expect(containerId, startsWith('container-'));
      expect(providerId, startsWith('provider-'));
      expect(defaultRiverpodContainerIdGenerator(), isNot(equals(containerId)));
      expect(defaultRiverpodProviderIdGenerator(), isNot(equals(providerId)));
    });
  });
}
