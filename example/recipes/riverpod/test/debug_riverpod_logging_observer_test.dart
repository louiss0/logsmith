import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith_recipe_riverpod/logsmith_recipe_riverpod.dart';
import 'package:riverpod/riverpod.dart';
import 'package:test/test.dart';

final class _NoToString {
  @override
  String toString() => throw StateError('toString must not be called');
}

final class _ExplodingIterable extends Iterable<Object?> {
  @override
  Iterator<Object?> get iterator => throw StateError('iteration failure');
}

final class _DebugRecording {
  _DebugRecording({
    RiverpodCategoryMask categories = const RiverpodCategoryMask.all(),
    RiverpodLogFilter? filter,
    RiverpodErrorReporter? onError,
    DebugPayloadEncoder encoder = const DebugPayloadEncoder(),
    RiverpodErrorMessageSanitizer? errorMessageSanitizer,
    bool debug = true,
  }) {
    logger = CallbackLogger((record) => records.add(record));
    if (debug) {
      observer = DebugRiverpodLoggingObserver(
        logger: logger,
        categories: categories,
        filter: filter,
        containerIdGenerator: _nextContainerId,
        providerIdGenerator: _nextProviderId,
        onError: onError,
        encoder: encoder,
        errorMessageSanitizer: errorMessageSanitizer,
      );
    } else {
      observer = RiverpodLoggingObserver(
        logger: logger,
        categories: categories,
        filter: filter,
        containerIdGenerator: _nextContainerId,
        providerIdGenerator: _nextProviderId,
        onError: onError,
      );
    }
  }

  final List<Record> records = [];
  late final CallbackLogger logger;
  late final ProviderObserver observer;
  int _containerCounter = 0;
  int _providerCounter = 0;

  String _nextContainerId() => 'container-${++_containerCounter}';
  String _nextProviderId() => 'provider-${++_providerCounter}';

  ProviderContainer createContainer() =>
      ProviderContainer(observers: [observer]);

  List<Record> whereKind(String kind) => records
      .where((record) => _riverpod(record)['kind'] == kind)
      .toList(growable: false);
}

Map<String, Object?> _riverpod(Record record) {
  final attrs = record.attrs['riverpod'];
  return (attrs as Map).cast<String, Object?>();
}

Map<String, Object?> _map(Object? value) =>
    (value as Map).cast<String, Object?>();

void main() {
  group('debug value previews', () {
    test('encodes add and update values with redaction and type-only custom objects', () {
      final recording = _DebugRecording();
      final container = recording.createContainer();
      final provider = Provider<Map<String, Object?>>(
        (ref) => <String, Object?>{
          'authorization': 'Bearer super-secret-token',
          'nested': <String, Object?>{'password': 'hunter2', 'safe': 'visible'},
          'custom': _NoToString(),
        },
        name: 'profile',
      );

      container.read(provider);

      final add = recording.whereKind('provider_add').single;
      final attrs = _riverpod(add);
      expect(attrs['value_type'], '_Map<String, Object?>');
      final preview = _map(attrs['value_preview']);
      expect(preview['authorization'], '<redacted>');
      final nested = _map(preview['nested']);
      expect(nested['password'], '<redacted>');
      expect(nested['safe'], 'visible');
      expect(preview['custom'], '<_NoToString>');
      expect(attrs.toString(), isNot(contains('super-secret-token')));
      expect(attrs.toString(), isNot(contains('hunter2')));
      expect(add.error, isNull);
      expect(add.stackTrace, isNull);

      container.dispose();
    });

    test('encodes update previous and new values', () {
      final recording = _DebugRecording();
      final container = recording.createContainer();
      final provider = NotifierProvider<DebugCounter, int>(
        DebugCounter.new,
        name: 'counter',
      );
      final subscription = container.listen(provider, (_, __) {});
      container.read(provider.notifier).set(5);

      final update = recording.whereKind('provider_update').single;
      final attrs = _riverpod(update);
      expect(attrs['previous_preview'], 0);
      expect(attrs['new_preview'], 5);
      expect(attrs['previous_type'], 'int');
      expect(attrs['new_type'], 'int');

      subscription.close();
      container.dispose();
    });

    test('bounds long strings with the shared truncation marker', () {
      final recording = _DebugRecording();
      final container = recording.createContainer();
      final long = 'x' * 2000;
      final provider = Provider<String>((ref) => long, name: 'long');

      container.read(provider);

      final preview = _riverpod(
        recording.whereKind('provider_add').single,
      )['value_preview'];
      expect(preview, isA<String>());
      expect((preview as String).length, 1024);
      expect(preview, endsWith('<truncated>'));

      container.dispose();
    });

    test('normal observer never encodes or calls toString', () {
      final recording = _DebugRecording(debug: false);
      final container = recording.createContainer();
      final provider = Provider<Object>((ref) => _NoToString(), name: 'custom');

      container.read(provider);

      final attrs = _riverpod(recording.whereKind('provider_add').single);
      expect(attrs['value_type'], '_NoToString');
      expect(attrs.containsKey('value_preview'), isFalse);
      expect(attrs.toString(), isNot(contains('toString must not be called')));

      container.dispose();
    });
  });

  group('phase-aware AsyncValue debug encoding', () {
    test('loading has no payload and data encodes the inner value', () async {
      final recording = _DebugRecording();
      final container = recording.createContainer();
      final futureProvider = FutureProvider<Map<String, Object?>>(
        (ref) async => <String, Object?>{'token': 'secret-value', 'safe': 1},
        name: 'asyncData',
      );

      final subscription = container.listen(futureProvider, (_, __) {});
      await container.pump();

      final addAttrs = _riverpod(recording.whereKind('provider_add').single);
      expect(addAttrs['value_async_phase'], 'loading');
      expect(addAttrs.containsKey('value_preview'), isFalse);

      final update = recording.whereKind('provider_update').single;
      final updateAttrs = _riverpod(update);
      expect(updateAttrs['previous_async_phase'], 'loading');
      expect(updateAttrs.containsKey('previous_preview'), isFalse);
      expect(updateAttrs['new_async_phase'], 'data');
      final preview = _map(updateAttrs['new_preview']);
      expect(preview['token'], '<redacted>');
      expect(preview['safe'], 1);
      expect(update.attrs.toString(), isNot(contains('secret-value')));

      subscription.close();
      container.dispose();
    });

    test(
      'error phase omits payload and message preview without a sanitizer',
      () async {
        final recording = _DebugRecording();
        final container = recording.createContainer();
        final futureProvider = FutureProvider<int>(
          (ref) async => throw StateError('raw debug async boom'),
          name: 'asyncError',
        );

        final subscription = container.listen(
          futureProvider,
          (_, __) {},
          onError: (_, __) {},
        );
        await container.pump();

        final update = recording.whereKind('provider_update').single;
        final updateAttrs = _riverpod(update);
        expect(updateAttrs['new_async_phase'], 'error');
        expect(updateAttrs['new_async_error_type'], 'StateError');
        expect(updateAttrs['new_async_error_category'], 'error');
        expect(updateAttrs.containsKey('new_preview'), isFalse);
        expect(updateAttrs.containsKey('new_async_message_preview'), isFalse);
        expect(update.stackTrace, isNull);
        expect(
          update.attrs.toString(),
          isNot(contains('raw debug async boom')),
        );

        final failure = recording.whereKind('provider_fail').single;
        final failureAttrs = _riverpod(failure);
        expect(failureAttrs['error'], {
          'type': 'StateError',
          'category': 'error',
        });
        expect(failure.error, isNull);
        expect(failure.stackTrace, isNotNull);
        expect(
          failure.attrs.toString(),
          isNot(contains('raw debug async boom')),
        );
        expect(failure.stackTrace.toString(), isNotEmpty);
        expect(
          failure.stackTrace.toString(),
          isNot(contains('raw debug async boom')),
        );

        subscription.close();
        container.dispose();
      },
    );

    test(
      'sanitizer adds bounded message previews only where configured',
      () async {
        final sanitizerCalls = <Object>[];
        final recording = _DebugRecording(
          errorMessageSanitizer: (error, stackTrace) {
            sanitizerCalls.add(error);
            return 'sanitized: ${error.runtimeType}';
          },
        );
        final container = recording.createContainer();
        final futureProvider = FutureProvider<int>(
          (ref) async => throw StateError('raw secret boom'),
          name: 'asyncError',
        );

        final subscription = container.listen(
          futureProvider,
          (_, __) {},
          onError: (_, __) {},
        );
        await container.pump();

        final update = recording.whereKind('provider_update').single;
        final updateAttrs = _riverpod(update);
        expect(
          updateAttrs['new_async_message_preview'],
          'sanitized: StateError',
        );
        expect(updateAttrs.containsKey('new_preview'), isFalse);
        expect(update.stackTrace, isNull);
        expect(update.attrs.toString(), isNot(contains('raw secret boom')));

        final failure = recording.whereKind('provider_fail').single;
        final failureAttrs = _riverpod(failure);
        expect(_map(failureAttrs['error']), {
          'type': 'StateError',
          'category': 'error',
          'message_preview': 'sanitized: StateError',
        });
        expect(failure.error, isNull);
        expect(failure.stackTrace, isNotNull);
        expect(sanitizerCalls, hasLength(2));
        expect(sanitizerCalls.every((error) => error is StateError), isTrue);

        subscription.close();
        container.dispose();
      },
    );

    test('sanitizer previews are bounded by the shared encoder', () {
      final recording = _DebugRecording(
        errorMessageSanitizer: (error, stackTrace) => 'y' * 2000,
      );
      final container = recording.createContainer();
      final failing = Provider<int>(
        (ref) => throw StateError('raw boom'),
        name: 'failing',
      );

      expect(() => container.read(failing), throwsA(anything));

      final failure = recording.whereKind('provider_fail').single;
      final errorAttrs = _map(_riverpod(failure)['error']);
      final preview = errorAttrs['message_preview'];
      expect(preview, isA<String>());
      expect((preview as String).length, 1024);
      expect(preview, endsWith('<truncated>'));

      container.dispose();
    });
  });

  group('debug error and containment behavior', () {
    test(
      'sync provider failure passes stack trace only through stackTrace',
      () {
        final recording = _DebugRecording();
        final container = recording.createContainer();
        final failing = Provider<int>(
          (ref) => throw FormatException('raw sync boom'),
          name: 'failing',
        );

        expect(() => container.read(failing), throwsA(anything));

        final failure = recording.whereKind('provider_fail').single;
        final attrs = _riverpod(failure);
        expect(attrs['error'], {
          'type': 'FormatException',
          'category': 'exception',
        });
        expect(failure.error, isNull);
        expect(failure.stackTrace, isNotNull);
        expect(failure.attrs.toString(), isNot(contains('raw sync boom')));
        expect(failure.stackTrace.toString(), isNotEmpty);
        expect(failure.stackTrace.toString(), isNot(contains('raw sync boom')));

        container.dispose();
      },
    );

    test('predicate runs before debug encoding', () {
      final errors = <Object>[];
      var admitted = false;
      final recording = _DebugRecording(
        filter: (facts) {
          admitted = true;
          return false;
        },
        onError: (error, stackTrace) => errors.add(error),
      );
      final container = recording.createContainer();
      final provider = Provider<Object>(
        (ref) => _ExplodingIterable(),
        name: 'exploding',
      );

      expect(container.read(provider), isA<_ExplodingIterable>());
      expect(admitted, isTrue);
      expect(errors, isEmpty);
      expect(recording.records, isEmpty);

      container.dispose();
    });

    test('encoding failure drops only optional preview detail', () {
      final errors = <Object>[];
      final recording = _DebugRecording(
        onError: (error, stackTrace) => errors.add(error),
      );
      final container = recording.createContainer();
      final provider = Provider<Object>(
        (ref) => _ExplodingIterable(),
        name: 'exploding',
      );

      expect(container.read(provider), isA<_ExplodingIterable>());

      final add = recording.whereKind('provider_add').single;
      final attrs = _riverpod(add);
      expect(attrs['value_type'], '_ExplodingIterable');
      expect(attrs.containsKey('value_preview'), isFalse);
      expect(errors, isNotEmpty);
      expect(errors.first, isA<StateError>());

      container.dispose();
    });

    test('sanitizer failures drop only the message preview', () {
      final errors = <Object>[];
      final recording = _DebugRecording(
        errorMessageSanitizer: (error, stackTrace) =>
            throw StateError('sanitizer failure'),
        onError: (error, stackTrace) => errors.add(error),
      );
      final container = recording.createContainer();
      final failing = Provider<int>(
        (ref) => throw StateError('raw boom'),
        name: 'failing',
      );

      expect(() => container.read(failing), throwsA(anything));

      final failure = recording.whereKind('provider_fail').single;
      final attrs = _riverpod(failure);
      expect(attrs['error'], {'type': 'StateError', 'category': 'error'});
      expect(errors, isNotEmpty);
      expect(failure.stackTrace, isNotNull);

      container.dispose();
    });

    test('encoding failure on AsyncData keeps phase metadata', () async {
      final errors = <Object>[];
      final recording = _DebugRecording(
        onError: (error, stackTrace) => errors.add(error),
      );
      final container = recording.createContainer();
      final futureProvider = FutureProvider<Object>(
        (ref) async => _ExplodingIterable(),
        name: 'asyncExploding',
      );

      final subscription = container.listen(
        futureProvider,
        (_, __) {},
        onError: (_, __) {},
      );
      await container.pump();

      final update = recording.whereKind('provider_update').single;
      final attrs = _riverpod(update);
      expect(attrs['new_async_phase'], 'data');
      expect(attrs.containsKey('new_preview'), isFalse);
      expect(errors, isNotEmpty);

      subscription.close();
      container.dispose();
    });
  });
}

class DebugCounter extends Notifier<int> {
  @override
  int build() => 0;

  void set(int value) => state = value;
}
