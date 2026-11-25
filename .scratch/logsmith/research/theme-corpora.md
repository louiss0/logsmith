# Research: terminal color-scheme corpora for logsmith's default 50 themes

Ticket: `.scratch/logsmith/issues/03-research-theme-corpora.md`
Date: 2026-11-25

## Question

Which existing terminal color-scheme corpora can supply ~50 named themes for logsmith to port? For each candidate: scheme count, machine-readable format, license compatibility with an MIT Dart package, and dark/light background metadata.

## TL;DR / Recommendation

Draw the default 50 primarily from **base16 (tinted-theming/schemes)** — 373 MIT-licensed YAML schemes, every one carrying an explicit `variant: dark|light` field and a uniform 16-slot palette that maps cleanly onto logsmith's Theme slots. **Supplement with catppuccin's 4 flavors** (MIT, explicit `dark` flag, huge mindshare) and a small **curated handful from Gogh's `data/themes.json`** (MIT/Apache-2.0 dual-licensed, 1,257 entries with `variant` tags) for popular terminal schemes missing from base16. Avoid iTerm2-Color-Schemes as a bulk source: 54% of its schemes have unknown licenses and ~30 carry GPL/nonfree licenses.

## Candidate survey

### 1. base16 — github.com/tinted-theming/schemes

- **Count**: 373 `.yaml` schemes in `base16/` plus 254 in `base24/` (24-color extension) = ~627 total. Counted via the git tree on branch `spec-0.11`.
- **Format**: One YAML file per scheme. Example (`base16/gruvbox-dark-hard.yaml`):

  ```yaml
  system: "base16"
  name: "Gruvbox dark, hard"
  author: "Dawid Kurek ..."
  variant: "dark"
  palette:
    base00: "#1d2021"  # background
    ...
    base0F: "#d65d0e"  # brown
  ```

  Semantics are fixed by the base16 spec: base00–base07 is a background→foreground ramp; base08–base0F are red/orange/yellow/green/cyan/blue/magenta/brown. A logsmith port can map slots deterministically (e.g. level badge ← accent colors, key ← base0D, etc.).
- **License**: MIT (repo `LICENSE`, GitHub API `license.spdx_id: MIT`). Compatible — keep a NOTICE/attribution file listing ported scheme names + authors, since each file credits its author.
- **Dark/light metadata**: **Yes, explicit.** Every scheme file has `variant: "dark" | "light"` under spec 0.11. Roughly ~10–15% of the corpus is `light` (the atelier-*-light, solarized-light, tomorrow-light, etc. families).

### 2. Gogh — github.com/Gogh-Co/Gogh

- **Count**: 1,257 unique themes in `data/themes.json` (much larger than the "~200" in the ticket estimate; the repo has absorbed many collections). Distribution: **986 dark / 271 light**.
- **Format**: Primary source is per-theme bash scripts in `themes/`, but `data/` ships a **single `themes.json`** (1.05 MB) plus `themes.yaml`, `themes.csv`, and `wcag.json` (WCAG contrast data!). Each entry: `name`, `author`, `author_url`, `variant`, `color_01`–`color_16`, `background`, `foreground`, `cursor`. Trivially ingestible — one JSON file gives the whole corpus.
- **License**: Dual MIT OR Apache-2.0 (`LICENSE`, `LICENSE-MIT`, `LICENSE-APACHE`). Fully compatible; choose MIT and note attribution.
- **Dark/light metadata**: **Yes, explicit** `variant` field per theme — best-in-class here along with base16. Bonus: `wcag.json` could let the default-50 ticket filter by contrast.
- **Caveat**: heavy overlap with base16 and iTerm2-Color-Schemes (it re-hosts e.g. 0x96f, dracula). Quality varies; treat as a supplement, not a base.

### 3. catppuccin — github.com/catppuccin/palette

- **Count**: 4 flavors only — Latte, Frappé, Macchiato, Mocha. Cannot supply 50 themes alone.
- **Format**: Single `palette.json`: per flavor a `dark: bool` flag plus ~26 named colors (hex/rgb/hsl/oklch). The `catppuccin/*` port repos regenerate terminal-specific files from this source.
- **License**: MIT. Compatible.
- **Dark/light metadata**: **Yes** — `dark: true/false` per flavor (Latte is the light one).
- **Fit**: worth including all 4 by name — catppuccin is arguably the most-recognized palette family among devs right now, and its named-color semantics (e.g. `red`, `sky`, `sapphire`, `mauve`) give more slot-assignment options than a raw 16-color ANSI list.

### 4. terminal.sexy — github.com/stayradiated/terminal.sexy

- **Count**: 158 schemes indexed in `dist/schemes/index.json` — 58 base16 (dark/light pairs), 19 "collection", 81 scraped from xcolors.net.
- **Format**: JSON files under `dist/schemes/<group>/<name>.json`; the site itself is a scheme *editor*, not a curated corpus. Much of its content is re-hosted base16.
- **License**: MIT repo, but the xcolors.net entries are scraped user submissions with no provenance; repo last pushed 2024-01 (unmaintained).
- **Dark/light metadata**: Partial — base16 entries encode it as `.dark`/`.light` filename suffixes; the rest have none.
- **Verdict**: skip — nothing here that base16 doesn't cover better, plus provenance risk.

### 5. iTerm2-Color-Schemes — github.com/mbadolato/iTerm2-Color-Schemes

- **Count**: 1,008 `.itermcolors` schemes in `schemes/`; 624 maintained YAML sources in `yaml/`; `licenses.yml` has 1,087 entries. Largest single corpus.
- **Format**: Canonical `.itermcolors` = Apple plist XML (dict of `Ansi N Color` → RGB float components) — parseable but clunky. Easier path: `yaml/*.yml` files use a flat `name`, `color_01`–`color_16`, `foreground`, `background`, `cursor`, `selection` shape (verified on `12-bit Rainbow.yml`). Generated ports exist for ~30 terminal formats (alacritty TOML, ghostty, wezterm, kitty, Xresources...).
- **License**: **Complicated.** Repo `LICENSE` is MIT for the *collection* but explicitly states "The copyright/license for each individual theme belongs to the author of that theme." Per-scheme tracking in `licenses.yml` (counted): **423 MIT, 582 unknown, 18 nonfree, ~35 GPL/LGPL-family, ~20 other permissive**. The repo even ships `tools/check_licenses.py` + a `--redistributable` generator flag acknowledging this. Usable only with per-scheme license filtering — fine for a curated handful, wrong for bulk import.
- **Dark/light metadata**: **No explicit field** in scheme files; dark/light is conveyed only by naming convention (`Adwaita Dark`, `Ayu Light`) or must be inferred from `background` luminance.

### 6. charm/lipgloss-adjacent sets

There is no large charm theme corpus; the relevant pieces are small:

- **glamour** (`charmbracelet/glamour/styles/`): 7 built-in styles — `ascii`, `dark`, `dracula`, `light`, `notty`, `pink`, `tokyo-night` — as JSON style config. MIT.
- **huh** (`charmbracelet/huh/theme.go`): 5 Go-defined themes — `ThemeBase`, `ThemeBase16`, `ThemeCatppuccin`, `ThemeCharm`, `ThemeDracula`. MIT.
- **lipgloss/termenv**: contribute the *concept* of adaptive colors (`lipgloss.AdaptiveColor`, `LightDark`) — the same light/dark-pair idea logsmith needs — but no scheme data.
- Verdict: useful as **prior art for dual-variant theme design** (charmbracelet/log ships light+dark style pairs) but not a 50-theme source.

### Also-rans worth a footnote

- **base24** (same tinted-theming repo): 254 schemes, MIT, same `variant` field, 24 slots — useful if logsmith wants dedicated cursor/selection/extended-accent colors beyond 16.
- **wezterm's built-in schemes** (wezterm/wezterm): ~700+ TOML/Lua, MIT, but largely derived from iTerm2-Color-Schemes — inherits its provenance problem.
- **alacritty-theme** (eendroroy): ~100 YAML themes, Apache-2.0, archived since 2023 — viable but stagnant; overlaps base16/Gogh.

## Comparison table

| Corpus | Schemes | Format | License | Dark/light metadata | Bulk-import safe? |
|---|---|---|---|---|---|
| **base16 (tinted-theming/schemes)** | 373 (+254 base24) | YAML, one file/scheme | MIT | Explicit `variant` field | ✅ yes |
| **Gogh** | 1,257 (986D/271L) | `data/themes.json` (also YAML/CSV); bash sources | MIT or Apache-2.0 | Explicit `variant` field | ✅ yes (dedupe vs base16) |
| **catppuccin** | 4 flavors | `palette.json`, named colors | MIT | Explicit `dark` bool | ✅ yes, but tiny |
| **terminal.sexy** | 158 | JSON files + index | MIT repo; scraped content unlicensed | Only base16 `.dark`/`.light` suffixes | ⚠️ provenance risk, unmaintained |
| **iTerm2-Color-Schemes** | 1,008 | `.itermcolors` plist; YAML sources | MIT collection; per-theme mixed (582 unknown, ~35 GPL, 18 nonfree) | None (name conventions only) | ❌ needs per-scheme license filter |
| **charm-adjacent (glamour/huh)** | ~7 + ~5 | JSON style configs / Go source | MIT | Implicit (paired styles) | ✅ yes, but tiny |

## Recommendation

**Primary: base16.** It's the only corpus that is simultaneously (a) permissively and uniformly licensed, (b) self-describing with `variant: dark|light`, (c) uniform in schema, and (d) actively maintained by the tinted-theming org. ~373 schemes means the default-50 ticket can select for name recognition and coverage while keeping a ~35–40 dark / ~10–15 light split.

**Mix in:** all 4 catppuccin flavors (name recognition, named-color semantics) and a hand-picked set of ~8–12 Gogh themes for popular schemes absent from base16 — Gogh's `themes.json` carries `variant` too, and its `wcag.json` contrast data can inform slot mapping.

**Explicitly not:** iTerm2-Color-Schemes for bulk import (unknown/GPL licensing on the majority), terminal.sexy (subset of base16, provenance issues, unmaintained).

## Implications for logsmith

- **Dark/light adaptation**: if the theme system auto-adapts to terminal background, base16 + Gogh + catppuccin all carry machine-readable dark/light tags — no luminance inference needed. iTerm2-Color-Schemes and terminal.sexy would require inference or name sniffing; another reason to avoid them.
- **Portability to Dart**: base16/Gogh/iTerm2-YAML/catppuccin are all "flat map of hex strings" formats — a port is a build-time script (or a checked-in generated Dart file) that maps `base00–base0F` / `color_01–color_16` onto logsmith's Theme slots (level badge, timestamp, key, value, message). `yaml` parsing is only needed at codegen time, not runtime; simpler still, Gogh's single `themes.json` needs just `dart:convert`.
- **Slot derivation is the real work**: corpora give 16 palette colors, logsmith wants ~5–7 semantic slots. Every corpus above reduces to "16 ANSI colors + bg/fg", so one shared derivation rule works for all sources — e.g. timestamp ← dim base03, key ← base0D/cyan, value ← base05, message ← base05/07, level badge ← severity-mapped accent. Base24's 6 extra slots could feed extended accents later.
- **Licensing hygiene**: ship a `THIRD_PARTY_NOTICES` (or per-theme attribution in source comments) listing scheme name + upstream author — MIT requires retaining copyright notices, and base16/Gogh files each carry an `author` field worth preserving in generated code.
- **Naming**: keep upstream slug names (`gruvbox-dark-hard`, `catppuccin-mocha`) so users recognize themes across tools; namespace or suffix to avoid collisions across corpora.

## Sources

- github.com/tinted-theming/schemes — repo metadata (MIT), git tree counts, `base16/gruvbox-dark-hard.yaml` sample (spec-0.11 branch)
- github.com/Gogh-Co/Gogh — `LICENSE` (MIT/Apache dual), `data/themes.json` (1,257 entries, `variant` field verified)
- github.com/catppuccin/palette — MIT, `palette.json` (4 flavors, `dark` flag)
- github.com/mbadolato/iTerm2-Color-Schemes — `LICENSE` (MIT + per-theme caveat), `licenses.yml` (1,087 entries; 582 unknown / 423 MIT / 18 nonfree / ~35 GPL-family), `yaml/12-bit Rainbow.yml` sample, git tree (1,008 `.itermcolors`)
- github.com/stayradiated/terminal.sexy — MIT, `dist/schemes/index.json` (158 schemes), last push 2024-01
- github.com/charmbracelet/glamour `styles/` (7 styles, MIT), github.com/charmbracelet/huh `theme.go` (5 themes, MIT)
- github.com/eendroroy/alacritty-theme — Apache-2.0, archived
