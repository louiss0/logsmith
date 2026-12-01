# logsmith

A Dart structured-logging library inspired by Go's `log/slog` and `charmbracelet/log`. Terminal-first; produces single-line or multiline output in multiple typed formats.

## Language

**Record**:
A single log event: level, message, timestamp, typed attributes, and optional metadata. Created when a logger accepts an event.

**Attr**:
A string-keyed, closed-set value attached to a Record through the attrs map. Null is an explicit structured value distinct from absence. Not a public wrapper type.
_Avoid_: field, tag, property

**Logger**:
The call-site object through which application code emits structured log events. Use-case loggers provide concrete behavior; rendering shape, output format, destination, and delivery are configuration concerns rather than user-assembled pipeline stages.

**Use-case logger**:
A logger shaped around an output use case — terminal, machine, file, or silent — rather than around low-level pipeline assembly.

**Terminal logger**:
A use-case logger that emits human-oriented terminal text. Terminal capability affects styling and presentation, not the output format.

**Machine logger**:
A use-case logger that emits structured output for machine consumers. Its format is explicit and independent of terminal capability or machine-consumer detection.

**File logger**:
A use-case logger that writes log events to a file artifact using format-aware event framing.

**File rotation**:
The replacement of an active log file with a fresh file according to size or time limits, while retaining a bounded set of backup files.

**Composite logger**:
A logger that forwards each event to multiple child loggers in order.

**Async logger**:
A logger wrapper that moves delivery off the logging call path through a bounded queue.

**Callback logger**:
A custom-output logger that delivers each Record to user-supplied callback code.

**Silent logger**:
A null-object logger that accepts and validates events without producing output.

**Single-line logger**:
A logger kind whose Records always render on exactly one line; embedded newlines are escaped.

**Multiline logger**:
A logger kind whose Records render as expanded blocks, preserving newlines in messages and values via `  │ ` continuation indent.

**Boxed logger**:
A logger kind whose Records render inside a full border frame; the top rule carries a heading (level badge + logger name + timestamp). Honored by the text and logfmt formatters; structured formats treat it like multiline.

**Handler**:
The pluggable pipeline stage that formats a Record and routes it to a stream. The seam for all output behaviour.

**Formatter**:
The function inside a Handler that serializes a Record to a String in a specific format (text, JSON, TOML, YAML, Mace, logfmt). Emitter methods provide this function seam; typed encoder classes own format-specific options.

**StreamPolicy**:
The rule that decides whether a Record goes to stdout or stderr. Defaults to level-based routing (warning+ → stderr) with configurable threshold and overrides.

**Machine consumer**:
A non-interactive consumer of log output, such as an AI coding agent, CI system, pipe, file, daemon, or another program. Distinct from a human reading a terminal.
_Avoid_: agent (unqualified)

**Output audience**:
The expected consumer of rendered output: a human terminal reader or a Machine consumer. Independent of Terminal capability.

**Terminal capability**:
The degree to which an output target can render terminal control sequences such as ANSI styling. Independent of Output audience.

**Theme**:
A typed bundle of ANSI styles over fixed slots (level badge, timestamp, key, value, message), applied by the text formatter.
_Avoid_: color scheme, palette

**Emitter**:
The format facade with text, JSON, YAML, TOML, Mace, and logfmt methods. Each method serializes a Record and can be passed to a Handler as its format function.

**MaceRecordEncoder**:
The encoder that emits each Record as a Mace-syntax output record. Emits syntax only — no `mace` binary involvement.

**BorderTheme**:
The immutable frame glyph set, heading placement, and weight hint used for boxed text and logfmt output. Distinct from the Theme's border Style.

**RecordAwareSink**:
A StringSink that receives the Record after each Handler write, allowing level-aware behavior such as FileSink flushing.

**AsyncHandler**:
A bounded, drop-oldest queue around a Handler that drains off the call path without spawning an isolate. Flush waits for queued writes; fatal Records trigger a drain.

**IsolateIdentity**:
Structured metadata identifying the isolate that produced a Record when capture is opted in. Contains a stable process-local numeric token, a VM service ID when available, and a non-unique debug name when present.

**Adaptive text handler**:
A terminal text Handler that probes terminal background color through OSC-11, briefly buffers initial records, and selects the dark or light Theme from a ThemePair.
