# Terminal logging

<img align="right" src="../../assets/brand/logsmith-brand-320x400.png" alt="logsmith terminal logging artwork" width="160">

`TerminalLogger` is the human-oriented terminal use-case logger. It always emits terminal text, including when stdout is redirected or piped. Terminal capability changes styling and presentation only; it never changes the output into JSON, logfmt, or another machine format.

## Choose a rendering shape

```dart
final compact = TerminalLogger.singleLine(name: 'api');
final expanded = TerminalLogger.multiline(name: 'worker');
final framed = TerminalLogger.boxed(
  name: 'release',
  borderTheme: BorderTheme.rounded,
);
```

- `TerminalLogger.singleLine` escapes embedded newlines, so every event occupies exactly one physical line. Message and scalar-value widths default to 120 terminal cells.
- `TerminalLogger.multiline` preserves multiline messages and values with `  │ ` visual continuations. Widths default to unlimited.
- `TerminalLogger.boxed` renders a full border frame. The top rule carries the level badge, logger name, and timestamp. Widths default to unlimited.

`maxMessageWidth` and `maxValueWidth` must be positive when supplied. Pass `null` for unlimited width. An explicit `borderTheme` overrides theme frame glyphs, except that `TERM=dumb` forces the ASCII fallback.

## Themes and terminal background detection

The default theme family is Catppuccin Mocha/Latte. The `theme` argument is a seed for adaptive and passive modes, and an exact theme in static mode.

```dart
final passive = TerminalLogger.singleLine();

final adaptive = TerminalLogger.singleLine(
  themeMode: TerminalThemeMode.adaptive,
);

final exact = TerminalLogger.singleLine(
  theme: Themes.catppuccinLatte,
  themeMode: TerminalThemeMode.static,
);
```

- `TerminalThemeMode.passive` is the default. It skips active probing and uses `COLORFGBG` or the dark fallback, so it is appropriate when another part of the application owns stdin or when writing terminal control queries is inappropriate.
- `TerminalThemeMode.adaptive` starts one OSC-11 background probe at construction, falls back through `COLORFGBG`, and finally falls back to the dark variant. One probe result is reused for the process lifetime. While a probe is unresolved, output is briefly bounded-buffered; fatal output does not wait.
- `TerminalThemeMode.static` uses the exact supplied `Theme` without adapting it to a light or dark background.

Themes are paired variants. If a seed has no known inverse pair, logsmith falls back to the Catppuccin pair rather than synthesizing an inverse theme.

## Color behavior

```dart
final automatic = TerminalLogger.singleLine(
  colorMode: TerminalColorMode.auto,
);
final forced = TerminalLogger.singleLine(
  colorMode: TerminalColorMode.always,
);
final plain = TerminalLogger.singleLine(
  colorMode: TerminalColorMode.never,
);
```

- `TerminalColorMode.auto` detects terminal and ANSI capability independently for stdout and stderr. `NO_COLOR`, force-color variables, `TERM=dumb`, and conservative machine-consumer environment markers participate in that decision. Human IDE terminals are not treated as machine consumers merely because they are IDE terminals.
- `TerminalColorMode.always` forces SGR styling, although active terminal probes are still suppressed for detected machine consumers.
- `TerminalColorMode.never` removes SGR color/styling sequences while preserving non-styling terminal sequences such as hyperlinks.

These choices do not change the event format. `TerminalLogger` remains terminal text in every color mode.

## stdout and stderr routing

By default, records at `Level.warning` and above go to stderr and lower levels go to stdout:

```dart
final log = TerminalLogger.singleLine(stderrThreshold: Level.error);
```

Pass `stderrThreshold: null` to keep every event on stdout. Custom levels compare by their numeric `Level.value`.

## Attrs, metadata, and derivation

All loggers share the same attr rules. Values come from a closed serializable set: strings, numbers, booleans, dates, durations, URIs, null, and nested maps or iterables of those values. Null is an explicit structured value, not removal. Inputs are validated and snapshotted at method boundaries.

Terminal text renders `Duration` values as adaptive compact duration text: integer microseconds below 1 ms (`842µs`), milliseconds below 1 s (`12ms`, `12.5ms`), seconds below 1 min (`1.4s`), and the largest two units for longer durations (`2m 3s`, `1h 4m`). Fractions use at most three decimal places with trailing zeros removed. Records keep typed `Duration` values, and structured or machine formats keep integer microseconds.

Precedence is:

```text
zone attrs < earlier persistent attrs < later withAttrs attrs < call-site attrs
```

Every layer uses the same deep recursive merge rules. When both sides of a
collision are maps they merge recursively; scalar values and explicit nulls
replace earlier values, and a collision between a map and a non-map keeps the
later value. An explicit null stays distinct from an absent key.

```dart
final log = TerminalLogger.singleLine().withAttrs({
  'db': {'host': 'db.internal', 'port': 5432},
});
log.info('query', attrs: {
  'db': {'port': 6000},
});
// v3 attrs: db.host=db.internal db.port=6000
// v2 replaced the whole `db` map with {'port': 6000}.
```

See `example/migration/deep_attr_merging.dart` for a runnable version of this
behavior change.

`zoneAttrs` maps output attr names to zone keys:

```dart
final requestKey = Object();
final log = TerminalLogger.singleLine(
  zoneAttrs: {'request_id': requestKey},
);

runZoned(
  () => log.info('looking up request'),
  zoneValues: {requestKey: 'req-42'},
);
```

Caller and isolate metadata are opt-in because capture has a cost:

```dart
final log = TerminalLogger.singleLine(
  captureCaller: true,
  captureIsolate: true,
);
```

`withAttrs` returns an immutable derived logger. It preserves shape, theme mode, color mode, output routing, widths, border configuration, capture configuration, zone attrs, and name; only persistent attrs change.

## Errors and lifecycle

Terminal output failures are contained and do not escape `log`. The terminal logger has no file-style `flush` or `close` lifecycle. If output must be durable, use [file logging](file.md) instead, possibly behind a [`CompositeLogger`](composition-custom.md).
