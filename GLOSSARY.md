# logsmith

A Dart structured-logging library inspired by Go's `log/slog` and `charmbracelet/log`. Terminal-first; produces single-line or multiline output in multiple typed formats.

## Language

**Record**:
A single log event: level, message, timestamp, typed attributes, and optional metadata. Created when a logger accepts an event.

**Attr**:
A string-keyed, closed-set value attached to a Record through the attrs map. Null is an explicit structured value distinct from absence. Not a public wrapper type.
_Avoid_: field, tag, property

**Custom level**:
An application-defined severity outside the built-in severity set. It classifies event severity; it is not a category label, tag, or operational grouping mechanism.
_Avoid_: log type

**Integration recipe**:
Guidance showing how application code composes logsmith with an external library or service hook. It is not a published integration package and has no separate package versioning contract.

**Sentry channel segmentation**:
The Sentry recipe's mutually exclusive assignment of a Record to breadcrumb or structured-log delivery according to severity. It is independent of whether the Record also creates a Sentry issue event.

**Hybrid error-event capture**:
The Sentry recipe policy that creates issue events from a combination of severity and error presence rather than either signal alone.

**Debug payload encoder**:
The conservative conversion used by debug integration recipes to represent already materialized simple payload values as bounded, redacted structured attrs. It is not a general object serializer, normal-record payload mechanism, or permission to copy arbitrary object representations.
_Avoid_: reflection serialization, raw payload logging

**HTTP client-traffic logging**:
Logging outbound HTTP requests, responses, errors, timing, retries, or cancellation as Records. Distinct from sending logs to an HTTP destination and from inbound HTTP server request logging.

**HTTP operation**:
The logical outbound HTTP exchange requested by application code, regardless of how many physical attempts a retry mechanism performs for it.

**HTTP attempt**:
One physical effort to complete an HTTP operation. An operation can have one or more attempts when retries are used.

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

**Environment bridge**:
An explicitly scoped capability that converts output written outside the Logger API into Records for a destination pipeline. It is active only for the dynamic region and isolate where it is installed. It is realized by `PrintCapture`, `StdioCapture`, and `EnvironmentCapture`, with the shared `CaptureErrorHandler` hook observing conversion and destination failures.
_Avoid_: console wrapping

**Portable core**:
The platform-independent logging model and composition capabilities available in native and web runtimes. It excludes platform-specific destinations, terminal capability detection, files, and native stdio behavior.

**Native superset**:
The native-oriented public API surface that includes portable logging capabilities plus terminal, machine, file, and native environment-bridging behavior for VM applications.

**Severity-aware sink routing**:
Routing Records to caller-provided primary or error text sinks according to severity. It is an abstract text-output boundary and does not imply stdout, stderr, or browser console methods.

**Web-compatible**:
A narrow support claim meaning the Portable core and record serialization pass the required browser runtime matrix (Chrome on Ubuntu with Dart `3.13.2` and `stable` under both `dart2js` and `dart2wasm`). The claim applies only once that matrix has passed. It is not a claim that native destinations, Node, or the full package are browser-supported.

**Composite logger**:
A logger that forwards each event to multiple child loggers in order.

**Async logger**:
A logger wrapper that moves delivery off the logging call path through a bounded queue.

**Runtime controller**:
The explicit mutable state object that governs runtime admission, pause/replay, and repeat coalescing for one controlled logging pipeline.

**Controlled logger**:
A logger whose events are subject to a Runtime controller before delivery to an inner logger.

**Repeat coalescing**:
The Runtime controller behavior that suppresses consecutive repetitions of one effective event beyond its pass-through allowance within a sliding inactivity window and emits one structured summary when the burst ends. It is not general rate limiting of distinct events.

**Repeat burst**:
A consecutive sequence of events considered the same for repeat coalescing. A burst ends after a quiet period, when a different event arrives, or at a lifecycle boundary.

**Structural attr grouping**:
An ergonomic way to place attrs in nested map structure. It has no operational lifetime or visual grouping semantics. Distinct from a Visual scope.

**Namespace-context grouping**:
A form of Structural attr grouping where a derived logger places future attrs inside a nested attr namespace.

**Visual scope**:
A named operational lifetime whose membership is rendered visually in terminal output and represented structurally in Records. Distinct from structural attr grouping.

**Scope logger**:
A logger-like object associated with a Visual scope. Events logged through it belong to that scope; deriving it with attrs preserves scope membership.

**Named timer**:
A measured lifetime identified by a caller-visible label plus a unique instance identity within one timer-enabled logger family. It can be controlled through an explicit handle or label convenience.

**Scoped operation timer**:
A measured operation lifetime with lexical or manual boundaries and optional nested operation identity. It does not create Visual scope membership or visual grouping.

**Measurement context**:
The object supplied to a lexical scoped operation timer for starting nested child operation timers. It is not a Logger and does not make ordinary Records members of the measured operation.

**Timer-enabled logger**:
A logger adapter that adds timer behavior around an inner logger. The adapter and its derived loggers form one timer family sharing identity, label, and time-source state.

**Time source**:
The explicit monotonic-time and cancellable-scheduling capability shared by timers and repeat coalescing. It does not own wall-clock Record timestamps.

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
