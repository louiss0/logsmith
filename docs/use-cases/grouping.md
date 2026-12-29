# Structural attr grouping

Structural attr grouping is ergonomic nested-map construction. It is not a lifecycle, visual grouping, or record-metadata concept: grouped attrs are ordinary nested maps that a caller could have written by hand, with no hidden group metadata. It is portable and exported from `package:logsmith/logsmith_core.dart` (and re-exported by `package:logsmith/logsmith.dart`).

```dart
import 'package:logsmith/logsmith_core.dart';

void main() {
  final records = <Record>[];
  final log = CallbackLogger(records.add, name: 'checkout');

  final grouped = log.withGroup('db');
  final nested = grouped.withGroup('replica');

  log.info('query complete', attrs: groupAttrs('db', {'rows': 3}));
  nested.info('read replica', attrs: {'lag_ms': 2});
}
```

`example/structural_groups.dart` is a runnable, compile-checked version covering derivation, collisions, nulls, nested paths, formats, reserved structure, and timer interaction.

## Public API

```dart
final class GroupedLogger extends Logger { /* implementation-defined */ }

extension LoggerGrouping on Logger {
  GroupedLogger withGroup(String label);
}

Map<String, Object?> groupAttrs(String label, Map<String, Object?> attrs);
```

- `withGroup(label)` returns a derived `GroupedLogger` whose future persistent and call-site attrs are placed inside the `label` namespace path. The original logger is not mutated and independent grouped loggers do not affect each other.
- Calling `withGroup` on an existing `GroupedLogger` composes a deeper path in order: `log.withGroup('db').withGroup('replica')` places attrs at `db.replica`.
- `withAttrs` on a `GroupedLogger` returns a `GroupedLogger` that preserves the namespace path and adds persistent attrs inside it.
- `groupAttrs(label, attrs)` is the one-shot helper. It nests one attrs object under `label` without affecting future attrs, and returns an immutable normalized snapshot.

## Namespace contexts and representation

```dart
final db = log.withGroup('db').withAttrs({
  'host': 'db.internal',
  'pool': {'min': 1, 'max': 8},
});

db.info('query complete', attrs: {
  'port': 6000,
  'pool': {'max': 16},
});
// attrs: {
//   'db': {
//     'host': 'db.internal',
//     'port': 6000,
//     'pool': {'min': 1, 'max': 16},
//   },
// }
```

Grouped attrs use the universal deep recursive merge rules shared by zone, persistent, derived, and call-site attrs:

- colliding maps merge recursively;
- scalar values and explicit nulls replace earlier values;
- when only one side of a collision is a map, the later value replaces the earlier value;
- explicit null remains distinct from absence.

Because the representation is an ordinary nested map, structured formats such as JSON preserve nesting, while text and logfmt retain their normal dotted-key flattening behavior (`db.rows=3`, `attrs.db.rows=3`).

## Reserved `logsmith` structure

The `logsmith` namespace is reserved for system-emitted structure such as `logsmith.timer` and the visual-scope `logsmith.scope` payload. Caller grouping attrs cannot overwrite it:

- the label `logsmith` is rejected at every group depth by both `withGroup` and `groupAttrs` (`ArgumentError`);
- grouped persistent and call-site attrs are always nested beneath the group path, so a `logsmith` key in grouping attrs becomes ordinary data under that path rather than top-level reserved structure;
- a top-level `logsmith` value arriving at a grouped logger's `log` call is treated as reserved system structure and passed through at the top level unchanged, never nested under the group path.

That last rule is what keeps delegated timer and visual-scope lifecycle payloads top-level. Callers should not construct `logsmith` attrs directly; timer and scope APIs own that namespace.

## Timer capability delegation

A `GroupedLogger` delegates timer capability when its wrapped pipeline has a `TimerLogger`. Timer operations work through grouped loggers, lifecycle records carry the grouped logger's attrs nested under its namespace path, and the `logsmith.timer` payload stays top-level:

```dart
final time = ManualTimeSource();
final timed = TimerLogger(
  CallbackLogger((record) {
    // record.attrs:
    // {
    //   'db': {'route': '/orders', 'rows': 3},
    //   'logsmith': {'timer': {...}},
    // }
  }, name: 'checkout'),
  timeSource: time,
);

final grouped = timed.withGroup('db');
final handle = grouped.startTimer('query', attrs: {'route': '/orders'});
time.advance(const Duration(milliseconds: 12));
handle.end(attrs: {'rows': 3});
```

Timer family state is shared across grouped derivations, just as it is across `withAttrs` derivations. A grouped logger whose wrapped pipeline has no timer capability still throws the documented `StateError` for timer operations.

## Relationship to visual scopes

Structural attr grouping is distinct from a visual scope. A visual scope is a named operational lifetime with membership and visual rendering; structural grouping is only nested-map construction. Visual scopes use the same structural mechanism under the reserved `logsmith.scope` namespace, and grouped attrs are always kept out of that reserved top-level structure.

## Related guides

- [Visual scopes](scopes.md) covers operational lifetimes and membership.
- [Timers](timers.md) covers named timers and scoped operations that delegate through grouped loggers.
- [Migrating from v2 to v3](../migration-v2-to-v3.md) covers the universal deep attr merge behavior change.
- `example/structural_groups.dart` and `example/migration/deep_attr_merging.dart` are runnable, compile-checked examples.
