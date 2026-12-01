# Decide TerminalLogger behavior

Type: grilling
Status: resolved
Blocked by: 02

## Question

Decide the v2 `TerminalLogger` behavior and constructor surface: `.singleLine()`, `.multiline()`, and `.boxed()`; default theme behavior; adaptive versus static theme selection; stdout/stderr routing; color controls; terminal-only truncation; and which lower-level theme or color knobs remain public.

## Comments

- 2026-12-01: Claimed the ticket and inspected the v1 text renderer, theme system, adaptive handler, color policy, stream routing, spec, README, glossary, and prior logger-kind/theme decisions.
- 2026-12-01 round 1: The user initially chose structured fallback for redirected output, adaptive-by-default themes, small high-level knobs, and a stderr threshold knob.
- 2026-12-01 round 2: The structured fallback was challenged against ADR 0001 and delegated back; the resolution is always terminal text. The user chose adaptive behavior combining active probing with passive environment fallback.
- 2026-12-01 round 3: The user chose construction-time probing, a color-mode enum, a 120-cell truncation default, and constructor exposure for caller, isolate, and zone metadata.
- 2026-12-01 round 4: The user initially chose no adaptation control, theme-as-seed, and synthesized inverse themes. Theme selection mechanics were delegated.
- 2026-12-01 round 5: After challenging the lack of a static escape hatch and the unreliability of inverse synthesis, the user restored a theme-mode enum and chose Catppuccin fallback for unpaired themes.
- 2026-12-01 round 6: The user chose consistent truncation when redirected, truncation for attrs plus message, `maxValueWidth`, and one shared process-wide probe result.
- 2026-12-01 round 7: The user delegated the exact truncation and routing parameter shapes; the resolution uses separate message/value width knobs and `stderrThreshold`. The user chose log-time lowest-precedence zone attrs and fixed probe internals.
- 2026-12-01 round 8: The user chose a fully public advanced theme API, a direct boxed `borderTheme` override, `TERM=dumb` ASCII fallback, and SGR-only stripping for disabled color.
- 2026-12-01 round 9: The user chose 120-cell truncation defaults only for single-line output, `TERM=dumb` fallback winning over explicit border selection, process-lifetime probe reuse, and no forced probing for machine consumers.
- 2026-12-01: The user confirmed the complete proposed constructor surface and behavior contract.

## Answer

`TerminalLogger` is the human-oriented terminal text use-case logger. It always emits terminal text, even when redirected or piped. Terminal capability affects styling and presentation, not format; users who need structured output choose `MachineLogger`. This preserves ADR 0001 rather than reopening it.

Constructor surface:

```dart
final class TerminalLogger extends Logger {
  TerminalLogger.singleLine({
    super.name,
    Theme? theme,
    TerminalThemeMode themeMode = TerminalThemeMode.adaptive,
    TerminalColorMode colorMode = TerminalColorMode.auto,
    Level? stderrThreshold = Level.warning,
    int? maxMessageWidth = 120,
    int? maxValueWidth = 120,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });

  TerminalLogger.multiline({
    super.name,
    Theme? theme,
    TerminalThemeMode themeMode = TerminalThemeMode.adaptive,
    TerminalColorMode colorMode = TerminalColorMode.auto,
    Level? stderrThreshold = Level.warning,
    int? maxMessageWidth,
    int? maxValueWidth,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });

  TerminalLogger.boxed({
    super.name,
    Theme? theme,
    TerminalThemeMode themeMode = TerminalThemeMode.adaptive,
    TerminalColorMode colorMode = TerminalColorMode.auto,
    Level? stderrThreshold = Level.warning,
    int? maxMessageWidth,
    int? maxValueWidth,
    BorderTheme? borderTheme,
    bool captureCaller = false,
    bool captureIsolate = false,
    Map<String, Object?> zoneAttrs = const {},
  });
}
```

Simple use remains zero-configuration apart from optional naming:

```dart
final log = TerminalLogger.singleLine(name: 'app');
log.info('started');
```

Rendering behavior:

- `.singleLine()` escapes embedded newlines so every entry is one physical line.
- `.multiline()` preserves multiline content with the `  │ ` continuation style.
- `.boxed()` renders the full frame with the level/name/timestamp heading.
- Explicit `borderTheme` overrides the theme's border glyphs.
- `TERM=dumb` forces the ASCII border fallback even when `borderTheme` is explicitly supplied.

Theme behavior:

- The default theme family is Catppuccin Mocha ↔ Latte.
- `theme` is a seed in adaptive/passive mode and the exact theme in static mode.
- `TerminalThemeMode.adaptive` is the default: try the OSC-11 probe, then `COLORFGBG`, then the dark fallback.
- `TerminalThemeMode.passive` skips active probing and uses environment evidence, then the dark fallback.
- `TerminalThemeMode.static` uses the exact selected theme variant; with no explicit theme it uses Catppuccin Mocha.
- Unpaired themes fall back to the Catppuccin pair. Logsmith does not synthesize inverse themes.
- Probing starts eagerly at construction when active probing is appropriate.
- One shared probe result is reused for the process lifetime.
- Probe timeout, buffering, drop behavior, and fatal bypass are fixed internal behavior rather than constructor knobs. The fixed behavior carries forward the v1 shape: a 50 ms timeout, a 256-record bounded buffer, drop-oldest reporting, and immediate fatal bypass.

Color behavior:

```dart
TerminalColorMode.auto
TerminalColorMode.always
TerminalColorMode.never
```

- `auto` uses per-target terminal, ANSI, environment, and machine-consumer detection.
- `always` forces color but does not force active probing in high-confidence machine-consumer environments.
- `never` disables color styling.
- Disabled color strips SGR styling only; hyperlinks and other non-color terminal sequences are preserved, consistent with ADR 0001.

Truncation behavior:

- Widths are measured in terminal cells and include the ellipsis marker.
- Explicit `null` means unlimited.
- `.singleLine()` defaults both `maxMessageWidth` and `maxValueWidth` to `120`.
- `.multiline()` and `.boxed()` default both widths to unlimited so the rendering kind does not silently defeat its purpose.
- Widths apply to the message and scalar attr values.
- Error text and stack traces are not truncated.
- The rules are the same whether output is interactive or redirected.

Routing and metadata behavior:

- `stderrThreshold` defaults to `Level.warning`; records at or above the threshold go to stderr.
- `stderrThreshold: null` keeps every record on stdout.
- Custom levels compare by numeric severity.
- `captureCaller` and `captureIsolate` default to false.
- `zoneAttrs` is empty by default, read from `Zone.current` at each logging call, and has lowest precedence: zone attrs < persistent attrs < call-site attrs.

Public theme surface:

- The advanced theme system remains public for users who want it: `Theme`, `Themes`, `ThemePair`, `ThemeVariant`, `BorderTheme`, `Style`, `Color`, and related theme construction types.
- Ordinary `TerminalLogger` users do not need to understand those types.

Excluded constructor surface:

- `TerminalLogger` does not expose `Handler`, `StreamPolicy`, `ColorPolicy`, sink replacement, probe timeout/buffer settings, probe input, or sink-error hooks.
- Output failure behavior remains constrained by the shared `Logger` contract: output failures must not escape `log`.

Verification evidence:

- Decision was checked against the v1 implementation in `lib/src/text_encoder.dart`, `lib/src/handler.dart`, `lib/src/theme.dart`, `lib/src/color.dart`, `lib/src/stream_policy.dart`, `docs/spec-v1.md`, `README.md`, and ADR 0001.
- The redirected-format branch was explicitly rejected so ADR 0001 remains intact.
- The glossary now defines the domain term “Terminal logger.”
- No production `lib/` implementation was changed.

Commit pointer: ticket claim and glossary update captured in `6e1b3ce` (`Claim terminal logger behavior design`); this resolution is recorded in the follow-up resolution commit.
