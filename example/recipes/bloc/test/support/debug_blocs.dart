import 'dart:collection';

import 'package:bloc/bloc.dart';

import 'test_blocs.dart';

/// Event whose iteration throws while debug encoding snapshots it.
final class ThrowingIterableEvent extends IterableBase<Object?>
    implements CounterEvent {
  @override
  Iterator<Object?> get iterator => _ThrowingIterator();
}

final class _ThrowingIterator implements Iterator<Object?> {
  @override
  Object? get current => null;

  @override
  bool moveNext() => throw StateError('iterator exploded');
}

/// Event with a custom `toString()` that the encoder must never call.
final class CustomEvent extends CounterEvent {
  /// Creates the event.
  const CustomEvent();

  @override
  String toString() => 'CUSTOM_EVENT_TOSTRING_SECRET';
}

/// State with a custom `toString()` that the encoder must never call.
final class CustomState {
  /// Creates the state.
  const CustomState();

  @override
  String toString() => 'CUSTOM_STATE_TOSTRING_SECRET';
}

/// Bloc carrying arbitrary payload values through events and states.
final class PayloadBloc extends Bloc<Object?, Object?> {
  /// Creates a bloc with an optional [initial] state payload.
  PayloadBloc({Object? initial = const <String, Object?>{'count': 0}})
    : super(initial) {
    on<Map<String, Object?>>((event, emit) {
      final next = event['next'];
      if (next != null) emit(next);
    });
    on<ThrowError>((event, emit) => throw StateError('secret handler message'));
    on<ThrowException>(
      (event, emit) => throw const FormatException('secret exception message'),
    );
    on<ThrowingIterableEvent>(
      (event, emit) => emit(<String, Object?>{'processed': true}),
    );
    on<CustomEvent>((event, emit) => emit(const CustomState()));
  }
}
