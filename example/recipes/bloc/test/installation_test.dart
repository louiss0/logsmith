import 'package:bloc/bloc.dart';
import 'package:logsmith_recipe_bloc/logsmith_bloc_observer.dart';
import 'package:test/test.dart';

import 'support/test_blocs.dart';

void main() {
  group('installation ownership', () {
    late BlocObserver previous;

    setUp(() {
      previous = Bloc.observer;
    });

    tearDown(() {
      Bloc.observer = previous;
    });

    test('never mutates the global Bloc.observer slot', () {
      final log = RecordLog();
      final observer = LogsmithBlocObserver(logger: log.logger);

      expect(identical(Bloc.observer, previous), isTrue);

      final bloc = CounterBloc();
      expect(identical(Bloc.observer, previous), isTrue);
      expect(log.records, isEmpty);
      addTearDown(bloc.close);

      expect(observer, isA<BlocObserver>());
    });

    test('observes only instances constructed after installation', () async {
      final log = RecordLog();
      final early = CounterBloc();
      addTearDown(early.close);

      Bloc.observer = LogsmithBlocObserver(logger: log.logger);

      final late = CounterBloc();
      addTearDown(late.close);

      early.add(const Increment());
      await Future<void>.delayed(Duration.zero);
      late.add(const Increment());
      await Future<void>.delayed(Duration.zero);

      final blocTypes = log.blocAttrs
          .map((attrs) => attrs['bloc_type'])
          .toList();
      expect(blocTypes, isNotEmpty);
      expect(blocTypes, everyElement('CounterBloc'));

      final creates = log.attrsOfKind('create');
      expect(creates, hasLength(1));
      final events = log.attrsOfKind('event');
      expect(events, hasLength(1));
    });

    test('composes explicitly with an existing observer', () async {
      final existing = RecordingObserver();
      final log = RecordLog();
      final recipe = LogsmithBlocObserver(logger: log.logger);

      Bloc.observer = MultiBlocObserver(
        observers: <BlocObserver>[existing, recipe],
      );

      final bloc = CounterBloc();
      addTearDown(bloc.close);
      bloc.add(const Increment());
      await Future<void>.delayed(Duration.zero);
      await bloc.close();

      expect(existing.calls.first, 'create');
      expect(existing.calls, containsAll(<String>['event', 'transition']));
      expect(existing.calls.last, 'close');

      expect(
        log.attrsOfKind('create'),
        hasLength(1),
        reason: 'the recipe observer still emits when composed',
      );
      expect(log.attrsOfKind('close'), hasLength(1));
    });

    test('is a pure-Dart BlocObserver usable without Flutter', () {
      final observer = LogsmithBlocObserver(logger: RecordLog().logger);
      expect(observer, isA<BlocObserver>());
    });
  });
}
