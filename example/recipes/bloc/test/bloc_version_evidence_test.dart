import 'dart:convert';
import 'dart:io';

import 'package:bloc/bloc.dart';
import 'package:logsmith_recipe_bloc/logsmith_bloc_observer.dart';
import 'package:test/test.dart';

import 'support/test_blocs.dart';

/// Reads the resolved `bloc` package version from the package configuration.
///
/// The recipe pins `bloc: 9.2.2` in its pubspec; this makes the tested version
/// an explicit test assertion rather than an implicit assumption.
String resolvedBlocVersion() {
  final configFile = File('.dart_tool/package_config.json');
  expect(
    configFile.existsSync(),
    isTrue,
    reason: 'run `dart pub get` before tests',
  );
  final decoded =
      jsonDecode(configFile.readAsStringSync()) as Map<String, Object?>;
  final packages = decoded['packages']! as List<Object?>;
  for (final entry in packages) {
    final package = entry! as Map<String, Object?>;
    if (package['name'] != 'bloc') continue;
    final rootUri = package['rootUri']! as String;
    var resolvedRoot = configFile.parent.uri.resolve(rootUri);
    if (!resolvedRoot.path.endsWith('/')) {
      resolvedRoot = resolvedRoot.replace(path: '${resolvedRoot.path}/');
    }
    final pubspec = File.fromUri(resolvedRoot.resolve('pubspec.yaml'))
        .readAsStringSync();
    final match = RegExp(
      r'^version:\s*(\S+)\s*$',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull, reason: 'bloc pubspec declares a version');
    return match!.group(1)!;
  }
  fail('bloc is not present in .dart_tool/package_config.json');
}

void main() {
  group('Bloc 9.2.2 version evidence', () {
    late BlocObserver previous;

    setUp(() {
      previous = Bloc.observer;
    });

    tearDown(() {
      Bloc.observer = previous;
    });

    test('resolves the documented exact tested bloc version', () {
      expect(
        resolvedBlocVersion(),
        '9.2.2',
        reason: 'the recipe is verified against bloc 9.2.2 evidence',
      );
    });

    test('captures the observer at BlocBase construction time', () async {
      final log = RecordLog();
      final early = CounterBloc();
      addTearDown(early.close);

      Bloc.observer = LogsmithBlocObserver(logger: log.logger);
      final late = CounterBloc();
      addTearDown(late.close);

      early.add(Increment());
      late.add(Increment());
      await pumpEventQueue();

      expect(
        log.attrsOfKind('create').map((attrs) => attrs['bloc_id']),
        hasLength(1),
      );
      expect(
        log.attrsOfKind('event'),
        hasLength(1),
        reason: 'only the bloc constructed after installation is observed',
      );
    });

    test('emits transition before change and done after both', () async {
      final log = RecordLog();
      Bloc.observer = LogsmithBlocObserver(logger: log.logger);

      final bloc = CounterBloc();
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
      ]);
    });

    test('emits onError before error-carrying onDone and rethrows', () async {
      final log = RecordLog();
      Bloc.observer = LogsmithBlocObserver(logger: log.logger);

      final uncaught = await runWithUncaughtErrors(() async {
        final bloc = CounterBloc();
        bloc.add(ThrowError());
        await pumpEventQueue();
        await bloc.close();
      });

      expect(uncaught, hasLength(1));
      expect(uncaught.single, isA<StateError>());
      expect(log.blocAttrs.map((attrs) => attrs['kind']), [
        'create',
        'event',
        'error',
        'done',
        'close',
      ]);
      expect(
        log.attrsOfKind('error').single.containsKey('event_object_id'),
        isFalse,
      );
      expect(
        log.attrsOfKind('done').single['event_object_id'],
        log.attrsOfKind('event').single['event_object_id'],
      );
    });

    test('exposes first-party MultiBlocObserver composition', () {
      final first = RecordingObserver();
      final second = RecordingObserver();
      final composed = MultiBlocObserver(
        observers: <BlocObserver>[first, second],
      );
      expect(composed, isA<BlocObserver>());
    });

    test('documents stable kind attr values for all callbacks', () {
      expect(BlocObservationKind.values.map((kind) => kind.attrValue), [
        'create',
        'event',
        'transition',
        'change',
        'done',
        'error',
        'close',
      ]);
    });
  });
}
