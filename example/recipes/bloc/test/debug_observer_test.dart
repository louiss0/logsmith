import 'package:bloc/bloc.dart';
import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith_recipe_bloc/debug_payload_encoder.dart';
import 'package:logsmith_recipe_bloc/logsmith_bloc_debug_observer.dart';
import 'package:logsmith_recipe_bloc/logsmith_bloc_observer.dart';
import 'package:test/test.dart';

import 'support/debug_blocs.dart';
import 'support/test_blocs.dart';

void main() {
  group('debug observer payloads', () {
    late BlocObserver previous;

    setUp(() {
      previous = Bloc.observer;
    });

    tearDown(() {
      Bloc.observer = previous;
    });

    LogsmithBlocDebugObserver install(
      RecordLog log, {
      BlocObservationMask mask = BlocObservationMask.all,
      BlocObservationPredicate? predicate,
      BlocObserverFailureHandler? onFailure,
      BlocErrorPreviewSanitizer? errorPreviewSanitizer,
      DebugPayloadEncoder encoder = const DebugPayloadEncoder(),
    }) {
      final observer = LogsmithBlocDebugObserver(
        logger: log.logger,
        mask: mask,
        predicate: predicate,
        onFailure: onFailure,
        encoder: encoder,
        errorPreviewSanitizer: errorPreviewSanitizer,
      );
      Bloc.observer = observer;
      return observer;
    }

    test('never mutates the global observer slot', () {
      install(RecordLog());
      expect(identical(Bloc.observer, previous), isFalse);
      final observer = LogsmithBlocDebugObserver(logger: RecordLog().logger);
      expect(observer, isA<BlocObserver>());
      expect(Bloc.observer, isA<LogsmithBlocDebugObserver>());
    });

    test('encodes every callback-carried payload slot', () async {
      final log = RecordLog();
      install(log);

      final bloc = PayloadBloc(
        initial: <String, Object?>{'count': 0, 'token': 'secret-token'},
      );
      final event = <String, Object?>{
        'action': 'increment',
        'next': <String, Object?>{'count': 1},
        'Authorization': 'Bearer super-secret',
      };
      bloc.add(event);
      await pumpEventQueue();
      await bloc.close();

      final byKind = <String, Map<String, Object?>>{
        for (final attrs in log.blocAttrs) attrs['kind']! as String: attrs,
      };

      expect(byKind['create']!['initial_state'], {
        'count': 0,
        'token': '<redacted>',
      });

      expect(byKind['event']!['event'], {
        'action': 'increment',
        'next': <String, Object?>{'count': 1},
        'Authorization': '<redacted>',
      });

      expect(byKind['transition']!['event'], {
        'action': 'increment',
        'next': <String, Object?>{'count': 1},
        'Authorization': '<redacted>',
      });
      expect(byKind['transition']!['current_state'], {
        'count': 0,
        'token': '<redacted>',
      });
      expect(byKind['transition']!['next_state'], {'count': 1});

      expect(
        byKind['change']!.containsKey('event'),
        isFalse,
        reason: 'onChange does not expose the triggering event',
      );
      expect(byKind['change']!['current_state'], {
        'count': 0,
        'token': '<redacted>',
      });
      expect(byKind['change']!['next_state'], {'count': 1});

      expect(byKind['done']!['event'], {
        'action': 'increment',
        'next': <String, Object?>{'count': 1},
        'Authorization': '<redacted>',
      });

      expect(byKind['close']!.keys, ['kind', 'bloc_type', 'bloc_id']);
    });

    test('keeps normal typed metadata and severity beside payloads', () async {
      final log = RecordLog();
      install(log);

      final bloc = PayloadBloc();
      bloc.add(<String, Object?>{
        'next': <String, Object?>{'count': 1},
      });
      await pumpEventQueue();
      await bloc.close();

      final levels = <String, Level>{
        for (final record in log.records)
          (record.attrs['bloc']! as Map<String, Object?>)['kind']! as String:
              record.level,
      };
      expect(levels['create'], Level.info);
      expect(levels['event'], Level.debug);
      expect(levels['transition'], Level.debug);
      expect(levels['change'], Level.debug);
      expect(levels['done'], Level.debug);
      expect(levels['close'], Level.info);

      final event = log.attrsOfKind('event').single;
      expect(event['bloc_type'], 'PayloadBloc');
      expect(event['event_type'].toString(), contains('Map<String, Object?>'));
      expect(event['event_object_id'], isA<String>());
      expect(event['bloc_id'], isA<String>());
      expect(log.records.first.message, 'bloc created');
    });

    test('represents custom objects as type-only strings', () async {
      final log = RecordLog();
      install(log);

      final bloc = PayloadBloc(initial: const CustomState());
      bloc.add(const CustomEvent());
      await pumpEventQueue();
      await bloc.close();

      final create = log.attrsOfKind('create').single;
      expect(create['initial_state'], '<CustomState>');

      final event = log.attrsOfKind('event').single;
      expect(event['event'], '<CustomEvent>');
      expect(event['event_type'], 'CustomEvent');

      final transition = log.attrsOfKind('transition').single;
      expect(transition['current_state'], '<CustomState>');
      expect(transition['next_state'], '<CustomState>');

      for (final record in log.records) {
        final rendered = '${record.message} ${record.attrs}';
        expect(rendered, isNot(contains('CUSTOM_EVENT_TOSTRING_SECRET')));
        expect(rendered, isNot(contains('CUSTOM_STATE_TOSTRING_SECRET')));
      }
    });

    test(
      'bounds strings, depth, entries, and cycles with stable markers',
      () async {
        final log = RecordLog();
        install(log);

        final cyclic = <String, Object?>{};
        cyclic['self'] = cyclic;

        final bloc = PayloadBloc();
        bloc.add(<String, Object?>{
          'long': 'x' * 2000,
          'deep': <String, Object?>{
            'a': <String, Object?>{
              'b': <String, Object?>{
                'c': <String, Object?>{'d': 1},
              },
            },
          },
          'cycle': cyclic,
          'many': [for (var i = 0; i < 40; i++) i],
        });
        await pumpEventQueue();
        await bloc.close();

        final encoded =
            log.attrsOfKind('event').single['event']! as Map<String, Object?>;
        final long = encoded['long']! as String;
        expect(long.length, lessThanOrEqualTo(1024));
        expect(long, endsWith('<truncated>'));

        expect('${encoded['deep']}', contains('<truncated>'));
        expect('${encoded['cycle']}', contains('<cycle>'));

        final many = encoded['many']! as List<Object?>;
        expect(many.length, lessThanOrEqualTo(32));
        expect(many.last, '<truncated>');
      },
    );

    test('snapshots payloads synchronously at callback time', () async {
      final log = RecordLog();
      install(log);

      final bloc = PayloadBloc();
      final event = <String, Object?>{
        'note': 'before',
        'next': <String, Object?>{'count': 1},
      };
      bloc.add(event);
      event['note'] = 'after';
      await pumpEventQueue();
      await bloc.close();

      final eventRecord = log.attrsOfKind('event').single;
      expect((eventRecord['event']! as Map<String, Object?>)['note'], 'before');

      final transitionRecord = log.attrsOfKind('transition').single;
      expect(
        (transitionRecord['event']! as Map<String, Object?>)['note'],
        'after',
        reason: 'each callback snapshots the payload it observes',
      );
    });

    test(
      'drops only the failed payload slot and reports the encoding failure',
      () async {
        final log = RecordLog();
        final failures = <BlocObserverFailure>[];
        install(log, onFailure: failures.add);

        final bloc = PayloadBloc();
        bloc.add(ThrowingIterableEvent());
        await pumpEventQueue();
        await bloc.close();

        final event = log.attrsOfKind('event').single;
        expect(event['kind'], 'event');
        expect(event['bloc_type'], 'PayloadBloc');
        expect(event['bloc_id'], isA<String>());
        expect(event['event_type'], 'ThrowingIterableEvent');
        expect(event['event_object_id'], isA<String>());
        expect(
          event.containsKey('event'),
          isFalse,
          reason: 'only the optional payload slot is dropped',
        );

        expect(log.attrsOfKind('transition').single['next_state'], {
          'processed': true,
        }, reason: 'safe metadata and other payloads still encode');

        expect(failures, isNotEmpty);
        expect(
          failures.map((failure) => failure.stage),
          everyElement(BlocObserverFailureStage.encoding),
        );
        expect(
          failures.map((failure) => failure.error),
          everyElement(isA<StateError>()),
        );
      },
    );

    test('contains encoding failures without a failure hook', () async {
      final log = RecordLog();
      install(log);

      final bloc = PayloadBloc();
      bloc.add(ThrowingIterableEvent());
      await pumpEventQueue();

      expect(bloc.state, {'processed': true});
      expect(log.attrsOfKind('event').single.containsKey('event'), isFalse);

      await bloc.close();
    });

    test('runs the predicate before any payload encoding', () async {
      final log = RecordLog();
      final failures = <BlocObserverFailure>[];
      install(
        log,
        predicate: (observation) =>
            observation.kind != BlocObservationKind.event,
        onFailure: failures.add,
      );

      final bloc = PayloadBloc();
      bloc.add(ThrowingIterableEvent());
      await pumpEventQueue();
      await bloc.close();

      expect(log.attrsOfKind('event'), isEmpty);
      expect(
        failures.where((failure) => failure.kind == BlocObservationKind.event),
        isEmpty,
        reason: 'a suppressed event record is never encoded',
      );
      expect(
        failures.where(
          (failure) => failure.kind == BlocObservationKind.transition,
        ),
        isNotEmpty,
        reason: 'admitted transition records still attempt event encoding',
      );
    });

    test('applies mask, predicate, and identity controls', () async {
      final log = RecordLog();
      install(
        log,
        mask: const BlocObservationMask(
          create: false,
          change: false,
          done: false,
        ),
      );

      final bloc = PayloadBloc();
      bloc.add(<String, Object?>{
        'next': <String, Object?>{'count': 1},
      });
      await pumpEventQueue();
      await bloc.close();

      expect(log.blocAttrs.map((attrs) => attrs['kind']), [
        'event',
        'transition',
        'close',
      ]);
    });
  });

  group('debug error policy', () {
    late BlocObserver previous;

    setUp(() {
      previous = Bloc.observer;
    });

    tearDown(() {
      Bloc.observer = previous;
    });

    test(
      'passes stack traces only through stackTrace and leaves error empty',
      () async {
        final log = RecordLog();
        Bloc.observer = LogsmithBlocDebugObserver(logger: log.logger);

        final uncaught = await runWithUncaughtErrors(() async {
          final bloc = PayloadBloc();
          bloc.add(ThrowError());
          await pumpEventQueue();
          await bloc.close();
        });
        expect(uncaught, hasLength(1));

        final errorRecord = log.records.singleWhere(
          (record) =>
              (record.attrs['bloc']! as Map<String, Object?>)['kind'] ==
              'error',
        );
        final doneRecord = log.records.singleWhere(
          (record) =>
              (record.attrs['bloc']! as Map<String, Object?>)['kind'] == 'done',
        );

        for (final record in [errorRecord, doneRecord]) {
          expect(record.error, isNull, reason: 'raw error objects are omitted');
          expect(record.stackTrace, isNotNull);
          expect(
            record.stackTrace.toString(),
            contains('debug_blocs.dart'),
            reason: 'the original framework stack trace is passed through',
          );
          expect(record.level, Level.error);
          expect(record.message, isNot(contains('secret handler message')));
          expect('${record.attrs}', isNot(contains('secret handler message')));
        }

        expect(errorRecord.message, 'bloc error reported');
        expect(doneRecord.message, 'bloc event handler failed');

        final errorAttrs = errorRecord.attrs['bloc']! as Map<String, Object?>;
        expect(errorAttrs.keys, [
          'kind',
          'bloc_type',
          'bloc_id',
          'error_type',
          'error_category',
        ]);
        expect(errorAttrs['error_type'], 'StateError');
        expect(errorAttrs['error_category'], 'error');

        final doneAttrs = doneRecord.attrs['bloc']! as Map<String, Object?>;
        expect(doneAttrs['event_type'], 'ThrowError');
        expect(doneAttrs['error_type'], 'StateError');
        expect(doneAttrs['error_category'], 'error');
        expect(doneAttrs['event'], '<ThrowError>');
      },
    );

    test('omits error message previews without a caller sanitizer', () async {
      final log = RecordLog();
      Bloc.observer = LogsmithBlocDebugObserver(logger: log.logger);

      await runWithUncaughtErrors(() async {
        final bloc = PayloadBloc();
        bloc.add(ThrowException());
        await pumpEventQueue();
        await bloc.close();
      });

      for (final attrs in log.blocAttrs) {
        expect(attrs.containsKey('error_message_preview'), isFalse);
      }
      final error = log.attrsOfKind('error').single;
      expect(error['error_type'], 'FormatException');
      expect(error['error_category'], 'exception');
    });

    test('adds bounded previews only from an explicit sanitizer', () async {
      final log = RecordLog();
      Bloc.observer = LogsmithBlocDebugObserver(
        logger: log.logger,
        errorPreviewSanitizer: (error) => 'sanitized ${error.runtimeType}',
      );

      await runWithUncaughtErrors(() async {
        final bloc = PayloadBloc();
        bloc.add(ThrowError());
        await pumpEventQueue();
        await bloc.close();
      });

      final error = log.attrsOfKind('error').single;
      final done = log.attrsOfKind('done').single;
      expect(error['error_message_preview'], 'sanitized StateError');
      expect(done['error_message_preview'], 'sanitized StateError');
      expect('${error}', isNot(contains('secret handler message')));

      final boundedLog = RecordLog();
      Bloc.observer = LogsmithBlocDebugObserver(
        logger: boundedLog.logger,
        errorPreviewSanitizer: (error) => 'y' * 4000,
      );
      await runWithUncaughtErrors(() async {
        final bloc = PayloadBloc();
        bloc.add(ThrowError());
        await pumpEventQueue();
        await bloc.close();
      });
      final preview =
          boundedLog.attrsOfKind('error').single['error_message_preview']!
              as String;
      expect(preview.length, lessThanOrEqualTo(1024));
      expect(preview, endsWith('<truncated>'));
    });

    test('omits previews when the sanitizer returns null', () async {
      final log = RecordLog();
      Bloc.observer = LogsmithBlocDebugObserver(
        logger: log.logger,
        errorPreviewSanitizer: (_) => null,
      );

      await runWithUncaughtErrors(() async {
        final bloc = PayloadBloc();
        bloc.add(ThrowError());
        await pumpEventQueue();
        await bloc.close();
      });

      for (final attrs in log.blocAttrs) {
        expect(attrs.containsKey('error_message_preview'), isFalse);
      }
    });

    test('contains sanitizer failures and keeps the records', () async {
      final log = RecordLog();
      final failures = <BlocObserverFailure>[];
      Bloc.observer = LogsmithBlocDebugObserver(
        logger: log.logger,
        errorPreviewSanitizer: (_) => throw StateError('sanitizer exploded'),
        onFailure: failures.add,
      );

      final uncaught = await runWithUncaughtErrors(() async {
        final bloc = PayloadBloc();
        bloc.add(ThrowError());
        await pumpEventQueue();
        await bloc.close();
      });
      expect(uncaught, hasLength(1));
      expect(uncaught.single, isA<StateError>());

      expect(log.attrsOfKind('error'), hasLength(1));
      expect(log.attrsOfKind('done'), hasLength(1));
      for (final attrs in log.blocAttrs) {
        expect(attrs.containsKey('error_message_preview'), isFalse);
      }
      expect(
        failures.map((failure) => failure.stage),
        everyElement(BlocObserverFailureStage.errorPreview),
      );
      expect(failures, isNotEmpty);
    });
  });
}
