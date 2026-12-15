---
name: frontend-design-pipeline
description: Use for the frontend design pipeline, comparing design directions, or designing a new or redesigned site, app screen, flow, or visual identity. Show private mocks before implementing an open design choice. For a supplied final design or an established pattern, build directly.
version: 1.4.0
---

# Frontend design pipeline

Identify the audience, the task a visitor must complete, and the real content the design must handle.
Read the brief, existing components, PRODUCT.md, and DESIGN.md where available.
Follow user instructions first, then the project's design system, then the current implementation.

## Choose the scope

- **Supplied final design or routine edit.** Follow the supplied design or reuse the existing pattern.
  Skip competing mocks.
  A reference for inspiration still leaves a design choice.
- **Open layout choice within a brand.** Compare structures for the new page, flow, or component while holding the brand fixed.
- **New or replacement identity.** Compare visual directions and layouts together.

For a new screen or identity without PRODUCT.md, use Impeccable's `init` to capture the brief.
For either comparison, follow [directions.md](directions.md) and wait for the user's pick before building.
For a review-only request, stop after the comparison.

## Build and verify

Use `emil-design-eng` only when motion or interaction needs design.
Give Impeccable the approved layout and any motion decisions.
Treat a supplied design or selected mock as pinned so it skips further design rounds.
Preserve the current look unless the user approved a new identity.

For layout-only changes and routine edits, keep design system files unchanged through final documentation.
Before replacing an existing DESIGN.md, show the file and wait for explicit permission to replace it.
For new and approved replacement identities, record reusable rules in Impeccable's `reference/document.md` seed format.

Build with Impeccable, then run its `critique` and `polish`.
Repeat the [visual checks](directions.md#check-before-review) on the real build.
Complete the visitor's task with keyboard and touch where applicable.
Check reduced motion and relevant loading, empty, and error states.
Try a new identity on a second page or a difficult state before applying it everywhere.
For an approved identity, use Impeccable's documenter to replace the seed with verified tokens.
Keep page-specific choices in the implementation.

## Companion skills

| Use | Skill | Source |
|---|---|---|
| Required | `impeccable` | pbakaus/impeccable |
| Optional | `ui-ux-pro-max` | nextlevelbuilder/ui-ux-pro-max-skill |
| Optional | `extract-taste` | ibelick/skills |
| Optional | `html-comms` | crodris/skills |
| Optional | `council` | crodris/skills |
| Optional | `emil-design-eng` | emilkowalski/skills |

When a needed skill is missing, give its install command once, `npx skills@latest add <source> -s <skill> -g`.
Never run it yourself.
Stop if Impeccable is missing.
Otherwise continue without the missing skill unless the user requires it.
