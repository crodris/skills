---
name: extract-taste
description: Measure a user-selected visual reference and turn its colors, type scale and layout into a reusable HTML design canvas. Use for explicit style extraction or reference matching from a public HTTPS page, saved HTML, PNG or JPEG.
version: 1.0.0
---

# Extract taste

## Measure

Use Node 24.12 or newer, Chrome and `playwright-core` 1.66.0 from a trusted installation.
For a global installation, set `NODE_PATH` to the output of `npm root -g`.
Run [measure.ts](measure.ts) here with one literal source argument.

- Public page: `node measure.ts site 'https://example.org/'`
- Local HTML with inline styles: `node measure.ts html 'path/to/page.html'`
- Local PNG or JPEG: `node measure.ts image 'path/to/image.png'`

For `site` and `html` only, `--theme dark|light` requests a theme and `--screenshot 'shot.png'` adds one viewport for missing content or theme conflicts.
Use portrait for phone and landscape for desktop.

Use only public pages without secrets in their URLs.
The [loader](source.ts) accepts one HTTPS page and 40 same-origin stylesheets over public IPv4.
Limits are three connections, 2 MB per response and 4 MB total.
It rejects redirects.
Chrome renders offline with page scripts disabled.
Fonts, images and external styles may be missing.

Use only the JSON output.
Never inspect the original page, source files, screenshots or older canvases yourself to fill gaps.
On failure or another format, report it and request a supported input or user-supplied design values.

## Build the canvas

Compare both widths in CSS pixels.
Use common sizes for secondary text and role examples for components.
`filled-action` shows the first two distinct opaque backgrounds on links and buttons.
Check each label's contrast against its paired background.
Measurements reflect the end of finite CSS animations.
Treat font families as hints and null values as unknown.
Flag incomplete screens and identify estimates.
Images give only dimensions, palette and `scheme`.
Report `schemeMismatch`.
Prefer the supplied palette for conflicts.
Label `tentative` type, from opacity-hidden elements, unconfirmed.

Write local `taste/<project-name>/index.html` with inline CSS.
Preserve existing files unless updating them.
Use no scripts, remote assets, source captures or third-party markup.

Define reusable `:root` variables for the palette, type, spacing and corners.
Show swatches, type samples, one characteristic layout and one new component using those variables.
Use original copy from the brief.
Check both widths for contrast, clipping and readable type.
Report the path, missing measurements and any substitutions.

Apply verified variables to project components only after the user approves implementation.
Preserve accessibility and brand constraints.
