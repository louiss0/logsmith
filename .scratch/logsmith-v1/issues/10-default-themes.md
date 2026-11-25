# Implement the ~50 bundled default themes

Type: task
Status: resolved
Blocked by: 07

Implement spec §6 bundled set (`docs/spec-v1.md`); corpus decisions in `.scratch/logsmith/issues/09-default-theme-set.md` and research `theme-corpora.md`:

- ~40 base16-derived themes (favor dark+light families), 4 catppuccin flavors, ~6 Gogh picks ≈ 50.
- Flat static accessors: `Themes.catppuccinMocha`, `Themes.base16Dracula`, …
- Documented base16→slot derivation table (in code comments or `docs/`) + per-theme overrides.
- Every theme declares its `pair`; auto-switch follows pairings with catppuccin fallback; default = catppuccin mocha ↔ latte.
- Accent palettes per variant — light variants get their own accents.

TDD: theme-count/accessor tests, pairing integrity tests, derivation-table snapshot tests, light-variant accent checks.

## Answer

`Themes` catalog: exactly 50 (40 base16 + 4 catppuccin + 6 Gogh), flat accessors, `pair` as theme-name string (const-compatible), `pairFor`/`siblingOf`/`byName`, derivation table documented, default mocha↔latte. Some hexes approximated (noted).

Verification: `dart analyze` clean; tests green post-merge.
Commit: `add4ce0` (merged into `integration/logsmith-v1`).
