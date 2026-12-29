# Machine logging

`MachineLogger` writes structured output for machine consumers such as CI systems, pipes, daemons, AI coding agents, and other programs. It never changes format because of terminal capability, pseudo-terminal detection, or machine-consumer detection. JSON and logfmt are explicit constructor choices.

## JSON output

```dart
final json = MachineLogger(name: 'audit');
json.info('compact event', attrs: {'ok': true});

final pretty = MachineLogger(jsonIndent: 2);
pretty.info('multiline event');
```

The unnamed constructor writes JSON. With `jsonIndent: null` — the default — each event is one compact JSON object followed by one newline. This is JSON Lines output.

A non-null `jsonIndent` is explicit multiline output. Each event is still one complete JSON value followed by a newline, but the object itself contains embedded indentation and newlines. The resulting stream is neither JSON Lines nor one large JSON document; consumers must split complete JSON values rather than physical lines.

`jsonIndent` must be nonnegative when supplied.

## Stable machine schema

JSON and logfmt share the same logical schema. It is stable-additive: within compatible v2 and v3 releases, existing fields are not removed and their meanings/types are not changed, but new optional fields may be added. Machine consumers should ignore fields they do not recognize.

| Field | Presence | Meaning |
| --- | --- | --- |
| `level` | always | Level name, such as `INFO` or a custom level name. |
| `levelValue` | always | Numeric severity used for ordering and threshold comparisons. |
| `time` | always | UTC ISO 8601 timestamp. |
| `message` | always | The logged message. |
| `name` | optional | Logger name; omitted when absent. |
| `attrs` | always | Structured attributes object; empty when no attrs are present. |
| `error` | optional | Diagnostic string form of the error object; omitted when absent. |
| `stackTrace` | optional | Diagnostic stack trace string; omitted when absent. |
| `caller` | optional | Captured call-site string; omitted unless caller capture is enabled and available. |
| `isolate` | optional | Isolate identity object with `id` and optional `vmId`/`name`; omitted unless capture is enabled. |

Attrs use the shared closed serializable set. Dates become UTC ISO 8601 strings, durations become integer microseconds, URIs become strings, and non-finite numbers become strings so the tree remains JSON encodable. JSON preserves explicit null attrs.

## logfmt output and its newline caveat

```dart
final logfmt = MachineLogger.logfmt(name: 'audit');
logfmt.info('machine event', attrs: {
  'nested': {'count': 2},
  'nothing': null,
});
```

Machine logfmt output:

- uses the same schema fields as JSON, including `level` and `levelValue`;
- flattens nested maps with dotted keys such as `attrs.nested.count`;
- encodes lists as compact JSON values;
- retains explicit nulls as `null`;
- writes one complete event frame per event.

`MachineLogger.logfmt` uses visual continuation for newline-containing strings: a newline is represented as a line break followed by the `  │ ` continuation marker inside the quoted value. This keeps the visual relationship to multiline terminal output, but it does not round-trip newline data as a strict machine-readable representation. A parser that expects each logfmt record on one physical line will not parse multiline values correctly. Use JSON when exact newline round-tripping matters. If file output needs a different representation, `FileLogger.logfmt` exposes visual, escaped, and raw newline modes.

## Routing, writes, and ordering

By default, events at `Level.warning` and above go to stderr; lower-severity events go to stdout.

```dart
final errorsOnly = MachineLogger(stderrThreshold: Level.error);
final stdoutOnly = MachineLogger(stderrThreshold: null);
```

`stderrThreshold: null` keeps all output on stdout. Routing is internal to the logger; there is no public stream-policy pipeline.

Each accepted event is serialized fully and then emitted with one write per event to its selected stream. Events preserve accepted order within each stream. stdout and stderr are separate streams, so consumers merging them cannot rely on cross-stream ordering.

Machine output never contains logger-added ANSI or OSC sequences and never changes format. Output/write failures are contained and reported through a small fallback diagnostic rather than escaping `log`.

## Metadata and derivation

`captureCaller`, `captureIsolate`, `zoneAttrs`, and `withAttrs` behave the same way as in other loggers. `withAttrs` preserves the selected machine format, indentation, routing threshold, capture configuration, zone attrs, and logger name while adding immutable persistent attrs.
