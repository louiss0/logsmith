# Decide machine-stream logger behavior

Type: grilling
Status: resolved
Blocked by: 02

## Question

Decide the exact machine/stream logger: its public name, constructor shapes for JSON and logfmt, stdout/stderr routing, color behavior, whether output is guaranteed line-oriented, and how machine-consumer detection interacts with structured formats.

## Comments

- 2026-12-01: Claimed the ticket and inspected the v1 JSON/logfmt encoders, value-tree schema, level model, routing implementation, sink behavior, machine-consumer ADR, and prior v1 stream-policy decisions.
- 2026-12-01 round 1: The user chose the minimal constructor surface (`MachineLogger(...)` plus `.logfmt()`), format-dependent line behavior, `stderrThreshold` routing, and always-plain machine output with no detection interaction.
- 2026-12-01 round 2: The user initially chose literal logfmt continuations, a JSON indentation parameter, a stable additive schema, and both string and numeric level representations.
- 2026-12-01 round 3: After challenging the data-fidelity consequences, the user explicitly confirmed v1 visual logfmt continuations. The user chose the `jsonIndent` knob, `level` plus `levelValue`, and terminal-parity metadata knobs.
- 2026-12-01 round 4: The user chose fixed UTC ISO timestamps, string-only errors and stack traces, v1 attrs layout/flattening, and non-contractual field ordering.
- 2026-12-01 round 5: The user chose one write per event where possible, no routine flush, per-stream-only ordering, and locked the proposed constructor surface.
- 2026-12-01: The user confirmed the complete `MachineLogger` contract.

## Answer

`MachineLogger` is the machine-oriented stdout/stderr use-case logger. It emits explicit structured formats and never adapts its format or styling based on terminal or machine-consumer detection.

Constructor surface:

```dart
final class MachineLogger extends Logger {
  MachineLogger({
    super.name,
    int? jsonIndent,
    Level? stderrThreshold = Level.warning,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });

  MachineLogger.logfmt({
    super.name,
    Level? stderrThreshold = Level.warning,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });
}
```

Simple use:

```dart
final log = MachineLogger(name: 'worker');
log.info('job started', attrs: {'job_id': 'job-42'});

final logfmt = MachineLogger.logfmt(name: 'worker');
```

Format behavior:

- Plain `MachineLogger(...)` is the hidden-default JSON constructor.
- `jsonIndent: null` means compact JSON Lines: one physical line per event.
- Non-null `jsonIndent` is a number of spaces per nesting level, must be nonnegative, and explicitly makes output multiline rather than JSON Lines.
- `MachineLogger.logfmt(...)` selects logfmt.
- There is no `.json()` alias, format enum, color mode, theme knob, rendering-kind constructor, sink/handler seam, truncation knob, or machine-detection setting.
- Machine output never adds ANSI/OSC styling or terminal control sequences, and machine-consumer detection does not alter format or behavior.
- Every event is terminated by a newline.
- logfmt uses v1-style visual multiline continuations unconditionally for newline-containing strings: lines are joined with `\n  │ ` inside the quoted value. This is presentation-transformed data, explicitly chosen rather than byte-for-byte-preserving multiline data.
- logfmt otherwise preserves v1 quoting, dotted-key flattening, compact-JSON list representation, explicit nulls, and empty-attrs omission.

Stable additive schema:

Core machine fields are contractual. v2 may add fields, but may not remove, rename, or incompatibly change existing field meanings.

```json
{
  "level": "WARN",
  "levelValue": 4,
  "time": "2026-01-01T00:00:00.000Z",
  "message": "message",
  "name": "optional-name",
  "attrs": {},
  "error": "optional error string",
  "stackTrace": "optional stack string",
  "caller": "optional caller string",
  "isolate": {
    "id": 7,
    "vmId": "optional-vm-id",
    "name": "optional-isolate-name"
  }
}
```

Schema details:

- `level` is `Level.name`, including custom level names.
- `levelValue` is the numeric `Level.value`; `info` and `success` both have value `0`.
- `time` is always UTC ISO 8601.
- `attrs` is always an object in JSON, even when empty.
- `error` and `stackTrace` are diagnostic strings only.
- Optional metadata is omitted when absent rather than emitted as null.
- Attr values inherit the structured normalization rules: null is explicit; dates become UTC ISO strings; durations become integer microseconds; URIs become strings; non-finite numbers become strings.
- Field emission is deterministic for tests and readability, but field ordering is not part of the compatibility contract.

Metadata behavior:

- `captureCaller` and `captureIsolate` default to false.
- `zoneAttrs` is empty by default, read from `Zone.current` at each logging call, and has lowest precedence: zone attrs < persistent attrs < call-site attrs.
- Inherited shared-interface behavior applies: attrs validate and snapshot at method boundaries, `withAttrs` preserves the machine format and all constructor configuration, and an error without an explicit stack trace captures the current stack.

Stream behavior:

- `stderrThreshold` defaults to `Level.warning`; records at or above the threshold go to stderr.
- `stderrThreshold: null` keeps every record on stdout.
- Custom levels compare numerically.
- Ordering is promised only within each stream. Split stdout/stderr output has no reliable cross-stream ordering guarantee; users needing one ordered stream can set `stderrThreshold: null`.
- Each event plus its trailing newline is written in one sink write where possible. Dart cannot provide an absolute cross-isolate atomicity guarantee, but the implementation must not needlessly split an event into separate body/newline writes.
- There is no routine per-event flush. `void log` means accepted, not durably flushed.
- Output failures do not escape `log`, consistent with the shared `Logger` contract.

Excluded constructor surface:

- `MachineLogger` does not expose `Handler`, `Emitter`, `StreamPolicy`, `ColorPolicy`, sink replacement, theme/color policy, sink-error hooks, or delivery machinery.
- Pretty JSON is configuration of the machine JSON constructor through `jsonIndent`; it is not a separate logger use case.

Verification evidence:

- Decision was checked against `lib/src/emitter.dart`, `lib/src/value_tree.dart`, `lib/src/level.dart`, `lib/src/handler.dart`, `lib/src/sinks.dart`, v1 emitter tests/goldens, `docs/spec-v1.md`, and ADR 0001.
- The schema extends the v1 value tree additively with `levelValue` while preserving existing field meanings.
- The v1 visual logfmt continuation behavior was inspected directly; its data-mutation consequence is intentional in the confirmed contract.
- No production `lib/` implementation was changed.

Commit pointer: resolution recorded in the commit that resolves this ticket.
