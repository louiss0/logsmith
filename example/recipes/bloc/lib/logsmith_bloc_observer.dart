/// Application-owned pure-Dart Bloc observer recipe for logsmith.
///
/// This file is copyable recipe code, not a published integration package and
/// not public `logsmith` core API. It depends only on pure-Dart
/// `package:bloc` (`bloc: 9.2.2` is the tested version) and the portable
/// `package:logsmith/logsmith_core.dart` surface, so it works on the Dart VM
/// without Flutter.
///
/// The recipe never mutates the global [Bloc.observer] slot. Applications
/// install the observer explicitly before constructing the blocs or cubits
/// that should be observed, and compose with an existing observer through
/// Bloc's first-party [MultiBlocObserver]:
///
/// ```dart
/// import 'package:bloc/bloc.dart';
/// import 'package:logsmith/logsmith_core.dart';
/// import 'logsmith_bloc_observer.dart';
///
/// void main() {
///   final log = CallbackLogger((record) => print(record.message));
///   final previous = Bloc.observer;
///   Bloc.observer = MultiBlocObserver(
///     observers: [previous, LogsmithBlocObserver(logger: log)],
///   );
///
///   // Construct blocs after installation. In bloc 9.2.2 each `BlocBase`
///   // captures `Bloc.observer` at construction time, so late installation
///   // does not observe pre-existing instances.
///   final counter = CounterBloc();
///   counter.add(const Increment());
/// }
/// ```
///
/// What this recipe emits:
///
/// - one record per `onCreate`, `onEvent`, `onTransition`, `onChange`,
///   `onDone`, `onError`, and `onClose` callback;
/// - all categories enabled by default; `transition` and `change` are
///   intentionally distinct records with no hidden deduplication;
/// - fixed low-cardinality messages with facts under the nested `bloc` attr;
/// - severity `info` for `create`/`close`, `debug` for
///   `event`/`transition`/`change`/`done`, and `error` for `onError` and
///   error-carrying `onDone`;
/// - typed metadata only: runtime type names, opaque process-local IDs, and
///   typed error facts. No automatic `toString()`, object graphs, raw error
///   objects, raw error messages, or stack traces.
///
/// Volume is controlled by an immutable category [mask] plus one synchronous
/// pre-encoding [predicate]. There is no sampling and no mutable observer
/// control plane; dynamic level/off/pause/repeat behavior belongs to
/// logsmith's `RuntimeController` downstream of the observer.
///
/// Use `logsmith_bloc_debug_observer.dart` for the explicit debug variant that
/// encodes callback payloads with the shared conservative debug payload
/// encoder.
library;

import 'dart:math';

import 'package:bloc/bloc.dart';
import 'package:logsmith/logsmith_core.dart';

/// Stable low-cardinality callback categories emitted by the Bloc observer.
enum BlocObservationKind {
  /// `BlocObserver.onCreate`.
  create('create'),

  /// `BlocObserver.onEvent`.
  event('event'),

  /// `BlocObserver.onTransition`.
  transition('transition'),

  /// `BlocObserver.onChange`.
  change('change'),

  /// `BlocObserver.onDone`.
  done('done'),

  /// `BlocObserver.onError`.
  error('error'),

  /// `BlocObserver.onClose`.
  close('close');

  const BlocObservationKind(this.attrValue);

  /// Stable snake_case value stored under `bloc.kind`.
  final String attrValue;
}

/// Immutable selection of the callback categories an observer emits.
///
/// Every category is enabled by default, so `const BlocObservationMask()` and
/// [BlocObservationMask.all] admit everything. Use [BlocObservationMask.none]
/// or named `false` fields to disable high-volume categories such as `event`,
/// `transition`, or `change`. This is the only category-level control; there
/// is no mutable mask or sampling.
final class BlocObservationMask {
  /// Creates a mask with the given category switches enabled.
  const BlocObservationMask({
    this.create = true,
    this.event = true,
    this.transition = true,
    this.change = true,
    this.done = true,
    this.error = true,
    this.close = true,
  });

  /// A mask that admits every category.
  static const BlocObservationMask all = BlocObservationMask();

  /// A mask that admits no category.
  static const BlocObservationMask none = BlocObservationMask(
    create: false,
    event: false,
    transition: false,
    change: false,
    done: false,
    error: false,
    close: false,
  );

  /// Whether `onCreate` records are emitted.
  final bool create;

  /// Whether `onEvent` records are emitted.
  final bool event;

  /// Whether `onTransition` records are emitted.
  final bool transition;

  /// Whether `onChange` records are emitted.
  final bool change;

  /// Whether `onDone` records are emitted.
  final bool done;

  /// Whether `onError` records are emitted.
  final bool error;

  /// Whether `onClose` records are emitted.
  final bool close;

  /// Whether [kind] is admitted by this mask.
  bool includes(BlocObservationKind kind) => switch (kind) {
    BlocObservationKind.create => create,
    BlocObservationKind.event => event,
    BlocObservationKind.transition => transition,
    BlocObservationKind.change => change,
    BlocObservationKind.done => done,
    BlocObservationKind.error => error,
    BlocObservationKind.close => close,
  };
}

/// Synchronous snapshot of one Bloc observer callback before admission.
///
/// The predicate receives this view before payload encoding and before IDs are
/// assigned. It exposes the raw callback-carried objects plus safe type
/// metadata so applications can filter by category, bloc instance or type,
/// event/transition/change/error object, or state objects without the recipe
/// inspecting application values itself.
///
/// The objects in this view are the live framework objects. Predicates run
/// synchronously on the observed callback path and must not mutate them.
final class BlocObservation {
  /// Creates an immutable observation snapshot.
  const BlocObservation({
    required this.kind,
    required this.bloc,
    required this.blocType,
    this.event,
    this.transition,
    this.change,
    this.initialState,
    this.currentState,
    this.nextState,
    this.error,
    this.stackTrace,
  });

  /// Stable callback category.
  final BlocObservationKind kind;

  /// The observed bloc or cubit instance.
  final BlocBase<dynamic> bloc;

  /// Runtime type name of [bloc], such as `'CounterBloc'`.
  final String blocType;

  /// The event carried by `onEvent`, `onTransition`, or `onDone`, if any.
  final Object? event;

  /// The transition carried by `onTransition`, if any.
  final Transition<dynamic, dynamic>? transition;

  /// The change carried by `onChange`, if any.
  final Change<dynamic>? change;

  /// The initial state snapshot carried by `onCreate`, if any.
  final Object? initialState;

  /// The current state carried by `onTransition` or `onChange`, if any.
  final Object? currentState;

  /// The next state carried by `onTransition` or `onChange`, if any.
  final Object? nextState;

  /// The error carried by `onError` or an error-carrying `onDone`, if any.
  final Object? error;

  /// The stack trace carried by `onError` or an error-carrying `onDone`, if any.
  final StackTrace? stackTrace;

  /// Runtime type name of [event], or `null` when no event is carried.
  String? get eventType => event?.runtimeType.toString();

  /// Whether this callback carries a handler error.
  ///
  /// True for every `onError` callback and for an error-carrying `onDone`.
  bool get carriesError => error != null;
}

/// Synchronous pre-encoding predicate for admitted categories.
///
/// Return `true` to emit the record and `false` to suppress it. The predicate
/// runs after the category mask and before any payload encoding or ID
/// assignment. Throwing suppresses the record too: the failure is contained
/// and reported through the observer's optional failure hook.
typedef BlocObservationPredicate = bool Function(BlocObservation observation);

/// Stage of a failure contained by the observer.
enum BlocObserverFailureStage {
  /// Snapshotting safe metadata for the callback failed.
  observation,

  /// The synchronous predicate threw.
  predicate,

  /// Bloc, event-object, or caller-supplied ID generation or storage failed.
  identity,

  /// Debug payload encoding failed for one optional payload slot.
  encoding,

  /// The caller-supplied debug error preview sanitizer threw.
  errorPreview,

  /// The composed logger threw while accepting the record.
  logging,
}

/// Description of a failure contained by the observer.
final class BlocObserverFailure {
  /// Creates a failure description.
  const BlocObserverFailure({
    required this.stage,
    required this.error,
    required this.stackTrace,
    this.kind,
    this.blocType,
  });

  /// Where the failure happened.
  final BlocObserverFailureStage stage;

  /// The caught failure.
  final Object error;

  /// The stack trace captured with [error].
  final StackTrace stackTrace;

  /// The callback category being observed, when known.
  final BlocObservationKind? kind;

  /// The bloc runtime type, when known.
  final String? blocType;
}

/// Observes failures contained by the observer.
///
/// Hook failures are contained and never propagate back into Bloc. The hook
/// must not recurse into the same observed pipeline.
typedef BlocObserverFailureHandler = void Function(BlocObserverFailure failure);

/// Generates one opaque process-local identity value.
///
/// IDs carry no semantic, cross-process, or global uniqueness meaning. Inject
/// deterministic generators in tests.
typedef BlocIdGenerator = String Function();

/// Default opaque best-effort-unique process-local ID generator.
///
/// Each generator instance combines a random per-instance prefix with a
/// monotonic counter, so IDs are unique within the generator and unlikely to
/// collide with IDs from another generator in the same process. IDs are
/// intentionally opaque and carry no ordering, semantic, or cross-process
/// meaning.
///
/// Pass [next] (or `ProcessLocalBlocIdGenerator().next`) where a
/// [BlocIdGenerator] is expected:
///
/// ```dart
/// final observer = LogsmithBlocObserver(
///   logger: log,
///   blocIdGenerator: ProcessLocalBlocIdGenerator(prefix: 'bloc').next,
/// );
/// ```
final class ProcessLocalBlocIdGenerator {
  /// Creates a generator with an optional ID [prefix].
  ProcessLocalBlocIdGenerator({this.prefix = 'id', Random? random})
    : _instance = _randomToken(random ?? Random());

  /// Stable prefix placed at the start of every generated ID.
  final String prefix;

  final String _instance;
  int _next = 0;

  /// Returns the next opaque process-local ID.
  String next() => '$prefix-$_instance-${_next++}';

  static String _randomToken(Random random) {
    final high = random.nextInt(0x7fffffff).toRadixString(16).padLeft(8, '0');
    final low = random.nextInt(0x7fffffff).toRadixString(16).padLeft(8, '0');
    return '$high$low';
  }
}

/// Application-owned pure-Dart `BlocObserver` that emits typed normal records.
///
/// Install it explicitly and never through a hidden global mutation:
///
/// ```dart
/// final observer = LogsmithBlocObserver(logger: log);
/// Bloc.observer = MultiBlocObserver(
///   observers: [Bloc.observer, observer],
/// );
/// ```
///
/// Every callback is implemented and every category is enabled by default.
/// Records contain typed metadata only: no automatic `toString()`, object
/// graphs, raw error objects, raw error messages, or stack traces. Use
/// `logsmith_bloc_debug_observer.dart` when bounded payload previews are
/// explicitly wanted.
///
/// Observer callbacks run synchronously inside Bloc's call path. This recipe
/// contains predicate, identity, encoding, and logging failures so observation
/// never changes Bloc behavior. `AsyncLogger` can offload delivery after the
/// immutable record has been accepted.
///
/// Bloc 9.2.2 evidence: `BlocBase` captures `Bloc.observer` into a final field
/// at construction and invokes `onCreate` from its constructor, so only
/// instances constructed after installation are observed. `onTransition` is
/// followed by `onChange` for a Bloc state emission, and an uncaught handler
/// error produces `onError` followed by error-carrying `onDone`.
final class LogsmithBlocObserver extends BlocObserver {
  /// Creates an observer that emits records to [logger].
  ///
  /// [mask] selects categories (all enabled by default). [predicate] is one
  /// synchronous pre-encoding admission check. [onFailure] observes contained
  /// failures. [blocIdGenerator] and [eventObjectIdGenerator] make identity
  /// deterministic in tests.
  LogsmithBlocObserver({
    required this.logger,
    this.mask = BlocObservationMask.all,
    this.predicate,
    this.onFailure,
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

    try {
      logger.log(
        levelFor(observation),
        messageFor(observation),
        attrs: buildAttrs(
          observation,
          blocId: blocId,
          eventObjectId: eventObjectId,
        ),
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

  /// Returns the fixed low-cardinality message for [observation].
  ///
  /// Messages never interpolate event/state values, object `toString()`,
  /// error messages, or other high-cardinality data. Types and IDs stay in
  /// attrs.
  static String messageFor(BlocObservation observation) =>
      switch (observation.kind) {
        BlocObservationKind.create => 'bloc created',
        BlocObservationKind.event => 'bloc event added',
        BlocObservationKind.transition => 'bloc transition',
        BlocObservationKind.change => 'bloc state changed',
        BlocObservationKind.done =>
          observation.carriesError
              ? 'bloc event handler failed'
              : 'bloc event handler completed',
        BlocObservationKind.error => 'bloc error reported',
        BlocObservationKind.close => 'bloc closed',
      };

  /// Returns the severity level for [observation].
  ///
  /// `create` and `close` are `info`; `event`, `transition`, `change`, and
  /// successful `done` are `debug`; `onError` and error-carrying `onDone` are
  /// `error`.
  static Level levelFor(BlocObservation observation) =>
      switch (observation.kind) {
        BlocObservationKind.create || BlocObservationKind.close => Level.info,
        BlocObservationKind.event ||
        BlocObservationKind.transition ||
        BlocObservationKind.change => Level.debug,
        BlocObservationKind.done =>
          observation.carriesError ? Level.error : Level.debug,
        BlocObservationKind.error => Level.error,
      };

  /// Builds the typed metadata attrs for [observation].
  ///
  /// All facts live under the nested `bloc` attr: `kind`, `bloc_type`,
  /// `bloc_id`, `event_type`, `event_object_id`, `initial_state_type`,
  /// `current_state_type`, `next_state_type`, `error_type`, and
  /// `error_category`. Keys that do not apply to the callback are absent.
  /// Runtime type names are the only representation of events, states, and
  /// errors; values are never stringified, walked, or passed as raw errors.
  static Map<String, Object?> buildAttrs(
    BlocObservation observation, {
    String? blocId,
    String? eventObjectId,
  }) => <String, Object?>{
    'bloc': buildFacts(
      observation,
      blocId: blocId,
      eventObjectId: eventObjectId,
    ),
  };

  /// Builds the nested `bloc` facts for [observation] without wrapping them.
  ///
  /// The debug variant starts from these facts and adds encoded payload slots.
  static Map<String, Object?> buildFacts(
    BlocObservation observation, {
    String? blocId,
    String? eventObjectId,
  }) => <String, Object?>{
    'kind': observation.kind.attrValue,
    'bloc_type': observation.blocType,
    if (blocId != null) 'bloc_id': blocId,
    if (observation.event != null) 'event_type': observation.eventType,
    if (eventObjectId != null) 'event_object_id': eventObjectId,
    if (observation.kind == BlocObservationKind.create)
      'initial_state_type': observation.initialState.runtimeType.toString(),
    if (observation.kind == BlocObservationKind.transition ||
        observation.kind == BlocObservationKind.change) ...<String, Object?>{
      'current_state_type': observation.currentState.runtimeType.toString(),
      'next_state_type': observation.nextState.runtimeType.toString(),
    },
    if (observation.error != null) ...errorFacts(observation.error!),
  };

  /// Returns the typed error facts for [error].
  ///
  /// Facts are the runtime type name and a closed category derived from the
  /// Dart type hierarchy: `'error'` for [Error], `'exception'` for
  /// [Exception], and `'object'` for anything else. Raw error objects,
  /// messages, and stack traces are never copied.
  static Map<String, Object?> errorFacts(Object error) => <String, Object?>{
    'error_type': error.runtimeType.toString(),
    'error_category': errorCategory(error),
  };

  /// Classifies [error] into the closed `error_category` vocabulary.
  static String errorCategory(Object error) {
    if (error is Error) return 'error';
    if (error is Exception) return 'exception';
    return 'object';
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

/// Process-local identity storage backed by [Expando] values.
///
/// Shared by the normal and debug recipe variants so both apply the same
/// identity policy. IDs are assigned lazily to the first admitted observation
/// of a bloc or identity-capable event object. Reused event objects
/// intentionally share their ID; equal-but-distinct objects receive distinct
/// IDs because identity is object identity, not value equality. Values that
/// [Expando] does not support (`null`, strings, numbers, booleans, records,
/// and FFI pointers) receive no ID.
///
/// IDs are unique only within one registry instance and process, carry no
/// cross-process or semantic meaning, and are not submission or handler
/// operation IDs: transformer-dropped or reshaped submissions may have no
/// completion, and one event object submitted twice shares one ID.
final class BlocIdentityRegistry {
  /// Creates a registry with injectable ID generators.
  BlocIdentityRegistry({
    BlocIdGenerator? blocIdGenerator,
    BlocIdGenerator? eventObjectIdGenerator,
  }) : blocIdGenerator =
           blocIdGenerator ?? ProcessLocalBlocIdGenerator(prefix: 'b').next,
       eventObjectIdGenerator =
           eventObjectIdGenerator ??
           ProcessLocalBlocIdGenerator(prefix: 'e').next;

  /// Generator used for bloc instance IDs.
  final BlocIdGenerator blocIdGenerator;

  /// Generator used for identity-capable event object IDs.
  final BlocIdGenerator eventObjectIdGenerator;

  final Expando<String> _blocIds = Expando<String>('logsmith.bloc.id');
  final Expando<String> _eventObjectIds = Expando<String>(
    'logsmith.bloc.event_object_id',
  );

  /// Returns the stable ID for [bloc], assigning one on first observation.
  ///
  /// Returns `null` when generation or storage fails; the failure is passed to
  /// [onFailure] and never thrown.
  String? blocId(
    BlocBase<dynamic> bloc, {
    required void Function(Object failure, StackTrace stackTrace) onFailure,
  }) => _idFor(_blocIds, bloc, blocIdGenerator, onFailure);

  /// Returns the stable ID for an identity-capable [event], or `null`.
  ///
  /// Returns `null` for unsupported values, and for generation or storage
  /// failures after reporting them to [onFailure].
  String? eventObjectId(
    Object? event, {
    required void Function(Object failure, StackTrace stackTrace) onFailure,
  }) => _idFor(_eventObjectIds, event, eventObjectIdGenerator, onFailure);

  /// Whether [value] can be keyed by [Expando].
  ///
  /// `null`, strings, numbers, booleans, and records are unsupported and
  /// receive no object ID. FFI pointers are also rejected by the runtime and
  /// are contained as identity failures.
  static bool isIdentityCapable(Object? value) =>
      value != null &&
      value is! String &&
      value is! num &&
      value is! bool &&
      value is! Record;

  static String? _idFor(
    Expando<String> store,
    Object? target,
    BlocIdGenerator generator,
    void Function(Object failure, StackTrace stackTrace) onFailure,
  ) {
    if (!isIdentityCapable(target)) return null;
    final object = target!;
    try {
      final existing = store[object];
      if (existing != null) return existing;
    } catch (failure, failureStack) {
      onFailure(failure, failureStack);
      return null;
    }

    final String generated;
    try {
      generated = generator();
    } catch (failure, failureStack) {
      onFailure(failure, failureStack);
      return null;
    }

    try {
      store[object] = generated;
    } catch (failure, failureStack) {
      onFailure(failure, failureStack);
      return null;
    }
    return generated;
  }
}
