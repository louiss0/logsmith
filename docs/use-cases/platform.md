# Platform support and portable imports

logsmith separates its platform-independent logging core from native-oriented destinations so application code can choose the smallest import that matches its needs.

## Entrypoints

| Import | Scope | Contents |
| --- | --- | --- |
| `package:logsmith/logsmith_core.dart` | Portable core | `Logger`, `Record`, `Level`, `IsolateIdentity` data, `CompositeLogger`, `AsyncLogger`, `CallbackLogger`, `SilentLogger`, `SinkLogger`, `TimerLogger` with `TimerHandle` and timer operations, `TimeSource` with `SystemTimeSource`/`ManualTimeSource`, error-handler typedefs, `PrintCapture` with `CaptureErrorHandler`, and the abstract `RecordSerializer` seam. |
| `package:logsmith/logsmith.dart` | Native superset | The portable core plus `TerminalLogger`, `MachineLogger`, `FileLogger`, `StdioCapture`, `EnvironmentCapture`, terminal themes, and terminal capability types. |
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

## Verification boundary

The repository verifies that the web-selected import graph for `package:logsmith/logsmith_core.dart` avoids web-incompatible platform libraries (`dart:io`, `dart:isolate`, `dart:ffi`, `dart:mirrors`) and external packages. The automated dependency-boundary test also checks that conditional implementation stays confined to the isolate-capture and fallback-diagnostics leaves and that both branches of each leaf expose the same API.

That import-graph check is not a browser support claim. Browser JavaScript and Wasm runtime verification requires separate runtime evidence; until that evidence is recorded, this documentation does not claim that the portable core or serialization API is web-compatible, and it makes no Node, full-package browser, or browser-console destination claim.
