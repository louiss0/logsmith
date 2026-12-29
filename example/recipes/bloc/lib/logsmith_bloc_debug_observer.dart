/// Explicit debug variant of the application-owned Bloc observer recipe.
///
/// Copy `logsmith_bloc_observer.dart`, `debug_payload_encoder.dart`, and this
/// file together. Like the normal variant it is pure-Dart recipe code that
/// depends only on `package:bloc` (`bloc: 9.2.2` is the tested version) and
/// `package:logsmith/logsmith_core.dart`, and it never mutates the global
/// [Bloc.observer] slot.
///
/// The debug variant keeps the normal typed schema and severity mapping and
/// adds bounded, redacted payload previews for every callback-carried slot:
///
/// - `create`: `bloc.initial_state`
/// - `event`: `bloc.event`
/// - `transition`: `bloc.event`, `bloc.current_state`, `bloc.next_state`
/// - `change`: `bloc.current_state`, `bloc.next_state`
/// - `done`: `bloc.event`
///
/// Every payload is encoded synchronously with the shared conservative
/// [DebugPayloadEncoder]: only already materialized simple values, depth 4,
/// 32 entries per container, 1024-character strings, 1024-byte binary
/// previews, cycle protection, stable `<truncated>`/`<cycle>`/`<redacted>`
/// markers, and recursive sensitive-key redaction. Custom objects become
/// type-only strings such as `'<CounterState>'`; `toString()` is never called.
///
/// Encoding failure drops only that optional payload slot while safe metadata
/// stays, and the failure is reported through the optional failure hook.
///
/// Error records remain typed metadata plus stack trace: the original
/// framework-supplied [StackTrace] is passed only through `stackTrace:` while
/// `error:` stays empty. Raw error objects and messages are never copied.
/// A bounded `bloc.error_message_preview` attr is added only when the caller
/// explicitly supplies an [errorPreviewSanitizer]; without one, previews are
/// omitted. Callers remain responsible for deciding whether debug output fits
/// their threat model.
library;

import 'package:bloc/bloc.dart';
import 'package:logsmith/logsmith_core.dart';

import 'debug_payload_encoder.dart';
import 'logsmith_bloc_observer.dart';

/// Caller-supplied sanitizer for a bounded debug error message preview.
///
/// Return `null` to omit the preview. The returned string is bounded with the
/// encoder's `maxStringLength` and stable `<truncated>` marker. Throwing
/// suppresses the preview, is contained, and is reported through the optional
/// failure hook. The recipe never calls this sanitizer unless it is supplied.
typedef BlocErrorPreviewSanitizer = String? Function(Object error);

/// Debug `BlocObserver` that adds bounded, redacted payload previews.
///
/// Install it explicitly like the normal variant:
///
/// ```dart
/// Bloc.observer = MultiBlocObserver(
///   observers: [Bloc.observer, LogsmithBlocDebugObserver(logger: log)],
/// );
/// ```
///
/// All categories emit by default, `transition` and `change` stay distinct,
/// no handler duration is measured, and no synthetic initial transition is
/// emitted. Dynamic level/off/pause/repeat behavior belongs to logsmith's
/// `RuntimeController` downstream.
final class LogsmithBlocDebugObserver extends BlocObserver {
  /// Creates a debug observer that emits records to [logger].
  ///
  /// [mask] selects categories (all enabled by default). [predicate] is one
  /// synchronous pre-encoding admission check. [onFailure] observes contained
  /// failures. [encoder] bounds and redacts payload previews.
  /// [errorPreviewSanitizer] is the only way error message previews appear.
  LogsmithBlocDebugObserver({
    required this.logger,
    this.mask = BlocObservationMask.all,
    this.predicate,
    this.onFailure,
    this.encoder = const DebugPayloadEncoder(),
    this.errorPreviewSanitizer,
    BlocIdGenerator? blocIdGenerator,
    BlocIdGenerator? eventObjectIdGenerator,
  }) : _identity = BlocIdentityRegistry(
         blocIdGenerator: blocIdGenerator,
         eventObjectIdGenerator: eventObjectIdGenerator,
       );

  /// The destination logger for emitted records.
  final Logger logger;

  /// The immutable category mask.
  final BlocObservationMask mask;

  /// The synchronous pre-encoding admission predicate, if configured.
  final BlocObservationPredicate? predicate;

  /// The optional contained-failure hook.
  final BlocObserverFailureHandler? onFailure;

  /// The shared conservative encoder used for every payload slot.
  final DebugPayloadEncoder encoder;

  /// Optional caller-supplied sanitizer for error message previews.
  final BlocErrorPreviewSanitizer? errorPreviewSanitizer;

  final BlocIdentityRegistry _identity;

  @override
  void onCreate(BlocBase<dynamic> bloc) {
    super.onCreate(bloc);
    _handle(
      kind: BlocObservationKind.create,
      bloc: bloc,
      initialState: () => bloc.state,
    );
  }

  @override
  void onEvent(Bloc<dynamic, dynamic> bloc, Object? event) {
    super.onEvent(bloc, event);
    _handle(kind: BlocObservationKind.event, bloc: bloc, event: event);
  }

  @override
  void onTransition(
    Bloc<dynamic, dynamic> bloc,
    Transition<dynamic, dynamic> transition,
  ) {
    super.onTransition(bloc, transition);
    _handle(
      kind: BlocObservationKind.transition,
      bloc: bloc,
      event: transition.event,
      transition: transition,
    );
  }

  @override
  void onChange(BlocBase<dynamic> bloc, Change<dynamic> change) {
    super.onChange(bloc, change);
    _handle(kind: BlocObservationKind.change, bloc: bloc, change: change);
  }

  @override
  void onDone(
    Bloc<dynamic, dynamic> bloc,
    Object? event, [
    Object? error,
    StackTrace? stackTrace,
  ]) {
    super.onDone(bloc, event, error, stackTrace);
    _handle(
      kind: BlocObservationKind.done,
      bloc: bloc,
      event: event,
      error: error,
      stackTrace: stackTrace,
    );
  }

  @override
  void onError(BlocBase<dynamic> bloc, Object error, StackTrace stackTrace) {
    super.onError(bloc, error, stackTrace);
    _handle(
      kind: BlocObservationKind.error,
      bloc: bloc,
      error: error,
      stackTrace: stackTrace,
    );
  }

  @override
  void onClose(BlocBase<dynamic> bloc) {
    super.onClose(bloc);
    _handle(kind: BlocObservationKind.close, bloc: bloc);
  }

  void _handle({
    required BlocObservationKind kind,
    required BlocBase<dynamic> bloc,
    Object? event,
    Transition<dynamic, dynamic>? transition,
    Change<dynamic>? change,
    Object? Function()? initialState,
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (!mask.includes(kind)) return;

    final BlocObservation observation;
    try {
      observation = BlocObservation(
        kind: kind,
        bloc: bloc,
        blocType: bloc.runtimeType.toString(),
        event: event,
        transition: transition,
        change: change,
        initialState: initialState?.call(),
        currentState: transition?.currentState ?? change?.currentState,
        nextState: transition?.nextState ?? change?.nextState,
        error: error,
        stackTrace: stackTrace,
      );
    } catch (failure, failureStack) {
      _report(
        BlocObserverFailure(
          stage: BlocObserverFailureStage.observation,
          error: failure,
          stackTrace: failureStack,
          kind: kind,
        ),
      );
      return;
    }

    final predicate = this.predicate;
    if (predicate != null) {
      final bool admitted;
      try {
        admitted = predicate(observation);
      } catch (failure, failureStack) {
        _report(
          BlocObserverFailure(
            stage: BlocObserverFailureStage.predicate,
            error: failure,
            stackTrace: failureStack,
            kind: kind,
            blocType: observation.blocType,
          ),
        );
        return;
      }
      if (!admitted) return;
    }

    final blocId = _identity.blocId(
      observation.bloc,
      onFailure: (failure, failureStack) => _report(
        BlocObserverFailure(
          stage: BlocObserverFailureStage.identity,
          error: failure,
          stackTrace: failureStack,
          kind: kind,
          blocType: observation.blocType,
        ),
      ),
    );
    final eventObjectId = _identity.eventObjectId(
      observation.event,
      onFailure: (failure, failureStack) => _report(
        BlocObserverFailure(
          stage: BlocObserverFailureStage.identity,
          error: failure,
          stackTrace: failureStack,
          kind: kind,
          blocType: observation.blocType,
        ),
      ),
    );

    final Map<String, Object?> facts;
    try {
      facts = LogsmithBlocObserver.buildFacts(
        observation,
        blocId: blocId,
        eventObjectId: eventObjectId,
      );
    } catch (failure, failureStack) {
      _report(
        BlocObserverFailure(
          stage: BlocObserverFailureStage.observation,
          error: failure,
          stackTrace: failureStack,
          kind: kind,
          blocType: observation.blocType,
        ),
      );
      return;
    }

    _addPayloadSlots(facts, observation);
    _addErrorPreview(facts, observation);

    try {
      logger.log(
        LogsmithBlocObserver.levelFor(observation),
        LogsmithBlocObserver.messageFor(observation),
        attrs: <String, Object?>{'bloc': facts},
        stackTrace: observation.carriesError ? observation.stackTrace : null,
      );
    } catch (failure, failureStack) {
      _report(
        BlocObserverFailure(
          stage: BlocObserverFailureStage.logging,
          error: failure,
          stackTrace: failureStack,
          kind: kind,
          blocType: observation.blocType,
        ),
      );
    }
  }

  void _addPayloadSlots(
    Map<String, Object?> facts,
    BlocObservation observation,
  ) {
    switch (observation.kind) {
      case BlocObservationKind.create:
        _encodeSlot(
          facts,
          'initial_state',
          observation.initialState,
          observation,
        );
      case BlocObservationKind.event:
        _encodeEventSlot(facts, observation);
      case BlocObservationKind.transition:
        _encodeEventSlot(facts, observation);
        _encodeSlot(
          facts,
          'current_state',
          observation.currentState,
          observation,
        );
        _encodeSlot(facts, 'next_state', observation.nextState, observation);
      case BlocObservationKind.change:
        _encodeSlot(
          facts,
          'current_state',
          observation.currentState,
          observation,
        );
        _encodeSlot(facts, 'next_state', observation.nextState, observation);
      case BlocObservationKind.done:
        _encodeEventSlot(facts, observation);
      case BlocObservationKind.error:
      case BlocObservationKind.close:
        break;
    }
  }

  void _encodeEventSlot(
    Map<String, Object?> facts,
    BlocObservation observation,
  ) {
    final event = observation.event;
    if (event == null) return;
    _encodeSlot(facts, 'event', event, observation);
  }

  void _encodeSlot(
    Map<String, Object?> facts,
    String key,
    Object? value,
    BlocObservation observation,
  ) {
    final result = encoder.tryEncode(value);
    if (result.succeeded) {
      facts[key] = result.value;
      return;
    }
    _report(
      BlocObserverFailure(
        stage: BlocObserverFailureStage.encoding,
        error: result.error ?? 'debug payload encoding failed',
        stackTrace: result.stackTrace ?? StackTrace.empty,
        kind: observation.kind,
        blocType: observation.blocType,
      ),
    );
  }

  void _addErrorPreview(
    Map<String, Object?> facts,
    BlocObservation observation,
  ) {
    final error = observation.error;
    if (error == null) return;
    final sanitizer = errorPreviewSanitizer;
    if (sanitizer == null) return;

    final String? preview;
    try {
      preview = sanitizer(error);
    } catch (failure, failureStack) {
      _report(
        BlocObserverFailure(
          stage: BlocObserverFailureStage.errorPreview,
          error: failure,
          stackTrace: failureStack,
          kind: observation.kind,
          blocType: observation.blocType,
        ),
      );
      return;
    }
    if (preview == null) return;
    facts['error_message_preview'] = encoder.encode(preview);
  }

  void _report(BlocObserverFailure failure) {
    final handler = onFailure;
    if (handler == null) return;
    try {
      handler(failure);
    } catch (_) {
      // A failing failure hook must never affect Bloc or recurse.
    }
  }
}
