import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith_recipe_riverpod/experimental_mutation_logging_observer.dart';
import 'package:logsmith_recipe_riverpod/logsmith_recipe_riverpod.dart';
import 'package:riverpod/experimental/mutation.dart';
import 'package:riverpod/riverpod.dart';
import 'package:test/test.dart';

final class _NoToStringLabel {
  @override
  String toString() => throw StateError('label toString must not be called');
}

final class _NoToStringKey {
  @override
  String toString() => throw StateError('key toString must not be called');
}

final class _MutationRecording {
  _MutationRecording({
    RiverpodCategoryMask categories = const RiverpodCategoryMask.all(),
    RiverpodLogFilter? filter,
    RiverpodIdGenerator? containerIdGenerator,
    RiverpodIdGenerator? providerIdGenerator,
    RiverpodErrorReporter? onError,
  }) {
    logger = CallbackLogger((record) => records.add(record));
    observer = ExperimentalMutationLoggingObserver(
      logger: logger,
      categories: categories,
      filter: filter,
      containerIdGenerator: containerIdGenerator ?? _nextContainerId,
      providerIdGenerator: providerIdGenerator ?? _nextProviderId,
      onError: onError,
    );
  }

  final List<Record> records = [];
  late final CallbackLogger logger;
  late final ExperimentalMutationLoggingObserver observer;
  int _containerCounter = 0;
  int _providerCounter = 0;

  String _nextContainerId() => 'container-${++_containerCounter}';
  String _nextProviderId() => 'provider-${++_providerCounter}';

  ProviderContainer createContainer({List<ProviderObserver>? extra}) =>
      ProviderContainer(observers: [observer, ...?extra]);

  List<Record> whereKind(String kind) => records
      .where((record) => _riverpod(record)['kind'] == kind)
      .toList(growable: false);
}

Map<String, Object?> _riverpod(Record record) {
  final attrs = record.attrs['riverpod'];
  return (attrs as Map).cast<String, Object?>();
}

void main() {
  group('experimental mutation lifecycle', () {
    test(
      'start, success, and reset are debug records with mutation metadata',
      () async {
        final recording = _MutationRecording();
        final container = recording.createContainer();
        final mutation = Mutation<int>(label: 'save');

        final result = await mutation.run(container, (tsx) async => 42);
        expect(result, 42);
        mutation.reset(container);

        expect(recording.records.map((record) => _riverpod(record)['kind']), [
          'mutation_start',
          'mutation_success',
          'mutation_reset',
        ]);

        final start = recording.whereKind('mutation_start').single;
        expect(start.level, Level.debug);
        expect(start.message, 'riverpod mutation started');
        final startAttrs = _riverpod(start);
        expect(startAttrs['container_id'], 'container-1');
        expect(startAttrs['provider_id'], isNotEmpty);
        expect(startAttrs['mutation'], {'label': 'save'});
        expect(startAttrs.containsKey('provider_type'), isFalse);
        expect(startAttrs.containsKey('provider_name'), isFalse);
        expect(startAttrs.containsKey('family'), isFalse);
        expect(startAttrs.containsKey('result_type'), isFalse);
        expect(startAttrs.containsKey('error'), isFalse);

        final success = recording.whereKind('mutation_success').single;
        expect(success.level, Level.debug);
        expect(success.message, 'riverpod mutation succeeded');
        final successAttrs = _riverpod(success);
        expect(successAttrs['provider_id'], startAttrs['provider_id']);
        expect(successAttrs['mutation'], {'label': 'save'});
        expect(successAttrs['result_type'], 'int');
        expect(successAttrs.containsKey('result_preview'), isFalse);
        expect(success.error, isNull);
        expect(success.stackTrace, isNull);

        final reset = recording.whereKind('mutation_reset').single;
        expect(reset.level, Level.debug);
        expect(reset.message, 'riverpod mutation reset');
        final resetAttrs = _riverpod(reset);
        expect(resetAttrs['provider_id'], startAttrs['provider_id']);
        expect(resetAttrs['mutation'], {'label': 'save'});
        expect(resetAttrs.containsKey('result_type'), isFalse);
        expect(reset.error, isNull);
        expect(reset.stackTrace, isNull);

        container.dispose();
      },
    );

    test(
      'mutation error is an error record with typed error facts only',
      () async {
        final recording = _MutationRecording();
        final container = recording.createContainer();
        final mutation = Mutation<int>(label: 'save');

        await expectLater(
          mutation.run(
            container,
            (tsx) async => throw StateError('raw mutation boom'),
          ),
          throwsA(isA<StateError>()),
        );

        expect(recording.records.map((record) => _riverpod(record)['kind']), [
          'mutation_start',
          'mutation_error',
        ]);

        final failure = recording.whereKind('mutation_error').single;
        expect(failure.level, Level.error);
        expect(failure.message, 'riverpod mutation failed');
        final attrs = _riverpod(failure);
        expect(attrs['mutation'], {'label': 'save'});
        expect(attrs['error'], {'type': 'StateError', 'category': 'error'});
        expect(attrs.containsKey('message_preview'), isFalse);
        expect(failure.error, isNull);
        expect(failure.stackTrace, isNull);
        expect(failure.attrs.toString(), isNot(contains('raw mutation boom')));

        container.dispose();
      },
    );

    test(
      'keyed and non-string labels stay type-only without toString',
      () async {
        final recording = _MutationRecording();
        final container = recording.createContainer();
        final base = Mutation<int>(label: 'delete');
        final keyed = base(_NoToStringKey());

        await keyed.run(container, (tsx) async => 1);

        final start = recording.whereKind('mutation_start').single;
        final startAttrs = _riverpod(start);
        expect(startAttrs['mutation'], {
          'label': 'delete',
          'key_type': '_NoToStringKey',
        });
        expect(startAttrs.toString(), isNot(contains('label toString')));
        expect(startAttrs.toString(), isNot(contains('key toString')));

        final nonString = Mutation<int>(label: _NoToStringLabel());
        await nonString.run(container, (tsx) async => 2);

        final nonStringStart = recording.whereKind('mutation_start').last;
        expect(_riverpod(nonStringStart)['mutation'], {
          'label_type': '_NoToStringLabel',
        });

        container.dispose();
      },
    );

    test('mutation result exposes AsyncValue phase metadata only', () async {
      final recording = _MutationRecording();
      final container = recording.createContainer();

      final dataMutation = Mutation<AsyncValue<int>>(label: 'data');
      await dataMutation.run(container, (tsx) async => const AsyncData<int>(5));
      final dataSuccess = recording.whereKind('mutation_success').single;
      final dataAttrs = _riverpod(dataSuccess);
      expect(dataAttrs['result_type'], 'AsyncData<int>');
      expect(dataAttrs['result_async_phase'], 'data');
      expect(dataAttrs.containsKey('result_preview'), isFalse);

      final errorMutation = Mutation<AsyncValue<int>>(label: 'error');
      await errorMutation.run(
        container,
        (tsx) async => AsyncError<int>(
          StateError('raw async result boom'),
          StackTrace.empty,
        ),
      );
      final errorSuccess = recording.whereKind('mutation_success').last;
      expect(errorSuccess.level, Level.debug);
      final errorAttrs = _riverpod(errorSuccess);
      expect(errorAttrs['result_type'], 'AsyncError<int>');
      expect(errorAttrs['result_async_phase'], 'error');
      expect(errorAttrs['result_async_error_type'], 'StateError');
      expect(errorAttrs['result_async_error_category'], 'error');
      expect(errorAttrs.containsKey('result_preview'), isFalse);
      expect(
        errorSuccess.attrs.toString(),
        isNot(contains('raw async result boom')),
      );

      container.dispose();
    });

    test('mutation observer emits only mutation categories', () async {
      final recording = _MutationRecording();
      final container = recording.createContainer();
      final provider = Provider<int>((ref) => 1, name: 'value');
      expect(container.read(provider), 1);

      final mutation = Mutation<int>(label: 'save');
      await mutation.run(container, (tsx) async => 1);

      expect(recording.whereKind('provider_add'), isEmpty);
      expect(recording.whereKind('container_create'), isEmpty);
      expect(recording.records, isNotEmpty);

      container.dispose();
    });
  });

  group('mutation filtering and containment', () {
    test('category mask and predicate control mutation events', () async {
      final seen = <RiverpodLogFacts>[];
      final recording = _MutationRecording(
        categories: RiverpodCategoryMask.excluding({
          RiverpodLogCategory.mutationStart,
        }),
        filter: (facts) {
          seen.add(facts);
          return facts.category != RiverpodLogCategory.mutationReset;
        },
      );
      final container = recording.createContainer();
      final mutation = Mutation<int>(label: 'save');

      await mutation.run(container, (tsx) async => 3);
      mutation.reset(container);

      expect(recording.whereKind('mutation_start'), isEmpty);
      expect(recording.whereKind('mutation_success'), hasLength(1));
      expect(recording.whereKind('mutation_reset'), isEmpty);

      final successFacts = seen.firstWhere(
        (facts) => facts.category == RiverpodLogCategory.mutationSuccess,
      );
      expect(successFacts.kind, 'mutation_success');
      expect(successFacts.containerId, 'container-1');
      expect(successFacts.providerId, isNotEmpty);
      expect(successFacts.hasMutation, isTrue);
      expect(successFacts.mutationLabel, 'save');
      expect(successFacts.result?.type, 'int');
      expect(successFacts.errorType, isNull);

      container.dispose();
    });

    test(
      'predicate failure suppresses mutation records and never propagates',
      () async {
        final errors = <Object>[];
        final recording = _MutationRecording(
          filter: (facts) => throw StateError('mutation predicate failure'),
          onError: (error, stackTrace) => errors.add(error),
        );
        final container = recording.createContainer();
        final mutation = Mutation<int>(label: 'save');

        final result = await mutation.run(container, (tsx) async => 9);
        expect(result, 9);
        expect(recording.records, isEmpty);
        expect(errors, isNotEmpty);

        container.dispose();
      },
    );

    test('logging failures never alter mutation results', () async {
      final errors = <Object>[];
      final observer = ExperimentalMutationLoggingObserver(
        logger: const _ThrowingLogger(),
        onError: (error, stackTrace) => errors.add(error),
      );
      final container = ProviderContainer(observers: [observer]);
      final mutation = Mutation<int>(label: 'save');

      final result = await mutation.run(container, (tsx) async => 11);
      expect(result, 11);
      expect(errors, isNotEmpty);

      await expectLater(
        Mutation<int>(label: 'fail')
            .run(container, (tsx) async => throw StateError('raw boom')),
        throwsA(isA<StateError>()),
      );

      expect(() => container.dispose(), returnsNormally);
    });

    test('ID generation failures are contained with fallback IDs', () async {
      final records = <Record>[];
      final errors = <Object>[];
      final observer = ExperimentalMutationLoggingObserver(
        logger: CallbackLogger(records.add),
        containerIdGenerator: () => throw StateError('container id failure'),
        providerIdGenerator: () => throw StateError('provider id failure'),
        onError: (error, stackTrace) => errors.add(error),
      );
      final container = ProviderContainer(observers: [observer]);
      final mutation = Mutation<int>(label: 'save');

      await mutation.run(container, (tsx) async => 1);

      expect(errors.length, greaterThanOrEqualTo(2));
      final start = records.firstWhere(
        (record) => _riverpod(record)['kind'] == 'mutation_start',
      );
      final attrs = _riverpod(start);
      expect(attrs['container_id'], startsWith('container-'));
      expect(attrs['provider_id'], startsWith('provider-'));

      container.dispose();
    });
  });

  group('mutation context correlation', () {
    test(
      'provider events caused by a mutation carry mutation metadata',
      () async {
        final stableRecords = <Record>[];
        final mutationRecords = <Record>[];
        final stableObserver = RiverpodLoggingObserver(
          logger: CallbackLogger(stableRecords.add),
          containerIdGenerator: () => 'container-1',
          providerIdGenerator: () => 'provider-1',
        );
        final mutationObserver = ExperimentalMutationLoggingObserver(
          logger: CallbackLogger(mutationRecords.add),
          containerIdGenerator: () => 'container-1',
          providerIdGenerator: () => 'provider-2',
        );
        final container = ProviderContainer(
          observers: [stableObserver, mutationObserver],
        );
        final provider = NotifierProvider<MutationCounter, int>(
          MutationCounter.new,
          name: 'counter',
        );
        final subscription = container.listen(provider, (_, __) {});

        final mutation = Mutation<int>(label: 'increment');
        await mutation.run(container, (tsx) async {
          container.read(provider.notifier).increment();
          return 1;
        });

        final update = stableRecords
            .where((record) => _riverpod(record)['kind'] == 'provider_update')
            .single;
        final updateAttrs = _riverpod(update);
        expect(updateAttrs['mutation'], {'label': 'increment'});

        final mutationKinds = [
          for (final record in mutationRecords) _riverpod(record)['kind'],
        ];
        expect(mutationKinds, ['mutation_start', 'mutation_success']);

        subscription.close();
        container.dispose();
      },
    );
  });
}

class MutationCounter extends Notifier<int> {
  @override
  int build() => 0;

  void increment() => state = state + 1;
}

final class _ThrowingLogger extends Logger {
  const _ThrowingLogger();

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) => throw StateError('logger failure');

  @override
  Logger withAttrs(Map<String, Object?> attrs) => this;
}
