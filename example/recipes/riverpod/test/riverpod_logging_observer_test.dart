import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith_recipe_riverpod/logsmith_recipe_riverpod.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:riverpod/riverpod.dart';
import 'package:test/test.dart';

final class _Recording {
  _Recording({
    RiverpodCategoryMask categories = const RiverpodCategoryMask.all(),
    RiverpodLogFilter? filter,
    RiverpodIdGenerator? containerIdGenerator,
    RiverpodIdGenerator? providerIdGenerator,
    RiverpodErrorReporter? onError,
  }) {
    logger = CallbackLogger((record) => records.add(record));
    observer = RiverpodLoggingObserver(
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
  late final RiverpodLoggingObserver observer;
  int _containerCounter = 0;
  int _providerCounter = 0;

  String _nextContainerId() => 'container-${++_containerCounter}';
  String _nextProviderId() => 'provider-${++_providerCounter}';

  ProviderContainer createContainer({
    ProviderContainer? parent,
    List<Override> overrides = const [],
    List<ProviderObserver>? extraObservers,
    bool installObserver = true,
  }) {
    final explicit = <ProviderObserver>[
      if (installObserver && parent == null) observer,
      ...?extraObservers,
    ];
    return ProviderContainer(
      parent: parent,
      overrides: overrides,
      observers: explicit.isEmpty ? null : explicit,
    );
  }

  List<Record> whereKind(String kind) => records
      .where((record) => _riverpod(record)['kind'] == kind)
      .toList(growable: false);
}

Map<String, Object?> _riverpod(Record record) {
  final attrs = record.attrs['riverpod'];
  return (attrs as Map).cast<String, Object?>();
}

void main() {
  group('stable lifecycle', () {
    test('container create and dispose are info records with container_id', () {
      final recording = _Recording();
      final container = recording.createContainer();

      expect(recording.records, hasLength(1));
      final created = recording.records.single;
      expect(created.level, Level.info);
      expect(created.message, 'riverpod container created');
      final attrs = _riverpod(created);
      expect(attrs['kind'], 'container_create');
      expect(attrs['container_id'], 'container-1');
      expect(attrs.containsKey('provider_id'), isFalse);

      container.dispose();
      expect(recording.records, hasLength(2));
      final disposed = recording.records.last;
      expect(disposed.level, Level.info);
      expect(disposed.message, 'riverpod container disposed');
      final disposedAttrs = _riverpod(disposed);
      expect(disposedAttrs['kind'], 'container_dispose');
      expect(disposedAttrs['container_id'], 'container-1');
    });

    test(
      'provider add/update/fail records use the fixed schema and severity',
      () {
        final recording = _Recording();
        final container = recording.createContainer();
        final valueProvider = Provider<int>((ref) => 1, name: 'value');
        final counterProvider = NotifierProvider<Counter, int>(
          Counter.new,
          name: 'counter',
        );
        final failingProvider = Provider<int>(
          (ref) => throw StateError('raw boom message'),
          name: 'failing',
        );

        expect(container.read(valueProvider), 1);
        final subscription = container.listen(counterProvider, (_, __) {});
        container.read(counterProvider.notifier).increment();
        expect(() => container.read(failingProvider), throwsA(anything));

        final added = recording.whereKind('provider_add');
        expect(added, hasLength(3));

        final valueAdd = added.first;
        expect(valueAdd.level, Level.debug);
        expect(valueAdd.message, 'riverpod provider added');
        final valueAttrs = _riverpod(valueAdd);
        expect(valueAttrs['container_id'], 'container-1');
        expect(valueAttrs['provider_id'], isNotEmpty);
        expect(valueAttrs['provider_type'], 'Provider<int>');
        expect(valueAttrs['provider_name'], 'value');
        expect(valueAttrs['family'], isFalse);
        expect(valueAttrs.containsKey('family_argument_type'), isFalse);
        expect(valueAttrs['value_type'], 'int');
        expect(valueAttrs.containsKey('value_preview'), isFalse);
        expect(valueAdd.error, isNull);
        expect(valueAdd.stackTrace, isNull);

        final updates = recording.whereKind('provider_update');
        expect(updates, hasLength(1));
        final update = updates.single;
        expect(update.level, Level.debug);
        expect(update.message, 'riverpod provider updated');
        final updateAttrs = _riverpod(update);
        expect(updateAttrs['provider_name'], 'counter');
        expect(updateAttrs['previous_type'], 'int');
        expect(updateAttrs['new_type'], 'int');
        expect(updateAttrs.containsKey('previous_preview'), isFalse);
        expect(updateAttrs.containsKey('new_preview'), isFalse);
        expect(update.error, isNull);
        expect(update.stackTrace, isNull);

        final failures = recording.whereKind('provider_fail');
        expect(failures, hasLength(1));
        final failure = failures.single;
        expect(failure.level, Level.error);
        expect(failure.message, 'riverpod provider failed');
        final failureAttrs = _riverpod(failure);
        expect(failureAttrs['provider_name'], 'failing');
        expect(failureAttrs['error'], {
          'type': 'StateError',
          'category': 'error',
        });
        expect(failure.error, isNull);
        expect(failure.stackTrace, isNull);
        expect(failure.attrs.toString(), isNot(contains('raw boom message')));

        final failingAdd = added.last;
        expect(_riverpod(failingAdd)['value_type'], 'Null');

        subscription.close();
        container.dispose();
      },
    );

    test('dispose and unmount remain distinct truthful events', () async {
      final recording = _Recording();
      final container = recording.createContainer();
      final autoProvider = Provider.autoDispose<int>((ref) => 1, name: 'auto');
      final subscription = container.listen(autoProvider, (_, __) {});
      subscription.close();
      await container.pump();

      final dispose = recording.whereKind('provider_dispose');
      final unmount = recording.whereKind('provider_unmount');
      expect(dispose, hasLength(1));
      expect(unmount, hasLength(1));
      expect(dispose.single.level, Level.debug);
      expect(dispose.single.message, 'riverpod provider disposed');
      expect(unmount.single.level, Level.debug);
      expect(unmount.single.message, 'riverpod provider unmounted');
      final disposeAttrs = _riverpod(dispose.single);
      final unmountAttrs = _riverpod(unmount.single);
      expect(disposeAttrs['provider_name'], 'auto');
      expect(unmountAttrs['provider_name'], 'auto');
      expect(disposeAttrs['provider_id'], unmountAttrs['provider_id']);
      expect(disposeAttrs['container_id'], unmountAttrs['container_id']);
      expect(dispose.single.error, isNull);
      expect(unmount.single.error, isNull);

      container.dispose();
    });

    test('container disposal emits provider dispose and unmount before container dispose', () {
      final recording = _Recording();
      final container = recording.createContainer();
      final provider = Provider<int>((ref) => 1, name: 'kept');
      container.read(provider);
      recording.records.clear();

      container.dispose();

      final kinds = [
        for (final record in recording.records) _riverpod(record)['kind'],
      ];
      expect(kinds, [
        'provider_dispose',
        'provider_unmount',
        'container_dispose',
      ]);
    });
  });

  group('async values and error ownership', () {
    test(
      'AsyncValue phases are recognized and AsyncData has no error detail',
      () async {
        final recording = _Recording();
        final container = recording.createContainer();
        final futureProvider = FutureProvider<int>(
          (ref) async => 7,
          name: 'future',
        );

        final subscription = container.listen(futureProvider, (_, __) {});
        await container.pump();

        final adds = recording.whereKind('provider_add');
        expect(adds, hasLength(1));
        final addAttrs = _riverpod(adds.single);
        expect(addAttrs['value_type'], 'AsyncLoading<int>');
        expect(addAttrs['value_async_phase'], 'loading');
        expect(addAttrs.containsKey('value_async_error_type'), isFalse);

        final updates = recording.whereKind('provider_update');
        expect(updates, hasLength(1));
        final update = updates.single;
        expect(update.level, Level.debug);
        final updateAttrs = _riverpod(update);
        expect(updateAttrs['previous_type'], 'AsyncLoading<int>');
        expect(updateAttrs['previous_async_phase'], 'loading');
        expect(updateAttrs['new_type'], 'AsyncData<int>');
        expect(updateAttrs['new_async_phase'], 'data');
        expect(updateAttrs.containsKey('new_async_error_type'), isFalse);
        expect(update.error, isNull);
        expect(update.stackTrace, isNull);
        expect(recording.whereKind('provider_fail'), isEmpty);

        subscription.close();
        container.dispose();
      },
    );

    test('AsyncError updates stay debug transitions while providerDidFail owns error detail', () async {
      final recording = _Recording();
      final container = recording.createContainer();
      final futureProvider = FutureProvider<int>(
        (ref) async => throw StateError('raw async boom'),
        name: 'futureFail',
      );

      final subscription = container.listen(
        futureProvider,
        (_, __) {},
        onError: (_, __) {},
      );
      await container.pump();

      final updates = recording.whereKind('provider_update');
      expect(updates, hasLength(1));
      final update = updates.single;
      expect(update.level, Level.debug);
      expect(update.message, 'riverpod provider updated');
      final updateAttrs = _riverpod(update);
      expect(updateAttrs['new_type'], 'AsyncError<int>');
      expect(updateAttrs['new_async_phase'], 'error');
      expect(updateAttrs['new_async_error_type'], 'StateError');
      expect(updateAttrs['new_async_error_category'], 'error');
      expect(update.error, isNull);
      expect(update.stackTrace, isNull);
      expect(update.attrs.toString(), isNot(contains('raw async boom')));

      final failures = recording.whereKind('provider_fail');
      expect(failures, hasLength(1));
      final failure = failures.single;
      expect(failure.level, Level.error);
      final failureAttrs = _riverpod(failure);
      expect(failureAttrs['error'], {
        'type': 'StateError',
        'category': 'error',
      });
      expect(failure.error, isNull);
      expect(failure.stackTrace, isNull);
      expect(failure.attrs.toString(), isNot(contains('raw async boom')));

      // No hidden causal deduplication: one async failure produces both a
      // state-transition update and a providerDidFail record.
      expect(updates, hasLength(1));
      expect(failures, hasLength(1));

      subscription.close();
      container.dispose();
    });
  });

  group('family metadata and identity', () {
    test('family presence and argument runtime type are metadata-only', () {
      final recording = _Recording();
      final container = recording.createContainer();
      final family = Provider.family<int, String>(
        (ref, argument) => argument.length,
        name: 'family',
      );

      expect(container.read(family('secret-argument-value')), 21);

      final add = recording.whereKind('provider_add').single;
      final attrs = _riverpod(add);
      expect(attrs['provider_type'], 'Provider<int>');
      expect(attrs['provider_name'], 'family');
      expect(attrs['family'], isTrue);
      expect(attrs['family_argument_type'], 'String');
      expect(attrs.containsKey('family_argument'), isFalse);
      expect(attrs.toString(), isNot(contains('secret-argument-value')));
      expect(attrs['value_type'], 'int');

      container.dispose();
    });

    test('same provider in parent and child keeps provider_id but differs by container_id', () {
      final recording = _Recording();
      final root = recording.createContainer();
      final provider = Provider<int>((ref) => 1, name: 'shared');
      final child = recording.createContainer(
        parent: root,
        overrides: [provider.overrideWithValue(2)],
      );

      expect(root.read(provider), 1);
      expect(child.read(provider), 2);

      final adds = recording.whereKind('provider_add');
      expect(adds, hasLength(2));
      final firstAttrs = _riverpod(adds[0]);
      final secondAttrs = _riverpod(adds[1]);
      expect(firstAttrs['provider_id'], secondAttrs['provider_id']);
      expect(firstAttrs['container_id'], isNot(secondAttrs['container_id']));
      expect(firstAttrs['container_id'], 'container-1');
      expect(secondAttrs['container_id'], 'container-2');
      for (final attrs in [firstAttrs, secondAttrs]) {
        expect(attrs.keys.where((key) => key.contains('generation')), isEmpty);
      }

      root.dispose();
    });

    test('root-only installation observes nested scopes without duplicate callbacks', () {
      final recording = _Recording();
      final root = recording.createContainer();
      final provider = Provider<int>((ref) => 1, name: 'childValue');
      final child = recording.createContainer(
        parent: root,
        overrides: [provider.overrideWithValue(2)],
      );

      expect(child.read(provider), 2);

      expect(recording.whereKind('container_create'), hasLength(2));
      final adds = recording.whereKind('provider_add');
      expect(adds, hasLength(1));
      expect(_riverpod(adds.single)['container_id'], 'container-2');

      root.dispose();
      expect(recording.whereKind('container_dispose'), hasLength(2));
      expect(recording.whereKind('provider_unmount'), hasLength(1));
    });

    test(
      'duplicate installation in a child scope duplicates child-owned events',
      () {
        final recording = _Recording();
        final root = recording.createContainer();
        final provider = Provider<int>((ref) => 1, name: 'duplicated');
        final child = ProviderContainer(
          parent: root,
          overrides: [provider.overrideWithValue(2)],
          observers: [recording.observer],
        );

        expect(child.read(provider), 2);

        final adds = recording.whereKind('provider_add');
        expect(adds, hasLength(2));
        expect(
          _riverpod(adds[0])['container_id'],
          _riverpod(adds[1])['container_id'],
        );
        expect(
          _riverpod(adds[0])['provider_id'],
          _riverpod(adds[1])['provider_id'],
        );

        root.dispose();
      },
    );

    test(
      'equal family provider instances and rebuilt providers keep their ID',
      () async {
        final recording = _Recording();
        final container = recording.createContainer();
        final autoProvider = Provider.autoDispose<int>(
          (ref) => 1,
          name: 'auto',
        );
        final subscription = container.listen(autoProvider, (_, __) {});
        subscription.close();
        await container.pump();
        expect(container.read(autoProvider), 1);

        final adds = recording.whereKind('provider_add');
        expect(adds, hasLength(2));
        expect(
          _riverpod(adds[0])['provider_id'],
          _riverpod(adds[1])['provider_id'],
        );

        final family = Provider.family<int, String>(
          (ref, argument) => argument.length,
          name: 'family',
        );
        final other = ProviderContainer(observers: [recording.observer]);
        expect(container.read(family('x')), 1);
        expect(other.read(family('x')), 1);
        final familyAdds = recording
            .whereKind('provider_add')
            .where((record) => _riverpod(record)['provider_name'] == 'family')
            .toList();
        expect(familyAdds, hasLength(2));
        expect(
          _riverpod(familyAdds[0])['provider_id'],
          _riverpod(familyAdds[1])['provider_id'],
        );
        expect(
          _riverpod(familyAdds[0])['container_id'],
          isNot(_riverpod(familyAdds[1])['container_id']),
        );

        container.dispose();
        other.dispose();
      },
    );
  });

  group('update suppression semantics', () {
    test('updateShouldNotify false suppresses observer updates', () {
      final recording = _Recording();
      final container = recording.createContainer();
      final provider = NotifierProvider<SuppressedNotifier, int>(
        SuppressedNotifier.new,
        name: 'suppressed',
      );
      final subscription = container.listen(provider, (_, __) {});
      expect(recording.whereKind('provider_update'), isEmpty);

      container.read(provider.notifier).set(1);
      expect(recording.whereKind('provider_update'), isEmpty);

      subscription.close();
      container.dispose();
    });

    test('same-value assignment does not emit an observer update', () {
      final recording = _Recording();
      final container = recording.createContainer();
      final provider = NotifierProvider<Counter, int>(
        Counter.new,
        name: 'counter',
      );
      final subscription = container.listen(provider, (_, __) {});
      container.read(provider.notifier).setSame();
      expect(recording.whereKind('provider_update'), isEmpty);

      subscription.close();
      container.dispose();
    });

    test(
      'mutable state plus notifyListeners emits a transition with equal types',
      () {
        final recording = _Recording();
        final container = recording.createContainer();
        final provider = NotifierProvider<MutableStateNotifier, List<int>>(
          MutableStateNotifier.new,
          name: 'mutable',
        );
        final subscription = container.listen(provider, (_, __) {});
        container.read(provider.notifier).addValue(1);

        final updates = recording.whereKind('provider_update');
        expect(updates, hasLength(1));
        final attrs = _riverpod(updates.single);
        expect(attrs['previous_type'], attrs['new_type']);
        expect(attrs['new_type'], contains('List<int>'));

        subscription.close();
        container.dispose();
      },
    );
  });

  group('category mask and predicate', () {
    test('category mask suppresses selected categories before any work', () {
      final recording = _Recording(
        categories: RiverpodCategoryMask.excluding({
          RiverpodLogCategory.providerUpdate,
          RiverpodLogCategory.containerDispose,
        }),
      );
      final container = recording.createContainer();
      final provider = NotifierProvider<Counter, int>(
        Counter.new,
        name: 'counter',
      );
      final subscription = container.listen(provider, (_, __) {});
      container.read(provider.notifier).increment();
      container.dispose();

      expect(recording.whereKind('provider_add'), hasLength(1));
      expect(recording.whereKind('provider_update'), isEmpty);
      expect(recording.whereKind('container_dispose'), isEmpty);
      expect(recording.whereKind('provider_dispose'), hasLength(1));
      expect(recording.whereKind('provider_unmount'), hasLength(1));
      subscription.close();
    });

    test('predicate sees safe facts and can suppress records', () {
      final recording = _Recording();
      final seen = <RiverpodLogFacts>[];
      final filtering = _Recording(
        filter: (facts) {
          seen.add(facts);
          return facts.category != RiverpodLogCategory.providerAdd;
        },
      );
      final container = filtering.createContainer();
      final provider = Provider<int>((ref) => 1, name: 'value');
      expect(container.read(provider), 1);
      expect(filtering.whereKind('provider_add'), isEmpty);
      expect(filtering.whereKind('container_create'), hasLength(1));

      final addFacts = seen.firstWhere(
        (facts) => facts.category == RiverpodLogCategory.providerAdd,
      );
      expect(addFacts.kind, 'provider_add');
      expect(addFacts.containerId, 'container-1');
      expect(addFacts.providerId, isNotEmpty);
      expect(addFacts.providerType, 'Provider<int>');
      expect(addFacts.providerName, 'value');
      expect(addFacts.isFamily, isFalse);
      expect(addFacts.value?.type, 'int');
      expect(addFacts.hasMutation, isFalse);
      expect(recording.records, isEmpty);

      container.dispose();
    });

    test('predicate failure suppresses the record and never propagates', () {
      final errors = <Object>[];
      final recording = _Recording(
        filter: (facts) => throw StateError('predicate failure'),
        onError: (error, stackTrace) => errors.add(error),
      );
      final container = recording.createContainer();
      final provider = Provider<int>((ref) => 1, name: 'value');

      expect(container.read(provider), 1);
      expect(recording.records, isEmpty);
      expect(errors, isNotEmpty);
      expect(errors.first, isA<StateError>());

      container.dispose();
    });
  });

  group('failure containment', () {
    test('logging failures never propagate into Riverpod', () {
      final errors = <Object>[];
      final observer = RiverpodLoggingObserver(
        logger: const _ThrowingLogger(),
        onError: (error, stackTrace) => errors.add(error),
      );
      final container = ProviderContainer(observers: [observer]);
      final provider = Provider<int>((ref) => 1, name: 'value');

      expect(container.read(provider), 1);
      expect(errors, isNotEmpty);
      expect(() => container.dispose(), returnsNormally);
    });

    test('ID generation failures are contained and use fallback IDs', () {
      final records = <Record>[];
      final errors = <Object>[];
      final logger = CallbackLogger(records.add);
      final observer = RiverpodLoggingObserver(
        logger: logger,
        containerIdGenerator: () => throw StateError('container id failure'),
        providerIdGenerator: () => throw StateError('provider id failure'),
        onError: (error, stackTrace) => errors.add(error),
      );
      final container = ProviderContainer(observers: [observer]);
      final provider = Provider<int>((ref) => 1, name: 'value');

      expect(container.read(provider), 1);
      expect(errors.length, greaterThanOrEqualTo(2));
      final containerRecord = records.firstWhere(
        (record) => _riverpod(record)['kind'] == 'container_create',
      );
      final providerRecord = records.firstWhere(
        (record) => _riverpod(record)['kind'] == 'provider_add',
      );
      expect(
        _riverpod(containerRecord)['container_id'],
        startsWith('container-'),
      );
      expect(_riverpod(providerRecord)['provider_id'], startsWith('provider-'));
      container.dispose();
    });

    test('error reporter failures are contained', () {
      final observer = RiverpodLoggingObserver(
        logger: const _ThrowingLogger(),
        onError: (error, stackTrace) => throw StateError('reporter failure'),
      );
      final container = ProviderContainer(observers: [observer]);
      final provider = Provider<int>((ref) => 1, name: 'value');

      expect(container.read(provider), 1);
      expect(() => container.dispose(), returnsNormally);
    });
  });
}

class Counter extends Notifier<int> {
  @override
  int build() => 0;

  void increment() => state = state + 1;

  void setSame() => state = state;
}

class SuppressedNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void set(int value) => state = value;

  @override
  bool updateShouldNotify(int previous, int next) => false;
}

class MutableStateNotifier extends Notifier<List<int>> {
  @override
  List<int> build() => <int>[];

  void addValue(int value) {
    state.add(value);
    ref.notifyListeners();
  }

  @override
  bool updateShouldNotify(List<int> previous, List<int> next) => false;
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
