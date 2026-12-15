# CodeRabbit rate limit

Mark the fallback pending only when watch.sh prints `coderabbit fallback candidate: <sha>` on the pull request's first automatic review.
Check the pass history, including earlier runs.
For a missing candidate, later review, or uncertain history, follow Retry in `bots.md`.
Never substitute for a re-review after a CodeRabbit Critical or Major.

Keep the fallback pending across pushes until CodeRabbit completes its review.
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
Add `--coderabbit-fallback "<fable-verdict>" "<astra-verdict>"` to Result step 4.
On exit 6, discard the fallback and triage the CodeRabbit review.
If triage finds fixes, continue the pass.
Otherwise confirm a CodeRabbit review on the current head, then run Result step 4 again without the fallback.
Without that review, follow Retry in `bots.md`.
Keep all other checks and the caller's mode.
