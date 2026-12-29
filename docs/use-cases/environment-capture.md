# Environment capture

Environment bridging converts output written outside the `Logger` API into ordinary records for a destination logger. It is explicitly scoped composition: application code chooses the dynamic region where conversion is active. There is no import-time interception, no hidden global monkey-patching, and no browser console interception claim.

The feature has three public primitives:

- `PrintCapture` — portable scoped capture of Dart `print` output, exported from `package:logsmith/logsmith_core.dart` (and re-exported by `package:logsmith/logsmith.dart`).
- `StdioCapture` — native-only scoped capture of `dart:io` `stdout` and `stderr` writes, exported only from `package:logsmith/logsmith.dart`.
- `EnvironmentCapture` — native-only combined bridge that installs print and stdio capture in one scoped dynamic region, exported only from `package:logsmith/logsmith.dart`.

## Portable print capture

`PrintCapture` is part of the portable core (`package:logsmith/logsmith_core.dart`, also re-exported by `package:logsmith/logsmith.dart`). It installs a zone print hook for the body region, converts each `print` call into a record for the destination logger, and returns the body result.

```dart
import 'package:logsmith/logsmith_core.dart';

void main() {
  final log = CallbackLogger((record) {
    // Handle the captured, ordinary Record.
  }, name: 'legacy');

  PrintCapture.run(log, () {
    print('legacy diagnostic');
  });
}
```

```dart
static T run<T>(
  Logger destination,
  T Function() body, {
  Level severity = Level.info,
  bool tee = false,
  CaptureErrorHandler? onError,
});
```

### Record mapping

- Each `print` call becomes one record delivered synchronously at the print boundary, before any later delivery stage.
- The default severity is `Level.info`. Pass `severity` to classify every captured line differently, for example `Level.warning`.
- Source identity lives at the logical path `logsmith.capture.source` with the value `print`, nested under the reserved `logsmith` map as `{'logsmith': {'capture': {'source': 'print'}}}`. Grouping wrappers keep top-level `logsmith` structure top-level, so captured records remain correctly attributed through grouped loggers, and caller attrs cannot overwrite the reserved capture payload.
- Captured records are ordinary records: destination derivation with `withAttrs`, composition adapters, and any later filtering, pause/replay, coalescing, or async delivery apply unchanged.
- Message content is the exact string passed to `print`. Dart's `print` forwards its argument to the zone print hook without adding a terminator, so print capture does not strip characters. A blank `print('')` produces an empty message. Embedded newlines, leading and trailing whitespace, ANSI sequences, and control characters are preserved; nothing is sanitized, trimmed, or normalized. A newline supplied inside the argument stays in the message, and `print('line one\nline two')` is one record with an embedded newline rather than two records.
- Removing writeln-style line terminators belongs to the native stdio capture plane, not to print capture.

### Redirect and tee

- Redirection is the default (`tee: false`): captured output is converted to a record and suppressed from the original print path, so raw and structured output are not duplicated.
- `tee: true` forwards the line to the parent print delegate after conversion, which supports debugging and gradual adoption. Conversion happens first, so structured output precedes the forwarded raw line and ordering is preserved. If conversion or delivery fails, the raw line is still forwarded.

### Scoping, async work, and nesting

- Capture applies only inside the installed dynamic region and only in the isolate where it is installed. Code before or after `PrintCapture.run` keeps printing through its original path. Isolate entry points must install capture separately; cross-isolate aggregation is out of scope.
- `PrintCapture.run` returns the body result, including a `Future` for asynchronous bodies. Zone-compatible asynchronous work started inside the body (continuations after `await`, microtasks, and timers scheduled in the body) retains capture through normal zone semantics.
- Nested capture scopes are lexical innermost-wins. An inner redirecting scope owns capture inside its dynamic region, and an outer scope sees that output only when the inner scope tees into it. When execution leaves the inner body, subsequent code uses the outer scope again, while async callbacks keep the zone in which they were scheduled.
- The helper has no hidden lifecycle: it does not flush or close the destination logger. Users retain logger lifecycle ownership.

### Recursion protection and failures

- Output produced while emitting a captured record is recursion-protected. Print output from the destination logger or an error hook is not captured again; it bypasses capture and is forwarded through the parent print path where possible. The guard is shared across nested capture scopes so an outer bridge does not immediately recapture output emitted by an inner bridge.
- Conversion and destination failures never propagate back through `print`. A failing destination does not break the printing application code.
- Pass the optional additive `onError` hook to observe failures. The `CaptureErrorHandler` receives the error and stack trace and runs on the print call path, so it should return quickly. Exceptions thrown by the hook are contained.
- Without an error hook, failures are reported through guarded fallback diagnostics: native stderr where available and portable `print` otherwise. Fallback diagnostics are guarded against recapture.

## Native stdio capture

`StdioCapture` is native-only: it is exported only from `package:logsmith/logsmith.dart`, not from `package:logsmith/logsmith_core.dart`. It installs zoned `IOOverrides` for `stdout` and `stderr` for the body region and returns the body result.

```dart
import 'dart:io';

import 'package:logsmith/logsmith.dart';

void main() {
  // Construct a real-stream destination before entering capture.
  final log = TerminalLogger.singleLine(name: 'legacy');

  StdioCapture.run(log, () {
    stdout.writeln('legacy stdout');
    stderr.writeln('legacy stderr');
  });
}
```

```dart
static T run<T>(
  Logger destination,
  T Function() body, {
  Level stdoutSeverity = Level.info,
  Level stderrSeverity = Level.warning,
  bool tee = false,
  CaptureErrorHandler? onError,
});
```

### Record mapping and chunk semantics

- `StdioCapture` is write/chunk-oriented. Each string write (`write`, `writeln`, `writeAll`, `writeCharCode`) and each byte chunk added with `add` or `addStream` becomes one record delivered synchronously at the write boundary. There is no logical line buffering: a logical line written in several chunks becomes several records, so unterminated output is never delayed or lost.
- `writeAll` writes its elements and separators as one joined chunk. `addStream` converts each chunk as it arrives and returns the stream-completion future; a source stream error completes that future with the error and stops consuming the stream.
- Default severities are `stdoutSeverity = Level.info` and `stderrSeverity = Level.warning`. Source identity lives at `logsmith.capture.source` with the value `stdout` or `stderr`, nested under the reserved `logsmith` map as `{'logsmith': {'capture': {'source': 'stdout'}}}` or `{'logsmith': {'capture': {'source': 'stderr'}}}`.
- String writes are encoded with the stream's current `encoding` and then decoded through the same incremental path as byte additions, so both APIs funnel through equivalent conversion. A string that the current encoding cannot represent fails like a real `Stdout` write.
- Zero-length raw writes are no-ops: `add([])` and empty `addStream` chunks produce no records. A blank `writeln()` still writes a terminator, so it produces a record with an empty message; `write('')` writes nothing and produces no record.
- Only the line terminator supplied by `writeln` is removed from the message. Embedded newlines, leading and trailing whitespace, ANSI sequences, and control characters are preserved; nothing is sanitized, trimmed, or normalized.
- Byte content uses incremental per-stream decoding with the current encoding, so multibyte characters split across chunks are reconstructed. Malformed or incomplete sequences use normal replacement behavior, and an incomplete trailing sequence is finalized with replacement output at the fake stream close boundary. Changing the stream `encoding` resets the incremental decoder state.
- Captured records are ordinary records for destination derivation, filtering, runtime control, coalescing, async delivery, and fan-out.

### Fake streams and lifecycle

- Redirection is the default: captured output is suppressed from the parent stream. With `tee: true`, the output is converted first and then the original bytes are forwarded to the parent stream. In nested scopes the inner tee forwards raw bytes (including any `writeln` terminator) to the outer stream, which captures them as a raw byte chunk.
- The fake `stdout`/`stderr` objects delegate capability getters such as `hasTerminal`, `terminalColumns`, `terminalLines`, and `supportsAnsiEscapes` to the parent streams so application formatting behavior is not silently changed.
- `encoding` and `lineTerminator` state behave like real `Stdout`, including `\r\n` line-terminator translation for string APIs. `nonBlocking` exposes an equivalent capture view initialized with UTF-8 and without line-ending conversion.
- `flush`, `close`, and `done` are local to the fake wrapper. They never flush, close, or mutate the real process streams, preserving scoped restoration. Closing a fake stream finalizes decoder state; writes after close throw `StateError`, and `addError` follows the `IOSink` contract by completing the fake `done` future with the error rather than forwarding it to the parent stream.
- `stdin`, files, sockets, process exit, and other `IOOverrides` planes are not intercepted. Outer `IOOverrides` for those planes keep working. Direct OS or embedder-native writes outside Dart's `print` and `dart:io` seams are not captured.

### Split construction, nesting, and isolates

- Split construction is canonical: construct a destination logger that should write the real process streams before entering `StdioCapture.run`, and construct foreign objects whose `stdout`/`stderr` reads should be captured inside it. The `stdout` and `stderr` getters are read when they are accessed, so an object that captured a stream in its constructor keeps the stream it saw at construction time. The recursion guard covers the synchronous delivery boundary; asynchronous destination delivery that later writes to a fake stream constructed inside the scope is ordinary foreign output, so construct real-stream destinations before entering capture.
- Capture applies only in the isolate where it is installed. Applications that spawn isolates must install capture separately in each isolate entry point; a new isolate starts in `Zone.root` with no capture, and cross-isolate aggregation is out of scope.
- Nested scopes are lexical innermost-wins, exactly like print capture. Output produced while emitting a captured record is recursion-protected and bypasses capture, forwarding onward to the parent stream where possible. The recursion guard is shared across print and stdio capture scopes so an outer bridge does not immediately recapture output emitted by an inner bridge.
- Conversion and destination failures never propagate back through foreign `stdout` or `stderr` writes. Use the optional additive `onError` hook to observe them, or rely on guarded fallback diagnostics; error-hook output is also guarded against recapture.
- The helper does not flush or close the destination logger and does not close real process streams. Users retain logger lifecycle ownership.

## Combined native capture

`EnvironmentCapture` composes print and stdio capture in one scoped dynamic region with one shared recursion guard and per-source severities. It is native-only and exported only from `package:logsmith/logsmith.dart`.

```dart
import 'dart:io';

import 'package:logsmith/logsmith.dart';

void main() {
  final log = TerminalLogger.singleLine(name: 'legacy');

  EnvironmentCapture.run(log, () {
    print('legacy print');
    stdout.writeln('legacy stdout');
    stderr.writeln('legacy stderr');
  });
}
```

```dart
static T run<T>(
  Logger destination,
  T Function() body, {
  Level printSeverity = Level.info,
  Level stdoutSeverity = Level.info,
  Level stderrSeverity = Level.warning,
  bool tee = false,
  CaptureErrorHandler? onError,
});
```

- Defaults are `printSeverity = Level.info`, `stdoutSeverity = Level.info`, and `stderrSeverity = Level.warning`; source identity is `print`, `stdout`, or `stderr` at `logsmith.capture.source`, nested under the reserved `logsmith` map (`{'logsmith': {'capture': {'source': 'print'}}}` and so on).
- Redirect is the default. `tee: true` forwards print lines to the parent print delegate and stdio bytes to the parent streams after conversion.
- The shared recursion guard means destination output on either plane bypasses capture and is forwarded to the parent print path or parent stream, even when the output comes from the other plane.
- Split construction, per-isolate installation, object-construction timing, innermost-wins nesting, incremental decoding, fake stream behavior, and failure containment follow the print and stdio rules above. `EnvironmentCapture` can be nested with `PrintCapture` and `StdioCapture` in any order.

## Platform scope

- `PrintCapture` is portable. Its zone print hook uses `dart:async` only, and the web-selected portable-core import graph contains no `dart:io` or `dart:isolate`.
- `StdioCapture` and `EnvironmentCapture` are native-only. They are exported only from `package:logsmith/logsmith.dart` and are not part of `package:logsmith/logsmith_core.dart`; the dependency-boundary check keeps the native stdio capture module out of the web-selected core graph.
- Print capture covers Dart `print` only. It does not intercept direct `dart:io` `stdout`/`stderr` writes, direct browser `console.*` calls, or embedder-native output. Stdio capture covers Dart's `dart:io` seams only.
- This is not a browser console destination claim. Portable-core browser behavior tests pass in the required Chrome-on-Ubuntu matrix; see [Platform support and portable imports](platform.md).

## Related guides

- [Platform support and portable imports](platform.md) covers the portable core and native superset entrypoints.
- [Migrating from v2 to v3](../migration-v2-to-v3.md) covers replacing application-local print/stdio interception helpers.
- `example/environment_capture.dart` and `example/migration/environment_capture_replacement.dart` are runnable, compile-checked examples.
