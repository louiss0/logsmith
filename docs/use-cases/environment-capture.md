# Environment capture

Environment bridging converts output written outside the `Logger` API into ordinary records for a destination logger. It is explicitly scoped composition: application code chooses the dynamic region where conversion is active. There is no import-time interception, no hidden global monkey-patching, and no browser console interception claim.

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
- Source identity is recorded in the `logsmith.capture.source` attr with the value `print`.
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
- Pass `onError` to observe failures. The `CaptureErrorHandler` receives the error and stack trace and runs on the print call path, so it should return quickly. Exceptions thrown by the hook are contained.
- Without an error hook, failures are reported through guarded fallback diagnostics: native stderr where available and portable `print` otherwise. Fallback diagnostics are guarded against recapture.

### Platform scope

- `PrintCapture` is portable. Its zone print hook uses `dart:async` only, and the web-selected portable-core import graph contains no `dart:io` or `dart:isolate`.
- Print capture covers Dart `print` only. It does not intercept direct `dart:io` `stdout`/`stderr` writes, direct browser `console.*` calls, or embedder-native output. Capturing stdio streams is a native-only concern on the `package:logsmith/logsmith.dart` surface.
- This is not a browser console destination claim. Browser runtime verification of the portable core is separate evidence from this feature.
