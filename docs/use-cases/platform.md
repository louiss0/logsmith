# Platform support and portable imports

logsmith separates its platform-independent logging core from native-oriented destinations so application code can choose the smallest import that matches its needs.

## Entrypoints

| Import | Scope | Contents |
| --- | --- | --- |
| `package:logsmith/logsmith_core.dart` | Portable core | `Logger`, `Record`, `Level`, `IsolateIdentity` data, `CompositeLogger`, `AsyncLogger`, `CallbackLogger`, `SilentLogger`, `RuntimeController`, `ControlledLogger`, `RepeatCoalescingPolicy`, `RuntimeControlCounters`, `GroupedLogger`, `LoggerGrouping`, `groupAttrs`, `ScopeLogger`, `VisualScopeOperations`, `SinkLogger`, `TimerLogger` with `TimerHandle`, `MeasurementContext`, and timer operations, `TimeSource` with `SystemTimeSource`/`ManualTimeSource`, error-handler typedefs, `PrintCapture` with `CaptureErrorHandler`, and the abstract `RecordSerializer` seam. |
| `package:logsmith/logsmith.dart` | Native superset | The portable core (including the abstract `RecordSerializer` seam) plus `TerminalLogger`, `MachineLogger`, `FileLogger`, `StdioCapture`, `EnvironmentCapture`, terminal themes, and terminal capability types. |
| `package:logsmith/serialization.dart` | Portable serialization | Concrete serializers (JSON, logfmt, plain text, YAML, TOML, Mace), `FileTextLayout`, `LogfmtNewlineMode`, and `machineRecordToValueTree`. |

Native applications can keep importing `package:logsmith/logsmith.dart`; existing native usage keeps its behavior. Applications that only need the event model and composition import `package:logsmith/logsmith_core.dart` instead. Concrete serializers stay in `package:logsmith/serialization.dart`; the portable core exposes only the abstract `RecordSerializer` seam so portable output can accept caller-supplied serializers without importing concrete implementations.

```dart
import 'package:logsmith/logsmith_core.dart';
import 'package:logsmith/serialization.dart' show JsonRecordSerializer;

Future<void> main() async {
  final records = <Record>[];
  final log = AsyncLogger(CallbackLogger(records.add, name: 'portable'));

  log.info('portable event', attrs: {'ok': true});
  await log.close();

  final serializer = JsonRecordSerializer();
  for (final record in records) {
    print(serializer.encode(record).trimRight());
  }
}
```

## Portable sink output

`SinkLogger` writes complete serialized frames to caller-supplied primary and error `StringSink` instances. It is exported by the portable core and does not assume stdout, stderr, files, browser console methods, or terminal capability. Its default serializer emits compact newline-terminated JSON equivalent to `JsonRecordSerializer()`; callers may supply any `RecordSerializer` seam implementation. See [Portable sink output](sink.md) for routing, serializer, derivation, and failure-containment behavior.

## Conditional platform leaves

Platform-dependent behavior is confined to same-API leaf implementations selected by conditional imports. These leaves do not change public API shapes or expose platform-specific types.

### Isolate identity

`IsolateIdentity` is portable immutable data: `id`, optional `vmId`, optional `name`, and `displayName`.

- On native VM platforms, `IsolateIdentity.capture()` keeps its current behavior and captures the current isolate's identity.
- On platforms without isolate support, including browser JavaScript and Wasm runtimes, `IsolateIdentity.capture()` throws a documented `UnsupportedError` because there is no isolate identity to capture.

### Print capture

`PrintCapture` is portable. Its scoped zone print hook uses `dart:async` only and never claims browser console interception; it captures Dart `print` output in the installed dynamic region and converts each print call into one record. See [Environment capture](environment-capture.md) for record mapping, redirect/tee behavior, nesting, recursion protection, and failure containment.

### Native stdio and combined capture

`StdioCapture` and `EnvironmentCapture` are native-only environment bridges exported only from `package:logsmith/logsmith.dart`; they are not exported from the portable core. `StdioCapture` installs zoned `dart:io` `IOOverrides` for `stdout` and `stderr`, and `EnvironmentCapture` composes that with the portable print zone hook in one scoped dynamic region with a shared recursion guard. Neither intercepts `stdin`, files, sockets, process exit, other `IOOverrides` planes, or embedder-native writes. See [Environment capture](environment-capture.md) for chunk conversion, incremental decoding, fake stream behavior, split construction, per-isolate installation, nesting, and failure containment.

The dependency-boundary test keeps the native stdio capture module out of the web-selected portable-core import graph and checks that `logsmith_core.dart` does not export `StdioCapture` or `EnvironmentCapture`.

### Adapter fallback diagnostics

Adapter output failures and drops are contained. When no error hook is configured, fallback diagnostics are reported through the platform-appropriate output path:

- native VM platforms write to native `stderr`;
- portable runtimes without native stderr write through `print`.

Output failures on either path never escape the logging call. The zone-scoped `runWithAdapterDiagnosticSink` test seam is internal and is not part of the public logger API.

## Browser test evidence and pending web-compatible claim

Browser behavior tests for `package:logsmith/logsmith_core.dart` and `package:logsmith/serialization.dart` exist under `browser_test/`.

- The browser behavior suite under `browser_test/` exercises portable records and deep attr merging, composition adapters, runtime control with pause/replay and repeat coalescing, timers, structural grouping, visual scopes, `SinkLogger`, concrete serializers, `PrintCapture`, and `IsolateIdentity` web behavior.
- Local verification ran the suite in Microsoft Edge (Chromium) 159 on Windows with Dart `3.13.2` under both `dart2js` (`dart test browser_test -p edge -c dart2js`) and `dart2wasm` (`dart test browser_test -p chrome -c dart2wasm` with `CHROME_EXECUTABLE` pointing at the Edge binary).
- `.github/workflows/ci.yml` configures the required matrix in Chrome on `ubuntu-latest` with Dart `3.13.2` and `stable` under both `dart2js` and `dart2wasm`. That exact Chrome-on-Ubuntu matrix is defined in CI but has not been executed in this environment.

The narrow `web-compatible` support claim for `logsmith_core.dart` and `serialization.dart` is therefore pending that CI matrix and must not be read as already established. Until the matrix passes, treat browser support as locally evidenced in Chromium (Edge) under both compilers rather than as a completed support claim.

This is a narrow claim. It is not a browser support claim for `package:logsmith/logsmith.dart` (the native superset), not a Node support claim, and not a browser-console destination claim. Native destinations such as `TerminalLogger`, `MachineLogger`, `FileLogger`, `StdioCapture`, and `EnvironmentCapture` remain absent from the portable core. Browser visual rendering, browser console grouping or styling, severity-to-console-method semantics, and direct browser `console.*` capture are not claimed. Integration recipes are VM-tested only; they may say adapter logic avoids `dart:io`, but no recipe makes an end-to-end browser behavior claim.

## Verification boundary

The repository verifies that the web-selected import graph for `package:logsmith/logsmith_core.dart` avoids web-incompatible platform libraries (`dart:io`, `dart:isolate`, `dart:ffi`, `dart:mirrors`) and external packages, and that the web-selected import graph for `package:logsmith/serialization.dart` also avoids those platform libraries, including its TOML dependency's web-selected loader. The automated dependency-boundary test covers every current portable core module and serialization module, and checks that conditional implementation stays confined to the isolate-capture and fallback-diagnostics leaves and that both branches of each leaf expose the same API.

## Related guides

- [Testing with record capture and deterministic time](testing.md) covers portable test patterns with `logsmith_core.dart`.
- [Environment capture](environment-capture.md) covers the portable print bridge and native stdio capture.
- [Migrating from v2 to v3](../migration-v2-to-v3.md) covers portable imports for applications that do not need native destinations.
- `example/portable_core.dart` and `example/migration/portable_imports.dart` are runnable, compile-checked examples.
