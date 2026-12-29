import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:logsmith/logsmith_core.dart';

/// Runs [body] in a guarded zone and returns the uncaught asynchronous errors.
///
/// Bloc rethrows uncaught event-handler errors after calling `onError` and
/// `onDone`. Tests that deliberately throw from a handler use this helper so
/// the framework rethrow does not fail the test and can be asserted directly.
Future<List<Object>> runWithUncaughtErrors(Future<void> Function() body) async {
  final uncaught = <Object>[];
  await runZonedGuarded<Future<void>>(
    body,
    (error, stackTrace) => uncaught.add(error),
  );
  return uncaught;
}

/// Collects immutable [Record] values emitted by a [CallbackLogger].
final class RecordLog {
  /// Records in emission order.
  final List<Record> records = <Record>[];

  /// A logger that appends every accepted record to [records].
  late final Logger logger = CallbackLogger(
    records.add,
    name: 'bloc-recipe-test',
  );

  /// Attr maps of the records under the nested `bloc` namespace.
  List<Map<String, Object?>> get blocAttrs => [
    for (final record in records)
      (record.attrs['bloc']! as Map<String, Object?>),
  ];

  /// Attr maps whose `kind` equals [kind].
  List<Map<String, Object?>> attrsOfKind(String kind) => [
    for (final attrs in blocAttrs)
      if (attrs['kind'] == kind) attrs,
  ];
}

/// Base event type for the test counter bloc.
abstract class CounterEvent {
  const CounterEvent();
}

/// Increments the counter.
final class Increment extends CounterEvent {
  /// Creates an increment event.
  const Increment();
}

/// Emits a value equal to the current one to exercise duplicate suppression.
final class EmitSame extends CounterEvent {
  /// Creates a same-state event.
  const EmitSame();
}

/// Throws a [StateError] from the event handler.
final class ThrowError extends CounterEvent {
  /// Creates a throwing event.
  const ThrowError();
}

/// Throws a [FormatException] from the event handler.
final class ThrowException extends CounterEvent {
  /// Creates a throwing event.
  const ThrowException();
}

/// Emits nothing from the event handler.
final class NoOpEvent extends CounterEvent {
  /// Creates a no-op event.
  const NoOpEvent();
}

/// Immutable counter state.
base class CounterState {
  /// Creates a counter state.
  const CounterState(this.value);

  /// Current counter value.
  final int value;

  @override
  bool operator ==(Object other) =>
      other is CounterState && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'CounterState($value)';
}

/// Controlled in-process bloc used to drive observer callbacks.
final class CounterBloc extends Bloc<CounterEvent, CounterState> {
  /// Creates a counter bloc starting at zero.
  CounterBloc() : super(const CounterState(0)) {
    on<Increment>((event, emit) => emit(CounterState(state.value + 1)));
    on<EmitSame>((event, emit) => emit(CounterState(state.value)));
    on<NoOpEvent>((event, emit) {});
    on<ThrowError>((event, emit) => throw StateError('handler failure'));
    on<ThrowException>(
      (event, emit) => throw const FormatException('handler exception'),
    );
  }

  /// Reports an arbitrary error through the framework error sink.
  void reportError(Object error) => addError(error, StackTrace.current);
}

/// Controlled in-process cubit used to drive state-change callbacks.
final class CounterCubit extends Cubit<CounterState> {
  /// Creates a counter cubit starting at zero.
  CounterCubit() : super(const CounterState(0));

  /// Emits the next counter value.
  void increment() => emit(CounterState(state.value + 1));
}

/// Observer that records the callback names it receives for composition tests.
final class RecordingObserver extends BlocObserver {
  /// Callback names in order, such as `create` or `event`.
  final List<String> calls = <String>[];

  @override
  void onCreate(BlocBase<dynamic> bloc) {
    super.onCreate(bloc);
    calls.add('create');
  }

  @override
  void onEvent(Bloc<dynamic, dynamic> bloc, Object? event) {
    super.onEvent(bloc, event);
    calls.add('event');
  }

  @override
  void onTransition(
    Bloc<dynamic, dynamic> bloc,
    Transition<dynamic, dynamic> transition,
  ) {
    super.onTransition(bloc, transition);
    calls.add('transition');
  }

  @override
  void onChange(BlocBase<dynamic> bloc, Change<dynamic> change) {
    super.onChange(bloc, change);
    calls.add('change');
  }

  @override
  void onDone(
    Bloc<dynamic, dynamic> bloc,
    Object? event, [
    Object? error,
    StackTrace? stackTrace,
  ]) {
    super.onDone(bloc, event, error, stackTrace);
    calls.add('done');
  }

  @override
  void onError(BlocBase<dynamic> bloc, Object error, StackTrace stackTrace) {
    super.onError(bloc, error, stackTrace);
    calls.add('error');
  }

  @override
  void onClose(BlocBase<dynamic> bloc) {
    super.onClose(bloc);
    calls.add('close');
  }
}
