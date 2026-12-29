import 'dart:math';

import 'package:bloc/bloc.dart';
import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith_recipe_bloc/logsmith_bloc_observer.dart';
import 'package:test/test.dart';

import 'support/test_blocs.dart';

/// Event with value equality to prove IDs follow object identity.
final class ValueEvent extends CounterEvent {
  /// Creates an event carrying [id].
  const ValueEvent(this.id);

  /// Value compared for equality.
  final int id;

  @override
  bool operator ==(Object other) => other is ValueEvent && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Bloc that emits the next state for [ValueEvent].
final class ValueBloc extends Bloc<CounterEvent, CounterState> {
  /// Creates the bloc.
  ValueBloc() : super(const CounterState(0)) {
    on<ValueEvent>((event, emit) => emit(CounterState(state.value + 1)));
  }
}

/// Bloc accepting event values that Dart [Expando] cannot key on.
final class UnsupportedEventBloc extends Bloc<Object?, CounterState> {
  /// Creates the bloc.
  UnsupportedEventBloc() : super(const CounterState(0)) {
    on<String>((event, emit) => emit(CounterState(state.value + 1)));
    on<int>((event, emit) => emit(CounterState(state.value + 1)));
    on<bool>((event, emit) => emit(CounterState(state.value + 1)));
    on<(int, String)>((event, emit) => emit(CounterState(state.value + 1)));
    on<Null>((event, emit) => emit(CounterState(state.value + 1)));
  }
}

void main() {
  group('identity', () {
    late BlocObserver previous;

    setUp(() {
      previous = Bloc.observer;
    });

    tearDown(() {
      Bloc.observer = previous;
    });

    test('uses injectable deterministic generators', () async {
      final log = RecordLog();
      var blocCounter = 0;
      var eventCounter = 0;
      Bloc.observer = LogsmithBlocObserver(
        logger: log.logger,
        blocIdGenerator: () => 'bloc-${blocCounter++}',
        eventObjectIdGenerator: () => 'event-${eventCounter++}',
      );

      final first = CounterBloc();
      final second = CounterBloc();
      first.add(Increment());
      await pumpEventQueue();
      second.add(Increment());
      await pumpEventQueue();
      await first.close();
      await second.close();

      final creates = log.attrsOfKind('create');
      expect(creates.map((attrs) => attrs['bloc_id']), ['bloc-0', 'bloc-1']);

      final events = log.attrsOfKind('event');
      expect(events.map((attrs) => attrs['event_object_id']), [
        'event-0',
        'event-1',
      ]);
    });

    test('assigns one stable bloc_id per instance', () async {
      final log = RecordLog();
      Bloc.observer = LogsmithBlocObserver(logger: log.logger);

      final first = CounterBloc();
      first.add(Increment());
      await pumpEventQueue();
      await first.close();

      final second = CounterBloc();
      second.add(Increment());
      await pumpEventQueue();
      await second.close();

      final firstRecords = log.records.take(6).toList();
      final secondRecords = log.records.skip(6).toList();
      expect(
        firstRecords,
        hasLength(6),
        reason: 'create, event, transition, change, done, close',
      );
      expect(secondRecords, hasLength(6));

      final firstIds = firstRecords.map((record) {
        final attrs = record.attrs['bloc']! as Map<String, Object?>;
        return attrs['bloc_id'];
      }).toSet();
      final secondIds = secondRecords.map((record) {
        final attrs = record.attrs['bloc']! as Map<String, Object?>;
        return attrs['bloc_id'];
      }).toSet();

      expect(firstIds, hasLength(1));
      expect(secondIds, hasLength(1));
      expect(firstIds.single, isNotNull);
      expect(secondIds.single, isNotNull);
      expect(firstIds.single, isNot(secondIds.single));
    });

    test(
      'correlates the same event object across event, transition, and done',
      () async {
        final log = RecordLog();
        Bloc.observer = LogsmithBlocObserver(logger: log.logger);

        final bloc = CounterBloc();
        final event = Increment();
        bloc.add(event);
        await pumpEventQueue();
        await bloc.close();

        final eventId = log.attrsOfKind('event').single['event_object_id'];
        expect(eventId, isNotNull);
        expect(
          log.attrsOfKind('transition').single['event_object_id'],
          eventId,
        );
        expect(log.attrsOfKind('done').single['event_object_id'], eventId);
      },
    );

    test('shares IDs for reused event object instances', () async {
      final log = RecordLog();
      Bloc.observer = LogsmithBlocObserver(logger: log.logger);

      final bloc = CounterBloc();
      final reused = Increment();
      bloc.add(reused);
      await pumpEventQueue();
      bloc.add(reused);
      await pumpEventQueue();
      await bloc.close();

      final eventIds = log
          .attrsOfKind('event')
          .map((attrs) => attrs['event_object_id'])
          .toList();
      expect(eventIds, hasLength(2));
      expect(eventIds[0], eventIds[1]);
      expect(
        eventIds[0],
        isNotNull,
        reason: 'reused objects intentionally share one object ID',
      );
    });

    test('treats const-canonicalized event instances as one object', () async {
      final log = RecordLog();
      Bloc.observer = LogsmithBlocObserver(logger: log.logger);

      final bloc = CounterBloc();
      bloc.add(const Increment());
      await pumpEventQueue();
      bloc.add(const Increment());
      await pumpEventQueue();
      await bloc.close();

      final eventIds = log
          .attrsOfKind('event')
          .map((attrs) => attrs['event_object_id'])
          .toSet();
      expect(eventIds, hasLength(1));
    });

    test('assigns distinct IDs to equal-but-distinct event objects', () async {
      final log = RecordLog();
      Bloc.observer = LogsmithBlocObserver(logger: log.logger);

      final bloc = ValueBloc();
      bloc.add(const ValueEvent(1));
      await pumpEventQueue();
      bloc.add(const ValueEvent(1));
      await pumpEventQueue();
      await bloc.close();

      final eventIds = log
          .attrsOfKind('event')
          .map((attrs) => attrs['event_object_id'])
          .toSet();
      expect(
        eventIds,
        hasLength(1),
        reason: 'const ValueEvent(1) is canonicalized to one object',
      );

      final freshLog = RecordLog();
      Bloc.observer = LogsmithBlocObserver(logger: freshLog.logger);
      final fresh = ValueBloc();
      fresh.add(ValueEvent(1));
      await pumpEventQueue();
      fresh.add(ValueEvent(1));
      await pumpEventQueue();
      await fresh.close();

      final freshIds = freshLog
          .attrsOfKind('event')
          .map((attrs) => attrs['event_object_id'])
          .toList();
      expect(freshIds, hasLength(2));
      expect(freshIds[0], isNot(freshIds[1]));
    });

    test('omits event object IDs for unsupported event values', () async {
      final log = RecordLog();
      Bloc.observer = LogsmithBlocObserver(logger: log.logger);

      final bloc = UnsupportedEventBloc();
      bloc.add('text');
      await pumpEventQueue();
      bloc.add(42);
      await pumpEventQueue();
      bloc.add(true);
      await pumpEventQueue();
      bloc.add((1, 'record'));
      await pumpEventQueue();
      bloc.add(null);
      await pumpEventQueue();
      await bloc.close();

      final events = log.attrsOfKind('event');
      expect(events, hasLength(5));
      for (final attrs in events) {
        expect(
          attrs.containsKey('event_object_id'),
          isFalse,
          reason: 'unsupported event values receive no object ID',
        );
        expect(
          attrs.containsKey('bloc_id'),
          isTrue,
          reason: 'the bloc itself is always identity-capable',
        );
      }

      expect(events.map((attrs) => attrs['event_type']), [
        'String',
        'int',
        'bool',
        '(int, String)',
        null,
      ]);
      expect(
        events.last.containsKey('event_type'),
        isFalse,
        reason: 'a null event carries no event_type',
      );

      final transitions = log.attrsOfKind('transition');
      expect(transitions, hasLength(5));
      for (final attrs in transitions) {
        expect(attrs.containsKey('event_object_id'), isFalse);
      }
    });

    test(
      'assigns bloc identity lazily on the first admitted observation',
      () async {
        final log = RecordLog();
        var blocCounter = 0;
        Bloc.observer = LogsmithBlocObserver(
          logger: log.logger,
          mask: const BlocObservationMask(create: false),
          blocIdGenerator: () => 'bloc-${blocCounter++}',
        );

        final bloc = CounterBloc();
        expect(blocCounter, 0, reason: 'masked create does not assign an ID');

        bloc.add(Increment());
        await pumpEventQueue();
        await bloc.close();

        expect(blocCounter, 1);
        expect(
          log.blocAttrs.map((attrs) => attrs['bloc_id']),
          everyElement('bloc-0'),
        );
      },
    );

    test(
      'contains ID generation failures and still emits the record',
      () async {
        final log = RecordLog();
        final failures = <BlocObserverFailure>[];
        Bloc.observer = LogsmithBlocObserver(
          logger: log.logger,
          blocIdGenerator: () => throw StateError('bloc id failure'),
          eventObjectIdGenerator: () => throw StateError('event id failure'),
          onFailure: failures.add,
        );

        final bloc = CounterBloc();
        bloc.add(Increment());
        await pumpEventQueue();
        await bloc.close();

        expect(bloc.state, const CounterState(1));
        expect(log.blocAttrs.map((attrs) => attrs['kind']), [
          'create',
          'event',
          'transition',
          'change',
          'done',
          'close',
        ]);
        for (final attrs in log.blocAttrs) {
          expect(attrs.containsKey('bloc_id'), isFalse);
          expect(attrs.containsKey('event_object_id'), isFalse);
        }
        expect(
          failures,
          isNotEmpty,
          reason: 'identity failures are contained and reported',
        );
        expect(
          failures.map((failure) => failure.stage),
          everyElement(BlocObserverFailureStage.identity),
        );
      },
    );

    test('contains an event ID failure without losing bloc identity', () async {
      final log = RecordLog();
      final failures = <BlocObserverFailure>[];
      var blocCounter = 0;
      Bloc.observer = LogsmithBlocObserver(
        logger: log.logger,
        blocIdGenerator: () => 'bloc-${blocCounter++}',
        eventObjectIdGenerator: () => throw StateError('event id failure'),
        onFailure: failures.add,
      );

      final bloc = CounterBloc();
      bloc.add(Increment());
      await pumpEventQueue();
      await bloc.close();

      final event = log.attrsOfKind('event').single;
      expect(event['bloc_id'], 'bloc-0');
      expect(event.containsKey('event_object_id'), isFalse);
      expect(
        failures.map((failure) => failure.stage),
        everyElement(BlocObserverFailureStage.identity),
      );
      expect(failures, isNotEmpty);
    });
  });

  group('ProcessLocalBlocIdGenerator', () {
    test('produces opaque counter-based IDs with a stable prefix', () {
      final generator = ProcessLocalBlocIdGenerator(
        prefix: 'bloc',
        random: Random(7),
      );
      final first = generator.next();
      final second = generator.next();

      expect(first, startsWith('bloc-'));
      expect(first, endsWith('-0'));
      expect(second, endsWith('-1'));
      expect(first, isNot(second));
    });

    test('is deterministic for an injected random source', () {
      final a = ProcessLocalBlocIdGenerator(prefix: 'x', random: Random(11));
      final b = ProcessLocalBlocIdGenerator(prefix: 'x', random: Random(11));

      expect(a.next(), b.next());
      expect(a.next(), b.next());
    });

    test('distinct generator instances avoid collisions', () {
      final first = ProcessLocalBlocIdGenerator(prefix: 'id');
      final second = ProcessLocalBlocIdGenerator(prefix: 'id');

      expect(first.next(), isNot(second.next()));
    });
  });
}
