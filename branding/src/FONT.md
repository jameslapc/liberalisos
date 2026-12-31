# LiberalisOS wordmark font

- **Font:** Exo 2
- **Weight:** 500 (Medium)
- **Letter-spacing:** 18 (SVG user units at `font-size="130"`)
- **CSS / web fallbacks:** Orbitron, then DejaVu Sans
- **License:** SIL Open Font License 1.1 (see `OFL.txt`)
- **Source:** [Google Fonts — Exo 2](https://fonts.google.com/specimen/Exo+2)
  Upstream: [github.com/googlefonts/Exo-2.0](https://github.com/googlefonts/Exo-2.0)

This is the official locked-in wordmark face (decided 2026-11-14).

Shipped lockup SVGs (`lockup.svg`, `lockup-outlined.svg`, and the
transparent variants) use outlined vector paths, so they do not depend
on the font being installed. `lockup-text-source.svg` keeps the
editable `<text>` version for future edits.

For CSS or other live text, use:

```css
font-family: "Exo 2", Orbitron, "DejaVu Sans", sans-serif;
font-weight: 500;
letter-spacing: 0.138em; /* 18/130, matching the lockup */
```
