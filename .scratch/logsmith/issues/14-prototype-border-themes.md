# Prototype the ~25 border theme set

Type: prototype
Status: resolved
Blocked by: 08, 05

## Question

Ticket 08 gave each Theme a glyph set for the boxed kind, but we only sketched 4 sets (rounded/square/heavy/ASCII). The user wants ~25 named border themes. Prototype them: render a sample boxed log entry in ~25 candidate border styles so the set can be curated, and pin down what a "border theme" is beyond glyphs — style/color defaults? heading placement variants? corner ornaments?

## Answer

Resolved 2026-11-25 via prototype — `example/prototype_border_themes.dart` (`dart run example/prototype_border_themes.dart` renders all 25):

- **All 25 ship**: rounded, light-square, heavy, double, double-h-single-v, single-h-double-v, outer-block, full-block, shaded-{dense,medium,light}, dash-light, dash-heavy, triple-dash, quad-dash, corners-only, brackets, parens, star, diamond, circle, asterisk, ascii, ascii-equals, hash.
- **`BorderTheme` = glyph set + heading layout + weight hint**: each set declares its 8 glyphs (corners, top/bottom rule, left/right rail), its heading placement in the top rule (left/center/right), and — per the user's "thicker thin borders" note — a **weight hint** (`bold` recommended on the 14 thin sets); the Theme's `border` style slot can still override.
