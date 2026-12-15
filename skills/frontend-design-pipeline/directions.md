# Compare design directions

## Generate options

Choose the page or step where the visitor's task is hardest.
Generate two distinct layouts yourself, even without optional skills.
Include the current page as the third option when it exists.
Otherwise, a third layout is optional.
Vary hierarchy, layout, or interaction, keeping the same task, content, assets, and constraints.
For each option, state how its structure helps the visitor.

Create at least one option directly from the brief and project context before consulting external references or design tools.
Use these tools selectively for other options.

- When options converge, use `ui-ux-pro-max` with `--design-system` for ideas.
  Omit `--persist` and discard suggestions that conflict with the brief.
- For a requested reference match, use only the `crodris/skills` edition of `extract-taste` with `measure.ts`.
  If unavailable, skip extraction and follow the missing skill instructions.
  Never substitute raw reference content.

Use `frontend-design` and `design-taste-frontend` only on explicit request.

## Check before review

Build static HTML mocks using the same real content at phone and desktop widths.
Capture the current page with demo data or identify a reconstruction if the app cannot run.

Inspect each full page and its first screen at both widths.
Test narrow phones and widths near layout changes.
Check text contrast, tap targets, overlap, clipping, and content visibility inside containers.
Compare embedded components with their original behavior and dimensions.
Verify that the primary action remains reachable and that galleries, forms, and demos retain their content.
Fix mock defects and check again before scoring.
Report existing defects without editing the current page.

## Present and wait

Label every option with a letter, including the current page.
Keep the key private until the user picks.
Remove tool names, reference labels, model names, and identifying filenames from the mocks.

Use `html-comms` for one private comparison, with desktop and phone views for each option.
Show comparable views side by side and stack them on narrow screens.
Keep mocks at their actual viewport widths in scaled frames and allow full-size inspection.
The 100 KB cap covers the comparison page, not the mocks.
Without `html-comms`, use the harness's private publisher or report an unpublished local path if unavailable.

When requested directly or by standing instructions, run the council's `quick.md` once on the anonymous views.
Name reviewers in the scores table alongside the options.
Give their reasons without revealing design sources.

Present the comparison link and stop for a pick or a combination.
If the combination leaves the layout unclear, ask which structure to use.
For revisions, keep the previous version available and repeat the checks on the changed mocks.
After the pick, reveal the key and pass the approved choices to [the build](SKILL.md#build-and-verify).
