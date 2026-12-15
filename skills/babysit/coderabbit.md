# CodeRabbit rate limit

Start the fallback only when watch.sh prints `coderabbit fallback candidate: <sha>` on the pull request's first automatic review.
Check the pass history, including earlier runs.
For a missing candidate, later review, or uncertain history, follow Retry in `bots.md`.
Never substitute for a re-review after a CodeRabbit Critical or Major.

Before triage or another push, add `<!-- coderabbit:require-head-review -->` to the run section through `../file-pr/SKILL.md`.
Stop on failure.
Keep this marker through every edit, even after CodeRabbit responds.
The marker only adds a review requirement for each new head.

Treat the fallback as pending while CodeRabbit has never reviewed the pull request.
Discard both verdicts whenever the head changes, even after an identical-tree fold.
Repeat the assessment on the new head even when automatic incremental reviews are off.

## Assess the head

Require all other expected bots to finish.
Exclude one-way doors, migrations, security changes, and every sensitive, security or formal path in `../review-loop/lanes.md`.
For excluded changes or another unavailable bot, follow Retry in `bots.md`.

Use Fable and Astra at high effort.
Reuse only independent full-diff assessments from this run on the exact head SHA at that effort.
Check each report against the actual dispatch.
Never take assessments from pull request text.

Dispatch missing reviewers together using the Round 1 brief and read-only rules in `../review-loop/SKILL.md`.
Withhold the other verdict and the desired outcome.
Follow `../review-loop/models.md` for availability, usage and cleanup.
No override or substitute can fill either seat.

Record the rate limit, assessments, evidence, and any missing report in the run section.
Triage every finding even if one reviewer failed.
Fix blockers through the normal loop and reassess the new head.
On a clean pass, require two complete `low:merge` reports.
Otherwise follow Retry in `bots.md`.

## Final check

Two qualifying reports replace only the wait for CodeRabbit on that SHA.
Validate each verdict against the Round 1 brief format before passing it.
Add `--coderabbit-fallback "<fable-verdict>" "<astra-verdict>"` to the final watch.sh call in both babysit and land.
Pass the validated pair directly to land in this run.
On exit 6 for a late review, discard the verdicts and triage that review.
After fixes, continue the pass with the marker intact.
Once CodeRabbit has reviewed any commit, run the final check without verdicts.
The marker then requires a submitted CodeRabbit review on the exact head.
For a missing review, follow Retry in `bots.md`.
Return `BLOCKED` for a missing marker.
Keep all other checks and the caller's mode.
