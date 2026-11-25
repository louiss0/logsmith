# Select the ~50 default themes

Type: grilling
Status: resolved
Blocked by: 08

## Question

Choose the actual ~50 bundled themes from the corpus recommended by the theme-corpora research: which schemes make the cut, how they're named/namespaced, the dark/light split, and which one is the default. Also decide how ported schemes are mapped onto the Theme slots (derivation rules when a scheme lacks a slot-specific color).

## Answer

Resolved 2026-11-25 via grilling round:

- **Composition**: curated mix — ~40 base16 schemes (prefer families with dark+light siblings) + all 4 catppuccin flavors + ~6 best Gogh picks.
- **Naming**: flat `Themes` holder, corpus prefix where it clarifies — `Themes.catppuccinMocha`, `Themes.base16Dracula`, `Themes.tokyoNight`.
- **Default**: the catppuccin pair — mocha (dark) ↔ latte (light).
- **Derivation**: documented base16 → ~20-slot mapping table (base03→muted, base0F→emphasized, ansi colors→levels, etc.) + per-theme manual overrides where the mapping is weak.
- **Pairing**: each Theme declares its opposite-variant sibling (`pair`); curation favors natural pairs. OSC-11 auto-switch follows the declared pair; unpaired themes leave the probe alone or fall back to the catppuccin default pair.
