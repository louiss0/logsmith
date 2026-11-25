# Research theme corpora with 50+ named schemes

Type: research
Status: resolved
Blocked by: none

## Question

Which existing terminal color-scheme corpora can supply ~50 named themes for logsmith to port? Survey base16 (~300 schemes, tinty/theming repos), Gogh (~200), catppuccin, terminal.sexy, iTerm2-Color-Schemes, and charm/lipgloss-adjacent sets. For each candidate: count of schemes, machine-readable format, license compatibility with an MIT Dart package, and whether schemes carry dark/light background metadata (needed if the theme system adapts to terminal background). Recommend which corpus (or mix) the default-50 ticket should draw from.

## Answer

Draw the default 50 primarily from **base16 (tinted-theming/schemes)**: 373 MIT-licensed YAML schemes, every one with an explicit `variant: dark|light` field and a uniform 16-color palette that maps cleanly onto logsmith's Theme slots. Supplement with all 4 MIT-licensed catppuccin flavors (explicit `dark` flag) and a curated handful from Gogh's `data/themes.json` (1,257 themes, MIT/Apache dual-licensed, `variant` tagged). Avoid iTerm2-Color-Schemes for bulk import — 582 of its 1,087 tracked schemes have unknown licenses and ~53 are GPL/nonfree — and skip terminal.sexy (unmaintained, largely a base16 subset).

Full findings: `.scratch/logsmith/research/theme-corpora.md`
