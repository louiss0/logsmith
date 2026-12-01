# Why Emitters, Handlers, and the lower-level logging APIs exist

**Status:** explanatory working document for the zero-config/v2 design discussion. This is not the v2 decision spec.

Date: 2026-12-01

## The short answer

`logsmith` separates **what happened** from **how it is rendered** and **where it is sent**.

- A **Logger** notices that something happened and creates a **Record**.
- A **Record** is the structured event: level, message, time, attrs, error, logger name, and rendering kind.
- An **Emitter** turns a Record into a string in a format such as text, JSON, YAML, TOML, Mace, or logfmt.
- A **Handler** is the output pipeline: it chooses a formatter, applies output policy, chooses a destination, and writes the string.
- A **StreamPolicy** decides whether a record goes to stdout, stderr, or another sink.
- A **Sink** is the final destination: stdout, stderr, file, test buffer, or custom output target.

The current problem is not necessarily that these pieces exist. The problem is that the public API makes ordinary users understand too many of them before they can log anything.

## The most important correction

A `singleLine` logger is **not** a simple or unstructured logger.

`singleLine` means only this:

> Every rendered record occupies exactly one physical line; embedded newlines are escaped.

It says nothing about whether the record is structured. A single-line JSON object is structured data. In fact, `singleLine` is the natural kind for machine-readable JSON-lines output:

```json
{"level":"INFO","message":"invoice charged","attrs":{"invoice_id":"inv-1024"}}
```

That is one line, but it is still structured.

So the answer to “why does a single-line logger need advanced handlers for structured data?” is:

> It does not need advanced handlers *because the data is structured*. In the current implementation it needs a handler because a handler is the thing that writes output at all. Structured data belongs to the Record; formatting and delivery belong below the Logger.

That distinction is the key to understanding the design.

## The pipeline

Conceptually, every log call travels through this pipeline:

```text
log.info('invoice charged', attrs: {'amount': 19.99})
        │
        ▼
Logger creates one immutable Record
        │
        ▼
for each attached Handler:
        │
        ├─ format the Record into a String
        │    usually through Emitter.text/json/yaml/toml/mace/logfmt
        │
        ├─ resolve color policy for the output target
        │
        ├─ resolve the destination through StreamPolicy
        │    stdout, stderr, file, or custom sink
        │
        └─ write the formatted string to that sink
```

The Logger does not itself know how to write JSON to a file, styled text to a terminal, or logfmt to stderr. Those are output-pipeline concerns.

## The pieces one at a time

### Record: what happened

A **Record** is the immutable log event. It contains facts like:

- severity level
- message
- timestamp
- logger name
- typed attrs
- optional error and stack trace
- logger kind
- optional caller and isolate metadata

The Record is the center of the design. Everything else either creates it, transforms it, formats it, routes it, or writes it.

Structured data lives here. If a call site writes:

```dart
log.info(
  'invoice charged',
  attrs: {
    'invoice_id': 'inv-1024',
    'amount': 19.99,
    'currency': 'USD',
  },
);
```

those attrs are part of the Record before any output format is chosen.

### Attr: structured data attached to the event

An **Attr** is a string-keyed value over a closed serializable set: strings, numbers, booleans, dates, durations, URIs, nulls, lists, and maps.

Attrs are what make logging structured. Without attrs, you only have prose:

```text
invoice charged inv-1024 for 19.99 USD
```

With attrs, the event remains data:

```json
{
  "invoice_id": "inv-1024",
  "amount": 19.99,
  "currency": "USD"
}
```

A terminal user may prefer the prose-like rendering. A machine consumer usually prefers the structured rendering. Both can come from the same Record.

### Logger: the call-site object

A **Logger** is the object application code talks to:

```dart
final log = Logger.singleLine(name: 'billing');
log.info('invoice charged');
```

Its primary job is to create Records. It also carries:

- the logger name
- persistent attrs through `withAttrs`
- optional caller capture
- optional isolate capture
- the logger kind

The Logger is the API users should mostly care about.

### Logger kind: physical rendering shape, not data structure

The three logger kinds are:

- `singleLine` — every rendered record stays on one physical line
- `multiline` — multiline messages and values render as indented blocks
- `boxed` — text/logfmt output can draw a border frame around the entry

This is orthogonal to structure.

| Logger kind | Meaning | Can still carry structured attrs? |
| --- | --- | --- |
| `singleLine` | one physical output line | yes |
| `multiline` | expanded multiline rendering | yes |
| `boxed` | framed terminal rendering | yes |

Examples:

- `singleLine` + JSON is natural for JSON Lines.
- `multiline` + YAML is natural for human-reviewed structured output.
- `boxed` + text is natural for high-salience terminal events.
- `singleLine` + text is natural for ordinary terminal logs.

The kind travels on the Record so the formatter can make the right rendering choice.

### Emitter: pure formatting machinery

An **Emitter** turns a Record into a string:

```dart
const emitter = Emitter();

final asText = emitter.text(record);
final asJson = emitter.json(record);
final asYaml = emitter.yaml(record);
final asToml = emitter.toml(record);
final asMace = emitter.mace(record);
final asLogfmt = emitter.logfmt(record);
```

An Emitter does not write anything. It has no destination. It is close to a pure function:

```text
Record → String
```

The Emitter exists because logsmith supports several formats. Without it, formatting logic would either live inside Handler or be duplicated across output pipelines.

Why is it public?

- tests can render Records directly
- users can inspect what a format will look like
- advanced users can build custom output pipelines
- Handler implementations can compose with it
- golden tests can pin exact output strings without touching stdout or files

But none of that means ordinary users should be forced to construct an Emitter just to log.

### Handler: output pipeline, not a logger

A **Handler** is the stage that takes a Record and actually causes output to happen.

It is responsible for questions like:

- Which format should this record become?
- Should warning/error output go to stderr?
- Should output go to stdout, a file, a test buffer, or somewhere custom?
- Should ANSI styling be enabled or stripped for this target?
- What happens if writing fails?
- Which logger kinds are acceptable here?

In simplified form:

```shell
Handler: Record → formatted string → selected sink
```

The Handler exists because output behavior varies independently from the event itself.

A single event may need different treatment in different contexts:

```shell
same Record
  ├─ pretty text for the terminal
  ├─ compact JSON for an audit file
  └─ logfmt for a machine-consumer stream
```

That is fan-out. A Handler represents one such output pipeline; multiple handlers can be attached to one Logger.

### StreamPolicy: routing rule

A **StreamPolicy** decides which sink receives a record.

The default policy is level-based:

- below warning → primary sink, normally stdout
- warning and above → stderr

Other policies can route everything to one file, route by severity, or use custom logic.

This exists because “where should this record go?” is not the same question as “how should this record be formatted?”

### Sink: final destination

A **Sink** is the final output target. Examples:

- stdout
- stderr
- `FileSink`
- `RotatingFileSink`
- `AnsiSink`
- test buffer
- custom application sink

A sink accepts strings. It does not know how to format structured logs.

### Theme and ColorPolicy

Themes decide how terminal text looks: colors, emphasis, badges, borders, and so on.

ColorPolicy decides whether styling is appropriate for a particular output target. That decision is more subtle than “is this a terminal?” because output might be:

- a human terminal
- CI output
- a pipe
- a file
- an AI coding agent behind a pseudo-terminal

These concerns are output concerns, so they sit around Handler rather than inside Logger.

### AsyncHandler and file sinks

Some output needs additional delivery behavior:

- `FileSink` writes to files and can flush on severity.
- `RotatingFileSink` rotates files by size.
- `AsyncHandler` queues writes off the call path.

These are lower-level because most users do not need them immediately, but production applications often do eventually.

## Why the lower-level APIs exist

The lower-level APIs exist for four reasons.

### 1. Output varies independently from the event

The event “invoice charged” is stable. Output is not.

The same event might need to be:

- human-readable text in a terminal
- compact JSON in a file
- logfmt in CI
- YAML in a debugging fixture
- nothing in a test

If Logger owned all of that directly, Logger would become enormous.

### 2. Fan-out requires independent pipelines

Consider this requirement:

> Show pretty text in the terminal, but also write JSON lines to an audit file.

There are two output pipelines for one event:

```text
Record
  ├─ terminal pipeline: text → stdout/stderr
  └─ audit pipeline: json → rotating file
```

A Handler is currently the object that represents one of those pipelines.

Without some equivalent concept, Logger would need options for every combination of format, destination, routing, color, rotation, buffering, and fan-out.

### 3. Tests need seams

A library is easier to test when formatting and writing are separable.

- Emitter tests can compare strings.
- Handler tests can use memory sinks.
- Golden tests can pin exact output.
- Applications can capture output without touching real stdout.

This is the seam value of the lower-level API.

### 4. Advanced users need escape hatches

Real logging systems eventually need:

- custom formatting
- custom routing
- file rotation
- asynchronous writes
- multiple simultaneous destinations
- machine-readable output
- color control
- test redirection

The lower-level API is there so the library can grow into those cases without breaking the simple model.

## Why the current API feels wrong

The current quick start effectively asks users to understand this before logging:

```dart
const emitter = Emitter();

final terminal = Handler(
  format: (record) => emitter.text(record),
);

final log = Logger.singleLine(
  name: 'billing',
  handlers: [terminal],
);

log.info('invoice charged');
```

That exposes three concepts at once:

1. `Emitter`
2. `Handler`
3. `Logger`

The user only wanted to say:

```dart
final log = Logger.singleLine(name: 'billing');
log.info('invoice charged');
```

This is the ergonomic failure.

The existence of Emitter and Handler is defensible. Forcing users to know them immediately is not.

## What Handler is not

A Handler is not:

- a second logger
- a place where business logic belongs
- required because attrs are structured
- required because a logger is advanced
- something every application user should have to understand

It is currently the output pipeline object. Whether it should remain public, become internal machinery, or be replaced by a different advanced configuration model is a v2 design question.

## What Emitter is not

An Emitter is not:

- a logger
- an output destination
- a required user-level concept for ordinary logging
- the thing that makes data structured

It is only the formatter facade. It answers: “What string should this Record become?”

## What `defaultLogger` is

`defaultLogger` is not a special logger type. It is just a package-owned global variable containing a Logger:

```dart
Logger defaultLogger = Logger.singleLine(...);
```

It exists only so top-level functions can work:

```dart
info('hello');
```

That call secretly means approximately:

```dart
defaultLogger.info('hello');
```

So yes: it is “the main logger” in that style. The design question is whether the package should own a global main logger at all.

If the desired API is method-first, then the user-owned shape is clearer:

```dart
final log = Logger.singleLine(name: 'app');
log.info('hello');
```

That logger is still the application’s main logger. The difference is that the user created it explicitly.

## Concrete scenarios

### Scenario 1: simple terminal logging

User intent:

```dart
final log = Logger.singleLine(name: 'app');
log.info('server started');
```

Needed concepts:

- Logger
- log level method

Concepts that should be hidden:

- Emitter
- Handler
- StreamPolicy
- Sink
- Theme internals

This is the zero-config case.

### Scenario 2: JSON Lines for a machine consumer

User intent:

```dart
final log = Logger.singleLine(name: 'worker');
log.info('job completed', attrs: {'job_id': 42});
```

Desired output shape:

```json
{"level":"INFO","message":"job completed","attrs":{"job_id":42}}
```

Here `singleLine` is exactly right: one event per line. The attrs are structured data. The JSON format is structured output. This is not a contradiction.

The user should ideally choose the JSON format declaratively, without manually tearing off `Emitter.json`.

### Scenario 3: terminal plus audit file

User intent:

```text
Show pretty text in the terminal.
Also write JSON lines to audit.jsonl.
```

This is the case Handler-like machinery exists for. There are two output pipelines for the same Record:

```text
terminal pipeline: text → stdout/stderr
audit pipeline: json → file
```

Whether v2 keeps calling those pieces Handlers or hides them behind another API, some advanced concept has to represent independent output pipelines.

### Scenario 4: tests

A test wants to capture output:

```dart
final buffer = StringBuffer();
```

A lower-level seam lets the library write into that buffer rather than stdout. Without such a seam, tests become brittle or impossible.

### Scenario 5: direct format inspection

A maintainer may want to inspect a rendered record without logging it:

```dart
stdout.writeln(const Emitter().json(record));
```

This is useful for debugging, goldens, documentation, and examples. It is not the normal application path.

## The design tension

There are two competing goods:

1. **Small user-facing API** — users should not need advanced concepts for ordinary logging.
2. **Powerful output composition** — advanced users need formatting, routing, fan-out, files, test sinks, and custom behavior.

Handlers and Emitters serve the second good. Zero-config construction serves the first.

The v2 design problem is to keep both:

```text
simple path: small, method-first, no forced Handler/Emitter knowledge
advanced path: still composable and testable
```

## What is still undecided

This document explains the current architecture; it does not settle the v2 design.

Open questions include:

- whether Handler remains public advanced machinery or becomes an internal detail
- whether output pipelines are configured through constructors, methods, or another object model
- whether the package keeps a package-owned global logger
- how v2 migration is communicated
- exactly how deliberate silence is represented

## The sentence to remember

> Structured data belongs to the Record. Logger kind controls physical rendering shape. Emitter turns a Record into a string. Handler is machinery that delivers that string somewhere. The design mistake was making ordinary users operate that machinery; the machinery itself is why the library can support more than one kind of output.
