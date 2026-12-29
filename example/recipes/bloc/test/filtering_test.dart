import 'package:bloc/bloc.dart';
import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith_recipe_bloc/logsmith_bloc_observer.dart';
import 'package:test/test.dart';

import 'support/test_blocs.dart';

/// Logger whose `log` always throws, to prove observer containment.
final class ThrowingLogger extends Logger {
  /// Number of failed `log` calls.
  int attempts = 0;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    attempts++;
    throw StateError('logger unavailable');
  }

  @override
  Logger withAttrs(Map<String, Object?> attrs) => this;
}

void main() {
  group('category mask', () {
    late BlocObserver previous;

    setUp(() {
      previous = Bloc.observer;
    });

    tearDown(() {
      Bloc.observer = previous;
    });

    test(
      'disables high-volume categories while keeping lifecycle records',
      () async {
        final log = RecordLog();
        Bloc.observer = LogsmithBlocObserver(
          logger: log.logger,
          mask: const BlocObservationMask(
            event: false,
            transition: false,
            change: false,
            done: false,
          ),
        );

        final bloc = CounterBloc();
        bloc.add(Increment());
        await pumpEventQueue();
        await bloc.close();

        expect(log.blocAttrs.map((attrs) => attrs['kind']), [
          'create',
          'close',
        ]);
      },
    );

    test('admits no records with an empty mask', () async {
      final log = RecordLog();
      Bloc.observer = LogsmithBlocObserver(
        logger: log.logger,
        mask: BlocObservationMask.none,
      );

      final bloc = CounterBloc();
      bloc.add(Increment());
      await pumpEventQueue();
      await bloc.close();

      expect(log.records, isEmpty);
    });

    test('selects a single category', () async {
      final log = RecordLog();
      Bloc.observer = LogsmithBlocObserver(
        logger: log.logger,
        mask: const BlocObservationMask(
          create: false,
          event: false,
          transition: false,
          change: false,
          done: false,
          close: false,
        ),
      );

      final bloc = CounterBloc();
      bloc.reportError('failure');
      await pumpEventQueue();
      await bloc.close();

      expect(log.blocAttrs.map((attrs) => attrs['kind']), ['error']);
    });

    test('mask is immutable and defaults to all categories', () {
      const defaults = BlocObservationMask();
      for (final kind in BlocObservationKind.values) {
        expect(defaults.includes(kind), isTrue);
        expect(BlocObservationMask.all.includes(kind), isTrue);
        expect(BlocObservationMask.none.includes(kind), isFalse);
      }
      const filtered = BlocObservationMask(event: false);
      expect(filtered.event, isFalse);
      expect(filtered.create, isTrue);
    });
  });

  group('pre-encoding predicate', () {
    late BlocObserver previous;

    setUp(() {
      previous = Bloc.observer;
    });

    tearDown(() {
      Bloc.observer = previous;
    });

    test('receives callback category, objects, and safe metadata', () async {
      final log = RecordLog();
      final observations = <BlocObservation>[];

      Bloc.observer = LogsmithBlocObserver(
        logger: log.logger,
        predicate: (observation) {
          observations.add(observation);
          return true;
        },
      );

      final observedBloc = CounterBloc();
      final observedEvent = Increment();
      observedBloc.add(observedEvent);
      await pumpEventQueue();
      await observedBloc.close();

      final create = observations.singleWhere(
        (o) => o.kind == BlocObservationKind.create,
      );
      expect(create.bloc, same(observedBloc));
      expect(create.blocType, 'CounterBloc');
      expect(create.initialState, const CounterState(0));
      expect(create.event, isNull);
      expect(create.carriesError, isFalse);

      final eventObservation = observations.singleWhere(
        (o) => o.kind == BlocObservationKind.event,
      );
      expect(eventObservation.event, same(observedEvent));
      expect(eventObservation.eventType, 'Increment');

      final transition = observations.singleWhere(
        (o) => o.kind == BlocObservationKind.transition,
      );
      expect(transition.event, same(observedEvent));
      expect(transition.transition, isNotNull);
      expect(transition.currentState, const CounterState(0));
      expect(transition.nextState, const CounterState(1));

      final change = observations.singleWhere(
        (o) => o.kind == BlocObservationKind.change,
      );
      expect(change.change, isNotNull);
      expect(change.currentState, const CounterState(0));
      expect(change.nextState, const CounterState(1));

      final done = observations.singleWhere(
        (o) => o.kind == BlocObservationKind.done,
      );
      expect(done.event, same(observedEvent));
      expect(done.carriesError, isFalse);

      final close = observations.singleWhere(
        (o) => o.kind == BlocObservationKind.close,
      );
      expect(close.bloc, same(observedBloc));
    });

    test('suppresses only records the predicate rejects', () async {
      final log = RecordLog();
      Bloc.observer = LogsmithBlocObserver(
        logger: log.logger,
        predicate: (observation) =>
            observation.kind != BlocObservationKind.change,
      );

      final bloc = CounterBloc();
      bloc.add(Increment());
      await pumpEventQueue();
      await bloc.close();

      expect(log.blocAttrs.map((attrs) => attrs['kind']), [
        'create',
        'event',
        'transition',
        'done',
        'close',
      ]);
    });

    test('sees errors and stack traces for error callbacks', () async {
      final log = RecordLog();
      final errors = <BlocObservation>[];
      Bloc.observer = LogsmithBlocObserver(
        logger: log.logger,
        predicate: (observation) {
          if (observation.carriesError) errors.add(observation);
          return true;
        },
      );

      await runWithUncaughtErrors(() async {
        final bloc = CounterBloc();
        bloc.add(ThrowError());
        await pumpEventQueue();
        await bloc.close();
      });

      expect(errors, hasLength(2));
      final errorObservation = errors.singleWhere(
        (o) => o.kind == BlocObservationKind.error,
      );
      final doneObservation = errors.singleWhere(
        (o) => o.kind == BlocObservationKind.done,
      );
      expect(errorObservation.error, isA<StateError>());
      expect(errorObservation.event, isNull);
      expect(doneObservation.error, isA<StateError>());
      expect(doneObservation.event, isA<ThrowError>());
      expect(doneObservation.eventType, 'ThrowError');
      expect(doneObservation.stackTrace, isNotNull);
    });

    test('runs after the mask and before identity assignment', () async {
      final log = RecordLog();
      final predicateCalls = <BlocObservationKind>[];
      var blocIdsGenerated = 0;
      var eventIdsGenerated = 0;

      Bloc.observer = LogsmithBlocObserver(
        logger: log.logger,
        mask: const BlocObservationMask(change: false),
        predicate: (observation) {
          predicateCalls.add(observation.kind);
          return observation.kind != BlocObservationKind.event;
        },
        blocIdGenerator: () => 'bloc-${blocIdsGenerated++}',
        eventObjectIdGenerator: () => 'event-${eventIdsGenerated++}',
      );

      final bloc = CounterBloc();
      bloc.add(Increment());
      await pumpEventQueue();
      await bloc.close();

      expect(
        predicateCalls,
        isNot(contains(BlocObservationKind.change)),
        reason: 'masked categories never reach the predicate',
      );
      expect(predicateCalls, contains(BlocObservationKind.event));

      // The rejected `event` record never assigned an event ID; the admitted
      // `transition` record assigned the first one.
      expect(eventIdsGenerated, 1);
      expect(blocIdsGenerated, 1);
      final transition = log.attrsOfKind('transition').single;
      expect(transition['event_object_id'], 'event-0');
      final create = log.attrsOfKind('create').single;
      expect(create['bloc_id'], 'bloc-0');
      expect(
        log.attrsOfKind('event'),
        isEmpty,
        reason: 'the rejected event record was suppressed',
      );
    });

    test(
      'contains a throwing predicate and keeps Bloc behavior intact',
      () async {
        final log = RecordLog();
        final failures = <BlocObserverFailure>[];
        final bloc = CounterBloc();

        Bloc.observer = LogsmithBlocObserver(
          logger: log.logger,
          predicate: (observation) {
            if (observation.kind == BlocObservationKind.event) {
              throw StateError('predicate exploded');
            }
            return true;
          },
          onFailure: failures.add,
        );

        final observed = CounterBloc();
        observed.add(Increment());
        await pumpEventQueue();

        expect(observed.state, const CounterState(1));
        expect(log.blocAttrs.map((attrs) => attrs['kind']), [
          'create',
          'transition',
          'change',
          'done',
        ], reason: 'only the rejected event record is suppressed');
        final failure = failures.single;
        expect(failure.stage, BlocObserverFailureStage.predicate);
        expect(failure.kind, BlocObservationKind.event);
        expect(failure.blocType, 'CounterBloc');
        expect(failure.error, isA<StateError>());
        expect(failure.stackTrace.toString(), isNotEmpty);

        await observed.close();
        await bloc.close();
      },
    );

    test('contains a throwing failure hook', () async {
      final log = RecordLog();
      final bloc = CounterBloc();

      Bloc.observer = LogsmithBlocObserver(
        logger: log.logger,
        predicate: (_) => throw StateError('predicate exploded'),
        onFailure: (_) => throw StateError('hook exploded'),
      );

      final observed = CounterBloc();
      observed.add(Increment());
      await pumpEventQueue();

      expect(observed.state, const CounterState(1));
      expect(log.records, isEmpty);

      await observed.close();
      await bloc.close();
    });
  });

  group('containment', () {
    late BlocObserver previous;

    setUp(() {
      previous = Bloc.observer;
    });

    tearDown(() {
      Bloc.observer = previous;
    });

    test(
      'contains logging failures and keeps Bloc state emission intact',
      () async {
        final logger = ThrowingLogger();
        final failures = <BlocObserverFailure>[];
        Bloc.observer = LogsmithBlocObserver(
          logger: logger,
          onFailure: failures.add,
        );

        final bloc = CounterBloc();
        bloc.add(Increment());
        await pumpEventQueue();
        expect(bloc.state, const CounterState(1));
        expect(logger.attempts, 5);
        expect(failures, hasLength(5));
        expect(
          failures.map((failure) => failure.stage),
          everyElement(BlocObserverFailureStage.logging),
        );

        await bloc.close();
        expect(logger.attempts, 6);
        expect(failures, hasLength(6));
      },
    );

    test('contains logging failures even without a failure hook', () async {
      final logger = ThrowingLogger();
      Bloc.observer = LogsmithBlocObserver(logger: logger);

      final bloc = CounterBloc();
      bloc.add(Increment());
      await pumpEventQueue();
      expect(bloc.state, const CounterState(1));
      expect(logger.attempts, greaterThan(0));

      await bloc.close();
    });

    test('composes with downstream RuntimeController filtering', () async {
      final log = RecordLog();
      final controller = RuntimeController()..minimumLevel = Level.info;
      final controlled = ControlledLogger(log.logger, controller: controller);
      Bloc.observer = LogsmithBlocObserver(logger: controlled);

      final bloc = CounterBloc();
      bloc.add(Increment());
      await pumpEventQueue();
      await bloc.close();

      expect(log.blocAttrs.map((attrs) => attrs['kind']), [
        'create',
        'close',
      ], reason: 'debug-level work records are filtered downstream');
    });
  });
}
