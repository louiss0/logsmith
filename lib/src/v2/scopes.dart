import '../attr.dart';
import '../level.dart';
import 'grouping.dart';
import 'lifecycle_outcome.dart';
import 'logger.dart';
import 'reserved_attrs.dart';
import 'time_source.dart';
import 'timers.dart';

final _scopeFamilies = Expando<_ScopeFamily>('logsmith.scopeFamily');
final _fallbackTimeSource = SystemTimeSource();

/// A logger-like object associated with one visual scope.
///
/// [ScopeLogger] is a [Logger] with explicit identity, membership, and
/// lifetime. It is a base class so external subclasses must themselves be
/// `base`, `final`, or `sealed`, matching the [Logger] inheritance rules.
/// Built-in scope loggers are returned by [VisualScopeOperations.startScope],
/// [VisualScopeOperations.scope], and [VisualScopeOperations.scopeAsync].
///
/// Logging through a scope logger emits ordinary records that carry stable
/// membership identity under the reserved `logsmith.scope` attr object
/// (`id`, `parent_id` when nested, ordered `path`, and one-based `depth`).
/// [withAttrs] returns a derived [ScopeLogger] that preserves membership and
/// adds persistent attrs; the original scope logger is not mutated.
///
/// Scopes are explicit objects: there is no hidden zone or global propagation,
/// and logging through the original parent logger does not join a child scope.
/// A manual scope ends only through an explicit [end] or [cancel]. The first
/// terminal outcome wins; later terminal calls are harmless no-ops. There is no
/// timeout, hidden close, garbage-collection finalization, or cancellation of
/// application work.
abstract base class ScopeLogger extends Logger {
  /// Creates a scope logger base with an optional name.
  const ScopeLogger({super.name});

  /// Ends this scope with the `success` outcome and emits its `end` record.
  ///
  /// [attrs] are snapshotted, validated, and deep-merged over the scope's
  /// start attrs. The terminal record repeats the scope identity, carries
  /// `phase: 'end'`, `outcome: 'success'`, and a typed `Duration`, and uses
  /// [Level.success]. Later [end] or [cancel] calls are harmless no-ops.
  void end({Map<String, Object?> attrs = const {}});

  /// Cancels this scope with the explicit `cancelled` outcome.
  ///
  /// Cancellation finalizes only the scope lifecycle records and never cancels
  /// application work. [attrs] are snapshotted, validated, and deep-merged
  /// over the scope's start attrs. The terminal record uses [Level.warning].
  /// Later [end] or [cancel] calls are harmless no-ops.
  void cancel({Map<String, Object?> attrs = const {}});

  /// Returns a derived scope logger carrying additional persistent attrs.
  ///
  /// Scope identity, membership, and lifetime are preserved; the original
  /// scope logger is not mutated. The reserved top-level `logsmith` namespace
  /// is system-owned and is ignored in caller attrs.
  @override
  ScopeLogger withAttrs(Map<String, Object?> attrs);
}

/// Visual scope operations for every [Logger].
///
/// A visual scope is a named operational lifetime whose membership is
/// represented structurally in records under the reserved `logsmith.scope`
/// attr object and rendered visually in terminal output. It is distinct from
/// structural attr grouping and from timers.
///
/// Scopes are explicit [ScopeLogger] objects. There is no hidden zone or global
/// propagation: logging through the parent logger does not join a child scope,
/// and nested scopes are created only by calling [startScope] on a
/// [ScopeLogger]. [ScopeLogger.withAttrs] preserves membership.
///
/// ```dart
/// final log = CallbackLogger((record) {
///   // record.attrs carries logsmith.scope membership and lifecycle facts.
/// }, name: 'checkout');
///
/// final scope = log.startScope('checkout', attrs: {'order_id': 'ord-1'});
/// scope.info('payment started');
/// scope.end(attrs: {'rows': 3});
///
/// log.scope('import', (scope) {
///   scope.info('reading rows');
/// });
///
/// await log.scopeAsync('sync', (scope) async {
///   scope.info('uploading');
/// });
/// ```
extension VisualScopeOperations on Logger {
  /// Starts a manual visual scope and emits its `begin` lifecycle record.
  ///
  /// [attrs] are snapshotted and validated before scope state changes. They
  /// carry forward to member and terminal records, and terminal attrs
  /// deep-merge over them. The reserved top-level `logsmith` namespace cannot
  /// be overwritten by caller attrs.
  ///
  /// Calling [startScope] on a [ScopeLogger] creates a nested child scope whose
  /// records carry `parent_id`, the ordered `path`, and one-based `depth`.
  /// Calling it on any other logger creates an independent root scope. The
  /// returned [ScopeLogger] remains the only handle for ending the scope: it
  /// ends only through explicit [ScopeLogger.end] or [ScopeLogger.cancel].
  ScopeLogger startScope(
    String label, {
    Map<String, Object?> attrs = const {},
  }) => _beginScope(this, label, attrs, containEmission: false);

  /// Runs [body] inside a lexical visual scope.
  ///
  /// The scope ends in a finally-like boundary when [body] returns or throws.
  /// Normal completion ends with the `success` outcome. A thrown error ends the
  /// scope with the `failure` outcome, attaches the error and stack trace as
  /// ordinary [Record] metadata, and is rethrown unchanged. Automatic lifecycle
  /// emission is contained so logging failures cannot replace the callback
  /// result or mask the callback's original error.
  ///
  /// A synchronous callback that returns a `Future` merely returns that value:
  /// the scope ends immediately when [body] returns. Use [scopeAsync] to end
  /// when a returned future settles.
  T scope<T>(
    String label,
    T Function(ScopeLogger scope) body, {
    Map<String, Object?> attrs = const {},
  }) {
    final scope = _beginScope(this, label, attrs, containEmission: true);
    final T result;
    try {
      result = body(scope);
    } catch (error, stackTrace) {
      scope._endContained(error: error, stackTrace: stackTrace);
      Error.throwWithStackTrace(error, stackTrace);
    }
    scope._endContained();
    return result;
  }

  /// Runs [body] inside a lexical asynchronous visual scope.
  ///
  /// The scope ends when the future returned by [body] settles. Normal
  /// completion ends with the `success` outcome. A failure ends the scope with
  /// the `failure` outcome, attaches the error and stack trace as ordinary
  /// [Record] metadata, and completes with the original error and stack
  /// unchanged. Automatic lifecycle emission is contained so logging failures
  /// cannot replace the callback result or mask the callback's original error.
  Future<T> scopeAsync<T>(
    String label,
    Future<T> Function(ScopeLogger scope) body, {
    Map<String, Object?> attrs = const {},
  }) {
    final scope = _beginScope(this, label, attrs, containEmission: true);
    final Future<T> pending;
    try {
      pending = body(scope);
    } catch (error, stackTrace) {
      scope._endContained(error: error, stackTrace: stackTrace);
      return Future<T>.error(error, stackTrace);
    }
    return pending.then<T>(
      (value) {
        scope._endContained();
        return value;
      },
      onError: (Object error, StackTrace stackTrace) {
        scope._endContained(error: error, stackTrace: stackTrace);
        Error.throwWithStackTrace(error, stackTrace);
      },
    );
  }
}

final class _ScopeFamily {
  _ScopeFamily(this.timeSource);

  final TimeSource timeSource;
  int _nextSequence = 0;

  /// Allocates the next deterministic opaque scope ID.
  ///
  /// IDs are `scope-<n>` values with a one-based sequence unique within this
  /// scope family. The `scope-` prefix keeps scope IDs distinct from timer IDs
  /// (`timer-<n>`) in the same pipeline.
  String allocateId() => 'scope-${++_nextSequence}';
}

final class _ScopeIdentity {
  const _ScopeIdentity({
    required this.id,
    required this.parentId,
    required this.label,
    required this.path,
    required this.depth,
  });

  final String id;
  final String? parentId;
  final String label;
  final List<String> path;
  final int depth;

  Map<String, Object?> membership() => <String, Object?>{
    'id': id,
    'parent_id': ?parentId,
    'path': path,
    'depth': depth,
  };

  Map<String, Object?> lifecycle({
    required String phase,
    String? outcome,
    Duration? duration,
  }) => <String, Object?>{
    'id': id,
    'parent_id': ?parentId,
    'path': path,
    'depth': depth,
    'phase': phase,
    'outcome': ?outcome,
    'duration': ?duration,
  };
}

final class _ScopeState {
  _ScopeState({
    required this.family,
    required this.identity,
    required this.inner,
    required this.startedAt,
    required this.startAttrs,
  });

  final _ScopeFamily family;
  final _ScopeIdentity identity;
  final Logger inner;
  final Duration startedAt;
  final Map<String, Object?> startAttrs;
  bool _terminal = false;

  bool get isTerminal => _terminal;

  void _abandon() {
    _terminal = true;
  }

  void end({
    required Map<String, Object?> derivedAttrs,
    required Map<String, Object?> terminalAttrs,
    required Object? error,
    required StackTrace? stackTrace,
    required bool contained,
  }) {
    if (_terminal) return;
    final duration = family.timeSource.monotonicNow() - startedAt;
    final outcome = error == null
        ? LifecycleOutcome.success
        : LifecycleOutcome.failure;
    _finish(
      derivedAttrs: derivedAttrs,
      terminalAttrs: terminalAttrs,
      outcome: outcome,
      duration: duration,
      error: error,
      stackTrace: stackTrace,
      contained: contained,
    );
  }

  void cancel({
    required Map<String, Object?> derivedAttrs,
    required Map<String, Object?> terminalAttrs,
    required bool contained,
  }) {
    if (_terminal) return;
    final duration = family.timeSource.monotonicNow() - startedAt;
    _finish(
      derivedAttrs: derivedAttrs,
      terminalAttrs: terminalAttrs,
      outcome: LifecycleOutcome.cancelled,
      duration: duration,
      contained: contained,
    );
  }

  void _finish({
    required Map<String, Object?> derivedAttrs,
    required Map<String, Object?> terminalAttrs,
    required LifecycleOutcome outcome,
    required Duration duration,
    required bool contained,
    Object? error,
    StackTrace? stackTrace,
  }) {
    _terminal = true;
    final callerAttrs = mergeAttrs(
      mergeAttrs(startAttrs, derivedAttrs),
      terminalAttrs,
    );
    final attrs = mergeAttrs(callerAttrs, {
      logsmithAttrKey: {
        logsmithScopeAttrKey: identity.lifecycle(
          phase: 'end',
          outcome: outcome.wireName,
          duration: duration,
        ),
      },
    });
    void emit() => inner.log(
      outcome.level,
      '${outcome.messagePrefixFor('scope')}: ${identity.label}',
      attrs: attrs,
      error: error,
      stackTrace: stackTrace,
    );
    if (contained) {
      emitLifecycleContained('scope end failed', emit);
    } else {
      emit();
    }
  }
}

final class _ScopeLogger extends ScopeLogger {
  _ScopeLogger._(this._inner, this._state, this._derivedAttrs, {super.name}) {
    final inner = timerBindingOf(_inner);
    if (inner != null) {
      registerTimerCapability(this, TimerBinding(inner.family, this));
    }
  }

  final Logger _inner;
  final _ScopeState _state;
  final Map<String, Object?> _derivedAttrs;

  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    final incomingLogsmith = attrs[logsmithAttrKey];
    final callSite = attrs.containsKey(logsmithAttrKey)
        ? <String, Object?>{
            for (final entry in attrs.entries)
              if (entry.key != logsmithAttrKey) entry.key: entry.value,
          }
        : attrs;
    final callerAttrs = mergeAttrs(
      mergeAttrs(_state.startAttrs, _derivedAttrs),
      callSite,
    );
    final logsmith = <String, Object?>{
      if (incomingLogsmith is Map)
        for (final entry in incomingLogsmith.entries)
          '${entry.key}': entry.value,
      logsmithScopeAttrKey: _state.identity.membership(),
    };
    final forwarded = mergeAttrs(callerAttrs, {logsmithAttrKey: logsmith});
    _inner.log(
      level,
      message,
      attrs: forwarded,
      error: error,
      stackTrace: stackTrace,
    );
  }

  @override
  ScopeLogger withAttrs(Map<String, Object?> attrs) {
    final snapshot = snapshotLifecycleAttrs(attrs);
    return _ScopeLogger._(
      _inner,
      _state,
      mergeAttrs(_derivedAttrs, snapshot),
      name: name,
    );
  }

  @override
  void end({Map<String, Object?> attrs = const {}}) {
    if (_state.isTerminal) return;
    final terminalAttrs = snapshotLifecycleAttrs(attrs);
    _state.end(
      derivedAttrs: _derivedAttrs,
      terminalAttrs: terminalAttrs,
      error: null,
      stackTrace: null,
      contained: false,
    );
  }

  @override
  void cancel({Map<String, Object?> attrs = const {}}) {
    if (_state.isTerminal) return;
    final terminalAttrs = snapshotLifecycleAttrs(attrs);
    _state.cancel(
      derivedAttrs: _derivedAttrs,
      terminalAttrs: terminalAttrs,
      contained: false,
    );
  }

  void _emitBegin({required bool contained}) {
    final attrs = mergeAttrs(_state.startAttrs, {
      logsmithAttrKey: {
        logsmithScopeAttrKey: _state.identity.lifecycle(phase: 'begin'),
      },
    });
    void emit() => _state.inner.log(
      Level.info,
      'scope started: ${_state.identity.label}',
      attrs: attrs,
    );
    if (contained) {
      emitLifecycleContained('scope start failed', emit);
    } else {
      emit();
    }
  }

  void _endContained({Object? error, StackTrace? stackTrace}) {
    _state.end(
      derivedAttrs: _derivedAttrs,
      terminalAttrs: const <String, Object?>{},
      error: error,
      stackTrace: stackTrace,
      contained: true,
    );
  }
}

_ScopeLogger _beginScope(
  Logger logger,
  String label,
  Map<String, Object?> attrs, {
  required bool containEmission,
}) {
  final startAttrs = snapshotLifecycleAttrs(attrs);
  final Logger inner;
  final _ScopeFamily family;
  final _ScopeIdentity? parent;

  // Unwrap grouped wrappers so nesting a scope through a grouped scope logger
  // keeps grouped attrs while using the parent scope's identity and family.
  final groupedPath = <String>[];
  var probe = logger;
  while (true) {
    final grouped = groupedLoggerStateOf(probe);
    if (grouped == null) break;
    groupedPath.addAll(grouped.path);
    probe = grouped.inner;
  }

  if (probe is _ScopeLogger) {
    family = probe._state.family;
    parent = probe._state.identity;
    inner = groupedPath.isEmpty
        ? probe._inner
        : groupedLoggerFor(probe._inner, groupedPath);
  } else {
    inner = logger;
    final binding = timerBindingOf(logger);
    family = _familyFor(
      logger,
      binding?.family.timeSource ?? _fallbackTimeSource,
    );
    parent = null;
  }
  final path = List<String>.unmodifiable(<String>[...?parent?.path, label]);
  final identity = _ScopeIdentity(
    id: family.allocateId(),
    parentId: parent?.id,
    label: label,
    path: path,
    depth: path.length,
  );
  final state = _ScopeState(
    family: family,
    identity: identity,
    inner: inner,
    startedAt: family.timeSource.monotonicNow(),
    startAttrs: startAttrs,
  );
  final scope = _ScopeLogger._(
    inner,
    state,
    const <String, Object?>{},
    name: inner.name,
  );
  try {
    scope._emitBegin(contained: containEmission);
  } catch (_) {
    state._abandon();
    rethrow;
  }
  return scope;
}

_ScopeFamily _familyFor(Logger logger, TimeSource timeSource) {
  final existing = _scopeFamilies[logger];
  if (existing != null) return existing;
  final family = _ScopeFamily(timeSource);
  _scopeFamilies[logger] = family;
  return family;
}
