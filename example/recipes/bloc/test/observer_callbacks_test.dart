import 'package:bloc/bloc.dart';
import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith_recipe_bloc/logsmith_bloc_observer.dart';
import 'package:test/test.dart';

import 'support/test_blocs.dart';

/// Event whose `toString()` must never reach a normal record.
final class SecretEvent extends CounterEvent {
  /// Creates the event.
  const SecretEvent();

  @override
  String toString() => 'EVENT_TOSTRING_SECRET';
}

/// State whose `toString()` must never reach a normal record.
final class SecretState extends CounterState {
  /// Creates the state.
  const SecretState() : super(7);

  @override
  String toString() => 'STATE_TOSTRING_SECRET';
}

/// Bloc that emits [SecretState] in response to [SecretEvent].
final class SecretBloc extends Bloc<CounterEvent, CounterState> {
  /// Creates the bloc.
  SecretBloc() : super(const CounterState(0)) {
    on<SecretEvent>((event, emit) => emit(const SecretState()));
  }
}

void main() {
  group('observer callbacks', () {
    late BlocObserver previous;

    setUp(() {
      previous = Bloc.observer;
    });

    tearDown(() {
      Bloc.observer = previous;
    });

    LogsmithBlocObserver install(
      RecordLog log, {
      BlocObservationMask mask = BlocObservationMask.all,
    }) {
      final observer = LogsmithBlocObserver(logger: log.logger, mask: mask);
      Bloc.observer = observer;
      return observer;
    }

    test(
      'emits create, event, transition, change, done, and close in order',
      () async {
        final log = RecordLog();
        install(log);

        final bloc = CounterBloc();
        expect(log.blocAttrs.map((attrs) => attrs['kind']), [
          'create',
        ], reason: 'no synthetic initial transition or change is emitted');

        bloc.add(Increment());
        await pumpEventQueue();
        await bloc.close();

        expect(log.blocAttrs.map((attrs) => attrs['kind']), [
          'create',
          'event',
          'transition',
          'change',
          'done',
          'close',
        ], reason: 'transition and change are intentionally distinct records');
      },
    );

    test(
      'emits create, change, and close for a Cubit without event records',
      () async {
        final log = RecordLog();
        install(log);

        final cubit = CounterCubit();
        cubit.increment();
        await cubit.close();

        expect(log.blocAttrs.map((attrs) => attrs['kind']), [
          'create',
          'change',
          'close',
        ]);
        expect(log.blocAttrs.first['bloc_type'], 'CounterCubit');
      },
    );

    test('maps severity by callback category', () async {
      final log = RecordLog();
      install(log);

      final uncaught = await runWithUncaughtErrors(() async {
        final bloc = CounterBloc();
        bloc.add(Increment());
        await pumpEventQueue();
        bloc.add(ThrowError());
        await pumpEventQueue();
        await bloc.close();
      });
      expect(uncaught, hasLength(1));

      final levels = <String, Level>{
        for (final record in log.records)
          (record.attrs['bloc']! as Map<String, Object?>)['kind']! as String:
              record.level,
      };
      expect(levels['create'], Level.info);
      expect(levels['event'], Level.debug);
      expect(levels['transition'], Level.debug);
      expect(levels['change'], Level.debug);
      expect(levels['error'], Level.error);
      expect(levels['close'], Level.info);
      expect(levels['done'], Level.error, reason: 'error-carrying done');

      final successLog = RecordLog();
      Bloc.observer = LogsmithBlocObserver(logger: successLog.logger);
      final successBloc = CounterBloc();
      successBloc.add(Increment());
      await pumpEventQueue();
      await successBloc.close();
      final done = successLog.records.singleWhere(
        (record) =>
            (record.attrs['bloc']! as Map<String, Object?>)['kind'] == 'done',
      );
      expect(done.level, Level.debug, reason: 'successful done is debug');
    });

    test('uses fixed low-cardinality messages', () async {
      final log = RecordLog();
      install(log);

      await runWithUncaughtErrors(() async {
        final bloc = CounterBloc();
        bloc.add(Increment());
        await pumpEventQueue();
        bloc.add(ThrowError());
        await pumpEventQueue();
        bloc.reportError('boom');
        await pumpEventQueue();
        await bloc.close();
      });

      final messagesByKind = <String, Set<String>>{};
      for (final record in log.records) {
        final kind =
            (record.attrs['bloc']! as Map<String, Object?>)['kind']! as String;
        messagesByKind.putIfAbsent(kind, () => <String>{}).add(record.message);
      }

      expect(messagesByKind['create'], {'bloc created'});
      expect(messagesByKind['event'], {'bloc event added'});
      expect(messagesByKind['transition'], {'bloc transition'});
      expect(messagesByKind['change'], {'bloc state changed'});
      expect(messagesByKind['close'], {'bloc closed'});
      expect(messagesByKind['error'], {'bloc error reported'});
      expect(messagesByKind['done'], {
        'bloc event handler completed',
        'bloc event handler failed',
      });
      for (final message in messagesByKind.values.expand((m) => m)) {
        expect(message, isNot(contains('CounterState')));
        expect(message, isNot(contains('Increment')));
        expect(message, isNot(contains('boom')));
      }
    });

    test('emits exact typed schema for every callback kind', () async {
      final log = RecordLog();
      install(log);

      final bloc = CounterBloc();
      bloc.add(Increment());
      await pumpEventQueue();
      await bloc.close();

      final byKind = <String, Map<String, Object?>>{
        for (final attrs in log.blocAttrs) attrs['kind']! as String: attrs,
      };

      expect(byKind['create']!.keys, [
        'kind',
        'bloc_type',
        'bloc_id',
        'initial_state_type',
      ]);
      expect(byKind['create']!['bloc_type'], 'CounterBloc');
      expect(byKind['create']!['bloc_id'], isA<String>());
      expect(byKind['create']!['initial_state_type'], 'CounterState');

      expect(byKind['event']!.keys, [
        'kind',
        'bloc_type',
        'bloc_id',
        'event_type',
        'event_object_id',
      ]);
      expect(byKind['event']!['event_type'], 'Increment');
      expect(byKind['event']!['event_object_id'], isA<String>());

      expect(byKind['transition']!.keys, [
        'kind',
        'bloc_type',
        'bloc_id',
        'event_type',
        'event_object_id',
        'current_state_type',
        'next_state_type',
      ]);
      expect(byKind['transition']!['current_state_type'], 'CounterState');
      expect(byKind['transition']!['next_state_type'], 'CounterState');

      expect(byKind['change']!.keys, [
        'kind',
        'bloc_type',
        'bloc_id',
        'current_state_type',
        'next_state_type',
      ]);

      expect(byKind['done']!.keys, [
        'kind',
        'bloc_type',
        'bloc_id',
        'event_type',
        'event_object_id',
      ]);

      expect(byKind['close']!.keys, ['kind', 'bloc_type', 'bloc_id']);
    });

    test('keeps bloc_id stable and event_object_id correlated', () async {
      final log = RecordLog();
      install(log);

      final bloc = CounterBloc();
      final event = Increment();
      bloc.add(event);
      await pumpEventQueue();
      await bloc.close();

      final attrs = log.blocAttrs;
      final blocIds = attrs.map((a) => a['bloc_id']).toSet();
      expect(blocIds, hasLength(1));
      expect(blocIds.single, isNotNull);

      final eventIds = <Object?>{
        for (final a in attrs)
          if (a.containsKey('event_object_id')) a['event_object_id'],
      };
      expect(eventIds, hasLength(1));
      expect(eventIds.single, isNotNull);
    });

    test('reports error and error-carrying done as distinct records', () async {
      final log = RecordLog();
      install(log);

      await runWithUncaughtErrors(() async {
        final bloc = CounterBloc();
        bloc.add(ThrowError());
        await pumpEventQueue();
        await bloc.close();
      });

      final errorRecord = log.records.singleWhere(
        (record) =>
            (record.attrs['bloc']! as Map<String, Object?>)['kind'] == 'error',
      );
      final doneRecord = log.records.singleWhere(
        (record) =>
            (record.attrs['bloc']! as Map<String, Object?>)['kind'] == 'done',
      );

      expect(errorRecord.level, Level.error);
      expect(doneRecord.level, Level.error);
      expect(errorRecord.message, 'bloc error reported');
      expect(doneRecord.message, 'bloc event handler failed');

      final errorAttrs = errorRecord.attrs['bloc']! as Map<String, Object?>;
      final doneAttrs = doneRecord.attrs['bloc']! as Map<String, Object?>;

      expect(errorAttrs.keys, [
        'kind',
        'bloc_type',
        'bloc_id',
        'error_type',
        'error_category',
      ]);
      expect(errorAttrs['error_type'], 'StateError');
      expect(errorAttrs['error_category'], 'error');

      expect(doneAttrs.keys, [
        'kind',
        'bloc_type',
        'bloc_id',
        'event_type',
        'event_object_id',
        'error_type',
        'error_category',
      ]);
      expect(doneAttrs['event_type'], 'ThrowError');
      expect(doneAttrs['event_object_id'], isA<String>());
      expect(doneAttrs['error_type'], 'StateError');
      expect(doneAttrs['error_category'], 'error');

      expect(
        errorAttrs.containsKey('event_object_id'),
        isFalse,
        reason: 'onError cannot identify the triggering event',
      );
    });

    test('classifies error categories from Dart types only', () async {
      final log = RecordLog();
      install(log);

      await runWithUncaughtErrors(() async {
        final bloc = CounterBloc();
        bloc.add(ThrowException());
        await pumpEventQueue();
        bloc.reportError('plain string failure');
        await pumpEventQueue();
        await bloc.close();
      });

      final errors = log.attrsOfKind('error');
      expect(errors, hasLength(2));
      expect(errors[0]['error_type'], 'FormatException');
      expect(errors[0]['error_category'], 'exception');
      expect(errors[1]['error_type'], 'String');
      expect(errors[1]['error_category'], 'object');

      for (final record in log.records) {
        expect(record.error, isNull);
        expect(record.stackTrace, isNull);
        expect(record.message, isNot(contains('handler exception')));
        expect(record.message, isNot(contains('plain string failure')));
        expect(
          '${record.attrs}',
          isNot(contains('handler exception')),
          reason: 'raw error messages are never copied',
        );
        expect('${record.attrs}', isNot(contains('plain string failure')));
      }
    });

    test(
      'never copies automatic toString output for events or states',
      () async {
        final log = RecordLog();
        install(log);

        final bloc = SecretBloc();
        bloc.add(const SecretEvent());
        await pumpEventQueue();
        await bloc.close();

        for (final record in log.records) {
          final rendered = '${record.message} ${record.attrs}';
          expect(rendered, isNot(contains('EVENT_TOSTRING_SECRET')));
          expect(rendered, isNot(contains('STATE_TOSTRING_SECRET')));
        }

        final transition = log.attrsOfKind('transition').single;
        expect(transition['event_type'], 'SecretEvent');
        expect(transition['current_state_type'], 'CounterState');
        expect(transition['next_state_type'], 'SecretState');
      },
    );

    test(
      'reports only framework callbacks for duplicate state suppression',
      () async {
        final log = RecordLog();
        install(log);

        final bloc = CounterBloc();
        bloc.add(Increment());
        await pumpEventQueue();
        log.records.clear();
        bloc.add(EmitSame());
        await pumpEventQueue();
        await bloc.close();

        expect(
          log.blocAttrs.map((attrs) => attrs['kind']),
          ['event', 'done', 'close'],
          reason:
              'Bloc suppresses the duplicate state before transition/change',
        );
      },
    );

    test('emits done without error facts for a successful handler', () async {
      final log = RecordLog();
      install(log);

      final bloc = CounterBloc();
      bloc.add(NoOpEvent());
      await pumpEventQueue();
      await bloc.close();

      final done = log.attrsOfKind('done').single;
      expect(done.keys, [
        'kind',
        'bloc_type',
        'bloc_id',
        'event_type',
        'event_object_id',
      ]);
      expect(done['event_type'], 'NoOpEvent');
      expect(done.containsKey('error_type'), isFalse);
    });

    test('reports no automatic handler duration facts', () async {
      final log = RecordLog();
      install(log);

      final bloc = CounterBloc();
      bloc.add(Increment());
      await pumpEventQueue();
      await bloc.close();

      for (final attrs in log.blocAttrs) {
        expect(
          attrs.keys,
          isNot(anyOf(contains('duration'), contains('duration_ms'))),
        );
      }
    });
  });
}
