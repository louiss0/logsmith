# Migrating from logsmith v2 to v3

logsmith 3.0.0 is mostly source-compatible with v2, but it is a major version because one core behavior changes: every attr layer now uses universal deep recursive merge rules, so a nested-map collision merges instead of replacing the whole map. The platform split, runtime control, grouping, visual scopes, timers, portable sink output, environment capture, and integration recipes are additive.

Existing native imports of `package:logsmith/logsmith.dart`, existing use-case logger construction, and existing lifecycle behavior continue to compile and work. The v1 pipeline API is not restored; see [Migrating from logsmith v1 to v2](migration-v1-to-v2.md) if you are coming from v1.

The compile-checked examples in this guide live under [`example/migration/`](../example/migration/). Each one is analyzed by the test suite and runs to completion.

## Imports

v3 keeps the v2 imports and adds a portable core entrypoint:

```dart
import 'package:logsmith/logsmith.dart'; // Native superset (v2-compatible import)
import 'package:logsmith/logsmith_core.dart'; // Portable core, no native destinations
import 'package:logsmith/serialization.dart'; // Portable concrete serializers
```

- `package:logsmith/logsmith.dart` is the native-oriented superset: the portable core plus `TerminalLogger`, `MachineLogger`, `FileLogger`, `StdioCapture`, `EnvironmentCapture`, terminal themes, and terminal capability types.
- `package:logsmith/logsmith_core.dart` is the portable core: the event model, composition adapters, runtime control, grouping, visual scopes, timers, time sources, `SinkLogger`, `PrintCapture`, and the abstract `RecordSerializer` seam.
- `package:logsmith/serialization.dart` remains the portable advanced serializer surface with the concrete serializers and machine-schema conversion.

See [Platform support and portable imports](use-cases/platform.md) for the exact entrypoint contents, the current browser test evidence, and the pending narrow web-compatible claim.

## Migration tasks

### 1. Review nested attr collisions (the breaking change)

Attr precedence is unchanged: later layers win over earlier layers, in the order zone attrs, earlier persistent attrs, later `withAttrs` attrs, and call-site attrs. What changed is the collision rule when both sides are maps:

- in v2, a later attr value replaced the earlier value wholesale for the same key;
- in v3, colliding maps merge recursively at every nesting level;
- scalar values and explicit nulls still replace earlier values;
- when only one side of a collision is a map, the later value replaces the earlier value;
- explicit null remains distinct from absence.

The same deep recursive merge applies to zone, persistent, derived, grouped, and call-site attrs, and to system-owned layers such as scope and timer attrs.

```dart
final log = logger.withAttrs({
  'db': {'host': 'db.internal', 'port': 5432},
});
log.info('query', attrs: {
  'db': {'port': 6000},
});
// v2 attrs: {'db': {'port': 6000}} — 'host' was dropped
// v3 attrs: {'db': {'host': 'db.internal', 'port': 6000}}
```

If v2 code relied on replacing a whole nested map to remove earlier keys, either:

- pass an explicit scalar or `null` for the key you want to replace, or
- build the complete nested map at one layer and avoid colliding nested maps, or
- use a different attr key so the old nested map is not merged.

There is no opt-out flag. `example/migration/deep_attr_merging.dart` runs this scenario, including the scalar, explicit-null, and mixed map/non-map collision cases.

### 2. Replace handwritten minimum-level or filtering loggers with runtime control

In v2, filtering usually meant a custom `Logger` subclass that compared `level` to a fixed minimum and forwarded the rest. That pattern bypassed runtime configurability and had to reimplement derivation and lifecycle behavior. In v3, generic filtering is runtime control:

```dart
final controller = RuntimeController();
final log = ControlledLogger(destination, controller: controller);

controller.minimumLevel = Level.warning; // Inclusive numeric minimum level
controller.enabled = false; // Suppresses every event, including fatal
controller.pause(); // Holds validated events in a bounded replay buffer
controller.resume(); // Replays buffered events in order
```

- Defaults suppress nothing: `minimumLevel` is `Level.trace`, `enabled` is `true`, `paused` is `false`, and `repeatPolicy` is `null`.
- Filtering is inclusive and numeric. `Level.info` and `Level.success` share value `0`, so a numeric threshold cannot distinguish them.
- `withAttrs` derivations share the controller, replay state, and repeat-burst state.
- Pause holds delivery; filtering and repeat decisions are evaluated at replay time.
- `controller.counters` exposes immutable `filtered`, `replayDropped`, `replayed`, and `coalesced` counts, and optional `onFiltered`, `onReplayDropped`, `onReplayed`, and `onCoalesced` hooks observe decisions with failures contained.

Canonical composition is `timed(control(async(destination)))`: put `ControlledLogger` outside `AsyncLogger` so suppressed events never consume queue capacity. Wrapping a `CompositeLogger` controls the whole fan-out; wrapping individual children gives per-destination controls. See [Runtime control](use-cases/runtime-control.md) and `example/migration/runtime_control_filtering.dart`.

### 3. Replace ad-hoc repeated-message handling with repeat coalescing

v2 applications that suppressed repeated messages usually kept their own counters or timestamps per message. In v3, assign a `RepeatCoalescingPolicy` to a `RuntimeController`:

```dart
final time = ManualTimeSource();
final controller = RuntimeController(timeSource: time)
  ..repeatPolicy = const RepeatCoalescingPolicy(
    window: Duration(seconds: 5),
    passThrough: 2,
  );
final log = ControlledLogger(destination, controller: controller);

log.warning('upstream timeout'); // Emitted (1 of 2)
log.warning('upstream timeout'); // Emitted (2 of 2)
log.warning('upstream timeout'); // Suppressed and counted
time.advance(const Duration(seconds: 5)); // Quiet window expires
// One summary is emitted at the repeated record's level with
// logsmith.repeat: {suppressed: 1, window: 5s, pass_through: 2}
```

- Repeat coalescing is disabled until a policy is assigned.
- `passThrough` counts total consecutive occurrences including the first.
- `window` is a sliding inactivity window; matching repeats extend the burst.
- The default repeat identity covers logger name, level, message, normalized attrs, and error type/message. Timestamp, caller, and stack trace do not participate. A caller-supplied `key` can override identity.
- Distinct events are never rate-limited, and filtered or disabled events do not update repeat state.
- A burst that suppressed at least one repetition emits one structured summary when it ends. Summary facts live under the reserved `logsmith.repeat` attr with `suppressed`, `window`, and `pass_through`.
- Inject `ManualTimeSource` in tests so windows advance deterministically; production uses `SystemTimeSource`.

See [Runtime control](use-cases/runtime-control.md) and `example/migration/repeat_coalescing.dart`.

### 4. Use portable imports when native destinations are not needed

Native applications can keep `package:logsmith/logsmith.dart` unchanged. Applications that only need the event model and composition can depend on the smaller portable surface:

```dart
import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith/serialization.dart' show JsonRecordSerializer;

void main() {
  final records = <Record>[];
  final log = CallbackLogger(records.add, name: 'portable');
  log.info('portable event', attrs: {'ok': true});
}
```

- `logsmith_core.dart` exports `Logger`, `Record`, `Level`, attrs, `IsolateIdentity` data, `CompositeLogger`, `AsyncLogger`, `CallbackLogger`, `SilentLogger`, `RuntimeController`, `ControlledLogger`, `RepeatCoalescingPolicy`, `SinkLogger`, `TimerLogger` and timer operations, `TimeSource`/`SystemTimeSource`/`ManualTimeSource`, `GroupedLogger`/`withGroup`/`groupAttrs`, `ScopeLogger` and visual scope operations, `PrintCapture`, and the abstract `RecordSerializer` seam.
- `serialization.dart` remains the portable place for concrete serializers (JSON, logfmt, plain text, YAML, TOML, Mace) and machine-schema conversion.
- Native destinations (`TerminalLogger`, `MachineLogger`, `FileLogger`), terminal themes, `StdioCapture`, and `EnvironmentCapture` stay in `logsmith.dart`.

`IsolateIdentity` remains portable immutable data. `IsolateIdentity.capture()` keeps native VM behavior and throws `UnsupportedError` on platforms without isolate support. See `example/migration/portable_imports.dart`.

### 5. Replace application-local print/stdio interception with environment capture

If v2 code installed its own `runZoned` print override or `IOOverrides` wrapper to route foreign output into a logger, replace that helper with the scoped environment bridge:

```dart
import 'dart:io';
import 'package:logsmith/logsmith.dart';

void main() {
  final log = TerminalLogger.singleLine(name: 'legacy');

  // Portable: Dart print only.
  PrintCapture.run(log, () {
    print('captured print line');
  });

  // Native: dart:io stdout and stderr writes.
  StdioCapture.run(log, () {
    stdout.writeln('captured stdout line');
    stderr.writeln('captured stderr line');
  });

  // Native: print plus stdio in one scoped region.
  EnvironmentCapture.run(log, () {
    print('captured print line');
    stdout.writeln('captured stdout line');
  });
}
```

- `PrintCapture` is portable and covers Dart `print` only. It does not intercept direct browser `console.*` calls.
- `StdioCapture` and `EnvironmentCapture` are native-only and exported only from `logsmith.dart`. They cover Dart `dart:io` `stdout`/`stderr` seams, not `stdin`, files, sockets, or embedder-native output.
- Redirection is the default; `tee: true` forwards the raw output to the original print or stdio path after conversion.
- Captured source identity lives at the logical path `logsmith.capture.source` with `print`, `stdout`, or `stderr`, nested under the reserved `logsmith` map as `{'logsmith': {'capture': {'source': 'print'}}}`. Grouping wrappers keep the reserved capture payload top-level.
- Nested scopes are lexical innermost-wins, capture is per-isolate, and capture-emission output is recursion-protected so destination or hook failures never propagate back through foreign writes.
- Construct real-stream destination loggers before entering `StdioCapture.run` and foreign objects inside it when their stream reads should be captured.
- Capture never flushes or closes the destination logger or the real process streams.

See [Environment capture](use-cases/environment-capture.md) and `example/migration/environment_capture_replacement.dart`.

### 6. Add timers and visual scopes through composition

Timers and visual scopes are explicit adapters and objects; they are not part of the base `Logger` interface and there is no hidden zone or global registry.

```dart
final time = ManualTimeSource();
final controller = RuntimeController(timeSource: time)
  ..minimumLevel = Level.info;
final destination = AsyncLogger(CallbackLogger(records.add, name: 'checkout'));

// Canonical composition: measurement before control before async delivery.
final log = TimerLogger(
  ControlledLogger(destination, controller: controller),
  timeSource: time,
);

final load = log.startTimer('load', attrs: {'route': '/orders'});
time.advance(const Duration(milliseconds: 12));
load.end(attrs: {'rows': 3});

final total = log.time('request', (measure) {
  return measure.time('query', (_) => 3);
});

final scope = log.startScope('checkout', attrs: {'order_id': 'ord-1'});
final payment = scope.startTimer('payment');
time.advance(const Duration(milliseconds: 5));
payment.end();
scope.end();
```

- `TimerLogger` wraps any logger. Named timers use `startTimer`, `endTimer`, and `cancelTimer`; scoped operations use `startOperation`, `time`, and `timeAsync` with a `MeasurementContext` for nested children.
- Timer facts live under `logsmith.timer`: `id`, `label`, `phase`, typed `duration`, `outcome`, and nested `parent_id`/`path`/`depth`. Durations are computed synchronously before delivery.
- `ScopeLogger` objects represent operational lifetimes. Records carry stable membership under `logsmith.scope`; begin/end lifecycle records add `phase`, `outcome`, and typed `duration`.
- Scopes and grouping delegate timer capability when the inner pipeline is timer-capable. Grouped attrs nest under the group path while `logsmith.timer` and `logsmith.scope` stay top-level.
- There is no timeout, hidden finalization, garbage-collection finalization, or close-time cancellation for timers, operations, or scopes. First terminal outcome wins.
- Use `ManualTimeSource` for deterministic timer and scope durations in tests; `SystemTimeSource` is the production default.

See [Timers](use-cases/timers.md), [Visual scopes](use-cases/scopes.md), [Structural attr grouping](use-cases/grouping.md), and `example/migration/timer_scope_composition.dart`.

## Source compatibility expectations

- Existing native imports of `package:logsmith/logsmith.dart` continue to compile.
- Existing use-case logger construction and lifecycle behavior remain source-compatible.
- `package:logsmith/logsmith_core.dart`, `serialization.dart`, and the new feature APIs are additive.
- The breaking semantic change is nested-map attr collision merging. Code that relied on whole-map replacement must be updated as described above.
- Custom controlled-inheritance implementations remain responsible for validation, immutable derivation, snapshotting, containment, and lifecycle behavior. The new `RuntimeController` and `ControlledLogger` do not change that contract.
- The v1 pipeline API (`Handler`, `StreamPolicy`, `FileSink`, `AsyncHandler`, `Emitter`, and related types) is not restored. See [Migrating from logsmith v1 to v2](migration-v1-to-v2.md) for the v1 migration inventory.

## Support claims

- Existing native VM platform support remains.
- Browser behavior tests for `package:logsmith/logsmith_core.dart` and `package:logsmith/serialization.dart` exist under `browser_test/` and passed locally in Microsoft Edge (Chromium) on Windows under `dart2js` and `dart2wasm`. The required Chrome-on-Ubuntu matrix (Dart `3.13.2` and `stable` under both `dart2js` and `dart2wasm`) is configured in `.github/workflows/ci.yml` but has not been executed in this environment, so the narrow `web-compatible` support claim is pending that matrix and is not asserted as already established.
- This is not a Node support claim, not a full-package browser-support claim, and not a browser-console destination claim. Native destinations and `StdioCapture`/`EnvironmentCapture` remain native-only.
- Integration recipes are compile-checked, controlled in-process examples, not published integration packages. Version evidence is exact for `http: 1.7.0`, `dio: 5.11.1`, `bloc: 9.2.2`, and `riverpod: 3.5.0`, and uses floating major lanes resolved to `sentry 9.30.2` and `sentry 10.10.0`. No recipe makes an end-to-end browser or live-network claim.

## Compile-checked migration examples

| Topic | Example |
| --- | --- |
| Nested attr deep-merge change | [`example/migration/deep_attr_merging.dart`](../example/migration/deep_attr_merging.dart) |
| Runtime control filtering | [`example/migration/runtime_control_filtering.dart`](../example/migration/runtime_control_filtering.dart) |
| Repeat coalescing | [`example/migration/repeat_coalescing.dart`](../example/migration/repeat_coalescing.dart) |
| Portable imports | [`example/migration/portable_imports.dart`](../example/migration/portable_imports.dart) |
| Environment capture replacement | [`example/migration/environment_capture_replacement.dart`](../example/migration/environment_capture_replacement.dart) |
| Timer and scope composition | [`example/migration/timer_scope_composition.dart`](../example/migration/timer_scope_composition.dart) |

See also [Testing with record capture and deterministic time](use-cases/testing.md) for `CallbackLogger`, immutable `Record` assertions, `SilentLogger`, and `ManualTimeSource`.
