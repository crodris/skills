---
name: review-loop
description: Reviews one pull request head with a risk-tiered reviewer brief covering intent, callers, conventions, tests, formal and verify-skill drift, and security, triages findings into one ledger, and fixes blocking issues in one batch. Read by full-send before pushing and by babysit when post-push fixes need review; use when the user asks for one review-and-fix pass on the current pull request.
version: 5.7.0
---

# Review loop

Read `../full-send/boundary.md` and `../full-send/config.md` first, and stop as boundary.md's Missing skills section says when a sibling is missing.
When `../full-send/boundary.md` itself is missing, stop and tell the user to install every full-send skill from `crodris/skills`.

Inputs: the pull request (if open), the pinned head SHA, `base`, what changed and why (including any intent packet), the pass kind (`first`, `fixes`, `base merge`, `base rebase`), the merge method, whether the branch is exclusively this run's, the ledger so far from the run section that `../file-pr/SKILL.md` defines, and the rounds or pushes so far.

## Review

Read `lanes.md` and `models.md` in this skill's directory to resolve the risk tier and the model(s) for this pass.
Round 1 (`first` pass) reads the whole diff against `origin/<base>` with one unified brief per model in the tier:

1. **Intent and correctness**: verify the diff meets the originating issue or stated intent and agreed tradeoffs, and report what is missing, wrong, or not asked for.
2. **Callers and blast radius**: for every modified exported symbol, schema, API contract, or shared helper, run `git grep` at the SHA to confirm direct callers and consumers do not break; stay scoped to the diff and its direct callers and do not wander through unrelated files.
3. **Written conventions**: check changed lines against written rules in `AGENTS.md`, `CLAUDE.md`, `CODING_STANDARDS.md`, and contributing docs read from `origin/<base>` (after fetching it as `../full-send/boundary.md` says) that linters and `verify` do not already enforce.
4. **Test quality**: check new and edited tests for weakened or deleted assertions, over-mocking that hides changed behavior, or bug fixes with no test that fails without the fix, and report each as `major`.
5. **Formal and verify-skill drift**: when the repository has formal specs (`*.tla`, `formal/`, or `formal-paths`), report modified modeled state transitions or invariants whose spec was not updated as `major`; when it has a `verify-*` skill with `features/`, report an added or removed user-facing surface whose feature map was not updated as `major`.
6. **Security and one-way doors**: for steps that run commands, read untrusted input (forks, pull request, issue, or review text), touch secrets, auth, permissions, or destructive git ops (`reset`, force push, delete, `--admin`), or change schemas, migrations, or persisted formats, check injection, guards, and rollback safety (adding `lanes.md`'s security brief rules on High-risk diffs).

Ask each Round 1 Fable and Astra reviewer for an independent merge assessment with evidence.
Name affected callers, likely regressions and their impact, whether a revert restores behavior and data, and which tests cover those risks.
End with `<fable|astra>:<effort>:<full-sha>:<low|medium|high>:<merge|wait>` in lowercase.
Choose `low:merge` only for contained, reversible changes with adequate coverage and no blocking finding.
Keep the verdict and supporting evidence with the actual dispatch in the ledger.

A later pass runs the confirm model from `lanes.md` on open finding IDs and the delta only.
For `fixes`, read the fix commits.
For `base merge`, read `git show --remerge-diff <merge-sha>`.
For `base rebase`, read the recorded `git range-diff`.
A push carrying both fixes and a base update reads both.
On a `fixes` pass, the reviewer also checks whether the same defect exists in any sibling path the pull request changes against `origin/<base>`, and reports whether each open finding ID is `resolved` or `still open` with evidence.
A base update with no conflicts and a `fold` pass after autosquash (identical tree) need no reviewer call.

Dispatch Claude reviewers (`opus`, `fable`) as `general-purpose` subagents in parallel and in the foreground, with no checkout of their own, never another agent type such as `coderabbit:code-reviewer` and never a review CLI or review skill.
When the parent lacks `general-purpose`, start them through `delegate_task` without `isolation`.
Dispatch Codex (`astra`) and Antigravity (`neon`) reviewers as `models.md` says.
Start every reviewer of one dispatch in one message so parallel models run together; keep native subagents in the foreground so reports return to the calling agent.
Describe each as `review-loop: <Role> <the SHA's first 7 characters>`, such as `review-loop: Review c88f198` or `review-loop: Confirm c88f198`.
Brief each with the full SHA, `git diff --stat "origin/$base...<sha>"`, what changed and why, the verify status, the severity definitions below quoted word for word, and the read-only rule: read the change with `git show <sha>:<path>` and rules from `origin/<base>`, search with `git grep <pattern> <sha>`, compare with `git diff`, `git show --remerge-diff`, or `git range-diff`, never run the pull request's code (tests, builds, or scripts), and never write files, push, post, merge, or modify the pull request.

A reviewer that returns nothing usable, or ends on an error or timeout, follows `models.md`'s Fallback section.
Require the report check in `models.md` before triage of each dispatch.
Record one usage line per reviewer call in the ledger (`U<n> <role> (<model>) <sha7>: <usage>`), recording the usage `models.md` gives for Codex models and the subagent tool's `tokens=<n>` (or `not exposed`) for others.

## Triage

1. Collect findings from every surface: the reviewers, inline comments, summary comments, review bodies, bot summaries in the pull request body, and any simplifier findings the caller passed.
   Read inline threads as the GraphQL calls section of `../babysit/bots.md` says, and skip resolved or outdated threads.
2. Re-read the head, and when it is no longer the pinned SHA, discard every result except the usage lines and return `RESTART`.
3. When another pull request already makes this one obsolete, return `BLOCKED` naming it, and ask before closing this one.
4. Verify every claim against the code, since reviewers and bots are sometimes wrong.
   Merge reports with one root cause into one finding, naming every source that found it, and noting `missed by <model>` when parallel Round 1 models split on it.
5. Give every finding a stable id (`F1`, `F2`) in the ledger, with its source, location, severity, and disposition.
   A finding repeated on a later head keeps its id.
   Human reviewer comments follow the Human comments rule in `../babysit/bots.md`.

## Severity

Assign the severity from what the finding describes, not from a reviewer's label, and use `major` when it cannot be placed.
Never downgrade a severity-labeling bot's own `Critical` or `Major` label (such as CodeRabbit on the current head) to merge past it: either fix it and get zero `Critical` and zero `Major` findings from that bot on a new head, or return `BLOCKED` naming the disputed bot finding for the user.
Confirm the claim separately from placing the severity.

> `critical`: security vulnerability, data loss, broken core invariant, or intended case wrong. `major`: real bug callers will hit within intent, broken or weakened test coverage, formal-spec or verify-skill drift, or unsafe one-way-door migration. `minor`: contained improvement or code smell that does not break behavior. `nit`: cosmetic style, wording, or naming preference, unreachable case, untouched code, or negligible cost.

A finding about code this change does not touch, a case the code cannot reach, or a cost too small to measure is a `nit`, whatever label it came with.
The exception is a copy of a fixed defect found in another file the pull request changes, which takes the severity of the defect it copies.

## Blocking

Blocking means a verify failure, a failed check the change caused, a confirmed `critical` or `major`, or an unanswered human `CHANGES_REQUESTED` comment or objection.
Confirmed `critical` and `major` findings require a confirm review after fixing.
Once every comment in a `CHANGES_REQUESTED` review has been fixed or replied to (and no confirmed `critical` or `major` remains), the standing review state no longer blocks this pass so `babysit`'s Result can return `AWAITING-APPROVAL <sha>`.
An unresolved human objection that cannot be fixed safely returns `BLOCKED` with both sides for the user.
A confirmed `minor` that is worth making and contained (touches only the named code plus at most a test, adds no behavior, and has a one-sentence reason) is batched into Round 1's fix pass only, and never triggers Round 2+, a confirm review, or an extra push on its own.
Everything else is non-blocking and gets a disposition with its reason.

## Budget

Default cap is 3 review rounds (or 3 post-push passes), extended to 5 only when an open `critical` or `major` concerns security, auth, data loss, formal invariants, or concurrency.
Past the budget, return `BLOCKED` with the open findings.
A pass whose new findings are all non-blocking dispositions them (batching worthwhile contained minors on Round 1) and returns `CLEAN`.
A finding disputed twice is `BLOCKED` with both sides for the user to decide.
Other than a copied defect in another file below, a confirmed `critical` or `major` whose root cause an earlier round or push already carried a fix for is `BLOCKED`, since the fixes are going in circles.
A copy of a fixed defect found in another file is a new finding, not going in circles.

## Fix

Apply every blocking fix (plus worthwhile contained minors on Round 1) in one batch.
Run the fixer on `opus`.
Keep the fix minimal: prefer deleting or narrowing code over adding speculative fallbacks, record `git diff --shortstat "origin/$base...HEAD"` before and after in the ledger, and trim unnecessary diff growth before committing.
Re-check the risk tier in `lanes.md` after applying fixes.

Read `../prove/SKILL.md` and follow it on the batch, telling it to skip the drive (since `before-push.md` runs the drive once after fixes and review settle).
With `merge-method: rebase` on a branch exclusively this run's, commit each fix as a fixup of the branch commit it corrects; otherwise commit the batch once.
On `FAIL`, return `BLOCKED` with what still fails.

## Result

Return `FIXED <sha>` with the proven fix commits and the highest severity that triggered the fix (`critical`, `major`, `minor`, or `human`), `CLEAN` when nothing requires further review, `RESTART` when the head moved, or `BLOCKED <reason>`.
Return with that result the full ledger so far with this pass's changes (`Ledger: none` when it has no findings, plus usage lines), the risk tier, and whether `light-lane` applies.
A fixed `critical` or `major` counts as resolved only after a confirm pass verifies the fix commit resolves it and adds no regression.
