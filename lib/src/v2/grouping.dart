import '../attr.dart';
import '../level.dart';
import 'logger.dart';
import 'timers.dart';

const _reservedLogsmithKey = 'logsmith';

/// A derived logger that places future attrs inside a nested attr namespace.
///
/// Structural attr grouping is ergonomic nested-map construction. It has no
/// operational lifetime, visual grouping, or hidden group metadata: a grouped
/// logger simply wraps its future persistent and call-site attrs in ordinary
/// nested maps that a caller could have written manually.
///
/// Derive a grouped logger with [LoggerGrouping.withGroup] or the instance
/// [withGroup] method. Nested grouping composes deeper paths in order:
///
/// ```dart
/// final log = CallbackLogger((record) {
///   // record.attrs is {'db': {'replica': {'rows': 3}}}
/// }, name: 'checkout');
///
/// final db = log.withGroup('db');
/// db.info('query complete', attrs: {'rows': 3});
///
/// final replica = db.withGroup('replica');
/// replica.info('read', attrs: {'rows': 3});
/// ```
///
/// Persistent attrs added with [withAttrs] and call-site attrs are placed
/// inside the group path and participate in the universal deep recursive merge
/// rules. Structured formats preserve the nesting; text and logfmt keep their
/// existing dotted-key flattening behavior.
///
/// The `logsmith` namespace is reserved for system-emitted structure such as
/// `logsmith.timer` and `logsmith.scope`. The label `logsmith` is rejected at
/// every group depth, and grouped attrs are always nested beneath the group
/// path so they cannot overwrite top-level `logsmith` structure. A top-level
/// `logsmith` value arriving at [log] is passed through at the top level
/// unchanged; this preserves system-emitted payloads when a grouped logger
/// delegates timer capability and timer lifecycle records flow through it.
/// Callers should not construct `logsmith` attrs directly.
///
/// When the wrapped pipeline has timer capability, a grouped logger delegates
/// it: timer operations work through the grouped logger, timer lifecycle
/// records carry the grouped logger's attrs under its namespace path, and the
/// `logsmith.timer` payload stays top-level. Pipelines without timer
/// capability still throw a documented [StateError] for timer operations.
final class GroupedLogger extends Logger
    implements TimerCapability, GroupedLoggerCapability {
  GroupedLogger._(this._inner, this._path, {super.name});

  final Logger _inner;
  final List<String> _path;

  /// Internal: the wrapped logger beneath this namespace path.
  @override
  Logger get groupedInner => _inner;

  /// Internal: the ordered namespace path of this grouped logger.
  @override
  List<String> get groupedPath => _path;

  /// Returns a deeper grouped logger that composes [label] after this path.
  ///
  /// The original grouped logger is not mutated. The label `logsmith` is
  /// reserved for system structure and throws [ArgumentError].
  GroupedLogger withGroup(String label) {
    _checkGroupLabel(label);
    return GroupedLogger._(
      _inner,
      List<String>.unmodifiable([..._path, label]),
      name: name,
    );
  }

  /// Forwards the event to the inner logger with [attrs] nested under the
  /// group path.
  ///
  /// A top-level `logsmith` key is reserved system structure: it is excluded
  /// from grouping and forwarded at the top level unchanged so delegated
  /// timer lifecycle payloads remain top-level.
  @override
  void log(
    Level level,
    String message, {
    Map<String, Object?> attrs = const {},
    Object? error,
    StackTrace? stackTrace,
  }) {
    final hasReserved = attrs.containsKey(_reservedLogsmithKey);
    final forwarded = <String, Object?>{};
    if (hasReserved) {
      final grouping = <String, Object?>{
        for (final MapEntry(:key, :value) in attrs.entries)
          if (key != _reservedLogsmithKey) key: value,
      };
      if (grouping.isNotEmpty) {
        forwarded.addAll(_nestAttrs(_path, grouping));
      }
      forwarded[_reservedLogsmithKey] = attrs[_reservedLogsmithKey];
    } else if (attrs.isNotEmpty) {
      forwarded.addAll(_nestAttrs(_path, attrs));
    }
    _inner.log(
      level,
      message,
      attrs: forwarded,
      error: error,
      stackTrace: stackTrace,
    );
  }

  /// Returns a grouped logger carrying additional persistent attrs inside this
  /// namespace path.
  ///
  /// The original grouped logger is not mutated. Timer family state remains
  /// shared because the wrapped inner logger owns it.
  @override
  GroupedLogger withAttrs(Map<String, Object?> attrs) {
    final nested = attrs.isEmpty
        ? const <String, Object?>{}
        : _nestAttrs(_path, attrs);
    return GroupedLogger._(_inner.withAttrs(nested), _path, name: name);
  }

  /// Internal timer capability bound to this grouped logger.
  ///
  /// Returns `null` when the wrapped pipeline has no timer capability, so
  /// timer operations throw the documented [StateError]. Otherwise the binding
  /// emits lifecycle records through this grouped logger, keeping grouped
  /// attrs under the namespace path and `logsmith.timer` top-level.
  @override
  TimerBinding? get timerBinding {
    final inner = timerBindingOf(_inner);
    return inner == null ? null : TimerBinding(inner.family, this);
  }
}

/// Internal capability exposing a grouped logger's wrapped logger and path.
///
/// This is deliberately not part of the public `logsmith_core.dart` export
/// surface. Scope derivation uses it to preserve grouped attrs when a nested
/// scope is created through a grouped wrapper around a scope logger.
abstract interface class GroupedLoggerCapability {
  /// The logger wrapped by this grouped logger.
  Logger get groupedInner;

  /// The ordered namespace path of this grouped logger.
  List<String> get groupedPath;
}

/// Internal helper that reconstructs a grouped logger for scope derivation.
///
/// This is deliberately not part of the public `logsmith_core.dart` export
/// surface.
Logger groupedLoggerFor(Logger inner, List<String> path) {
  if (path.isEmpty) return inner;
  return GroupedLogger._(
    inner,
    List<String>.unmodifiable(path),
    name: inner.name,
  );
}

/// Structural attr grouping operations for every [Logger].
///
/// `withGroup` returns a derived [GroupedLogger] whose future persistent and
/// call-site attrs are placed inside the named namespace path. The original
/// logger is not mutated. Calling `withGroup` on an existing [GroupedLogger]
/// composes a deeper path in order.
extension LoggerGrouping on Logger {
  /// Returns a derived logger that nests future attrs under [label].
  ///
  /// Nested grouping composes deeper paths in order. The label `logsmith` is
  /// reserved for system structure and throws [ArgumentError].
  GroupedLogger withGroup(String label) {
    final self = this;
    if (self is GroupedLogger) return self.withGroup(label);
    _checkGroupLabel(label);
    return GroupedLogger._(
      self,
      List<String>.unmodifiable([label]),
      name: self.name,
    );
  }
}

/// Nests one attrs object under [label] without affecting future attrs.
///
/// This is the one-shot grouping helper. The returned map is an immutable,
/// normalized snapshot shaped exactly like a nested map written by hand:
/// `groupAttrs('db', {'rows': 3})` returns `{'db': {'rows': 3}}`. The label
/// `logsmith` is reserved for system structure and throws [ArgumentError].
Map<String, Object?> groupAttrs(String label, Map<String, Object?> attrs) {
  _checkGroupLabel(label);
  return Map<String, Object?>.unmodifiable({label: normalizeAttrValue(attrs)});
}

Map<String, Object?> _nestAttrs(List<String> path, Map<String, Object?> attrs) {
  Object? current = Map<String, Object?>.from(attrs);
  for (var index = path.length - 1; index >= 0; index--) {
    current = <String, Object?>{path[index]: current};
  }
  return current as Map<String, Object?>;
}

void _checkGroupLabel(String label) {
  if (label == _reservedLogsmithKey) {
    throw ArgumentError.value(
      label,
      'label',
      'the "logsmith" namespace is reserved for system structure',
    );
  }
}
