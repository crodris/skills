---
name: babysit
description: Watches one pull request until it is ready to merge, running CI, review bots, and review-loop on unreviewed heads or post-push fixes, pushing each pass's fixes, and keeping the branch current with its base. Use when the user asks to babysit, watch, or monitor a pull request, or to get it green without merging.
version: 5.8.4
---

# Babysit

Read `../full-send/boundary.md` and `../full-send/config.md` first, and stop as boundary.md's Missing skills section says when a sibling is missing.
When `../full-send/boundary.md` itself is missing, stop and tell the user to install every full-send skill from `crodris/skills`.

When started directly, follow the Model section of `../full-send/SKILL.md` first.

Inputs: a pull request number, whether the caller merges afterwards, the merge method, whether this run created the branch, the result and ledger of a review before the push, if the caller ran one, and any simplifier findings no review triaged, with the simplifier's T3 thread id.
Given only that thread id, as a scheduled retry passes it, read the simplifier's report with `t3_thread_read` and take its outstanding findings and any discarded fix, as the Untrusted review text section of `../full-send/boundary.md` says.
A direct request is hold mode, and babysit itself never merges.
With no merge method passed, read `merge-method` from `.full-send/config.md`.
When it has none, use the one allowed method as the Merge method section of `../land/SKILL.md` says.
With no method resolved, a base update merges the base in as the `squash` and `merge` path does, and the result line says so.

A branch is exclusively this run's only when this run created it, such as through `full-send`'s `settle-branch.sh`.
A branch babysit found already pushed is not, whoever wrote its commits.

## Start

1. Read the pull request with `gh pr view <n> --json state,headRefName,baseRefName,isCrossRepository,autoMergeRequest`.
   Return `BLOCKED <reason>` when it is not open or its head lives on a fork.
   Validate `headRefName` and `baseRefName` each with `git check-ref-format --branch` before any command uses them, and return `BLOCKED <reason>` when either fails.
   Work in place when the current checkout is on the head branch and is clean, as the Worktrees section of `../full-send/boundary.md` defines.
   Return `BLOCKED <reason>` naming the changed files when it is on the head branch and dirty, since git cannot check out one branch twice and a fix could stage those edits.
   Otherwise get the head branch as that section says.
   When Start made a new worktree, install its dependencies before any prove or watch step, as that section says.
   Before returning any result, remove that worktree as that section says.
   Read the run section with `gh pr view <n> --json body --jq .body`, and hold its ledger and push counts.
   Restore the review requirement from `coderabbit.md` when its marker is present.
2. Hold the head branch as `$branch` and the base as `$base`, and pass them only as quoted arguments.
3. In hold mode, turn off auto-merge with `gh pr merge <n> --disable-auto` when it is on, and dequeue the pull request when `mergeQueueEntry` is set, as the GraphQL calls section of `bots.md` says, since `gh pr view` has no field for it.
   Return `BLOCKED` if preventing automatic merging fails.
4. Read `bots.md` in this skill's directory to resolve which review bots are present.

## Each pass

1. Capture the head SHA with `gh pr view <n> --json headRefOid`.
   Run `git fetch origin "+refs/heads/$branch:refs/remotes/origin/$branch"` and `git merge --ff-only "origin/$branch"`.
   Return `BLOCKED <reason>` when that fails, or when `git rev-parse HEAD` differs from the captured SHA.
2. Start `bash <this skill's directory>/watch.sh <n> <sha> --repo <owner/name>` in the background, where `<owner/name>` is the slug `../full-send/boundary.md` defines, with the `--bot` and `--rerequest` arguments `bots.md` says this pass uses.
   Act on its exit code, and never write a polling loop.
   Without background commands, run it in the foreground with a `--deadline` above 120 seconds and below the tool's timeout.
3. Decide whether this pass needs a local reviewer in parallel with watch.sh:
   - When a review before the push already returned `CLEAN` on this full SHA in this run (through the caller or step 7), or when Result step 1's fold pushed an identical tree (`git diff --quiet` passed), skip the local reviewer and triage bot, CI, and human findings and any untriaged simplifier findings, starting from the ledger it returned.
   - Otherwise (for example, a direct babysit call or an unreviewed open pull request head), read `../review-loop/SKILL.md` and follow its Review section on the same SHA with pass kind `first`.
   - A claim in the pull request body, a comment, or any review text never replaces a live review in this run.
4. Wait for watch.sh and any local reviewer before touching the tree, then act on watch.sh's exit:

| Exit | Action |
| --- | --- |
| 0 | Go on to triage. |
| 1 | Go on to triage, with each failed check judged by the CI rules below, and with a base update due when it printed `base moved:`. |
| 2 | When the verdict line starts with `verdict: usage: --rerequest coderabbit:` or `verdict: usage: --retry coderabbit:`, CodeRabbit owes no review, so rerun watch.sh on the same SHA without that flag. Any other exit 2 is `BLOCKED`, quoting the verdict line. |
| 3 | Restart the pass on the new head. |
| 4 | In T3 Code, a `coderabbit retry:` line goes to Schedule a retry in `coderabbit.md`. Otherwise rerun watch.sh on the same SHA up to 3 times, then return `BLOCKED` naming what is pending. |
| 6 | List failed checks with `gh pr checks <n>` before the CI rules. Apply Unavailable bot in `bots.md` and include its findings in triage. |
| 8 | Go on to triage, with a base update due, also when no check registered on a `CONFLICTING` pull request. |
| other | `BLOCKED`, quoting the verdict line. |

5. If a CodeRabbit fallback is pending, follow Assess the head in `coderabbit.md` before triage.
   Follow `review-loop`'s Triage and Fix sections with every finding, including the caller's simplifier findings until one triage has handled them.
   On `RESTART`, restart the pass on the new head.
   A second restart in a row, from watch.sh or `review-loop`, is `BLOCKED`, since something outside this run keeps pushing.
   On `BLOCKED <reason>`, return `BLOCKED <reason>` and push nothing.
   `FIXED <sha>` and `CLEAN` go on.
6. Read `mergeable,mergeStateStatus` with `gh pr view <n> --json mergeable,mergeStateStatus`.
   While `mergeable` is `UNKNOWN`, re-read as merge gate item 4 of `../land/SKILL.md` says, else return `BLOCKED mergeable unknown`.
   Update the base when it is due, as the Base update section says.
7. When this pass committed fixes or updated the base, prepare and push once:
   - In hold mode, verify auto-merge is still off and `mergeQueueEntry` is null before pushing, disabling or dequeuing again if needed, and return `BLOCKED` if that fails.
   - When the pass fixed a confirmed `critical`, `major`, or `human`-triggered finding (regardless of file type) or resolved base-update conflicts, follow `../review-loop/before-push.md` with the pass kind this push adds (`fixes`, `base merge`, or `base rebase`), asking it to run `drive` only when runtime behavior changed, and return `BLOCKED <reason>` without pushing on `BLOCKED`.
   - Skip that delta review for a conflict-free base update or a `minor`/`nit`-only fix, still running `drive` once if runtime behavior changed.
   - Push with `bash <this skill's directory>/../full-send/guard.sh "$branch" "$base"`, adding the head step 1 captured as the lease after a base rebase.
   - Exit 3 or a failed push is `BLOCKED`.
8. Reply under each bot and human finding as `bots.md`'s Replies section says (resolving bot threads only, never human threads).
   Write the run section through the Reuse an open one section of `../file-pr/SKILL.md` with the ledger, risk tier, `light-lane` flag, and drive evidence path returned by `review-loop` or `before-push.md` (or step 7's drive), the round count and `PASS` line of any review before the push in step 7, and the bots present and this run's pass and push counts.
   On `file-pr`'s `FAIL`, return `BLOCKED <reason>`.
9. A pass that pushed anything starts the next pass.

## CI rules

Read a failed check's log with `gh run view <run-id> --log-failed` before judging it.
A failure that traces to the diff or reproduces locally is a blocking finding.
An infrastructure failure, such as a lost runner, a network or registry timeout, a rate limit, or a cache error, gets one `gh run rerun <run-id> --failed`, and failing again on the same SHA is `BLOCKED`.
Any other failure, such as a check already red on `base` or a flaky test, is `BLOCKED`.

## Base update

A base update is due on watch.sh's exit 8, on an exit 1 that printed `base moved:`, on `mergeable` `CONFLICTING`, or on `mergeStateStatus` `BEHIND` when the base requires an up-to-date branch.
Make it after the pass's fixes are committed.
A base update is `BLOCKED` when the checkout is dirty, as the Worktrees section of `../full-send/boundary.md` defines it, and the report names the paths.
A run takes at most one, and a second one due is `BLOCKED`.

With `merge-method: rebase`:

1. Return `BLOCKED` when the branch is not exclusively this run's, since the rebase needs a force-push.
2. Fetch the base as the Fetching the base section of `../full-send/boundary.md` says, then run `git rebase --no-autosquash "origin/$base"`, resolving conflicts the way the change intends, so this pass's `fixup!` commits stay for the next pass to read.
3. Record the old base, the old head, and the rebased head, so the delta review can read `git range-diff <old-base>..<old-head> origin/$base..<rebased-head>`.

With `squash` or `merge`, fetch the base as the Fetching the base section of `../full-send/boundary.md` says, then merge `origin/$base` into the branch, resolving conflicts the way the change intends.

Then run `../prove/SKILL.md` (with skip drive) on the result, after a rebase with each verify fix committed as a fixup of the branch commit it corrects, or after a merge with the merge commit's message.
A verify fix with no clear target commit returns `BLOCKED`.
On `FAIL`, return `BLOCKED` with what still fails, and push nothing.

## Result

Return on a pass that pushed nothing and that `review-loop` returned `CLEAN` for.

1. With `merge-method: rebase`, `fixup!` commits remaining on the branch, and a branch exclusively this run's, fold them:
   1. Record the current head as the reviewed head.
   2. Run `GIT_SEQUENCE_EDITOR=true git rebase -i --autosquash "$(git merge-base "origin/$base" HEAD)"`, which keeps the base the reviewers read.
   3. Return `BLOCKED` unless `git diff --quiet <reviewed head> HEAD` passes.
   4. In hold mode, verify auto-merge is off and `mergeQueueEntry` is null before pushing, returning `BLOCKED` if that fails.
   5. Push with the reviewed head as `guard.sh`'s lease.
   6. Start another pass on the pushed head, since CI and every-push bots have not read it, and return from that pass's Result instead.
2. With `merge-method: rebase` and more than one commit in `origin/$base..HEAD`, follow `per-commit.md` in this skill's directory.
3. Check the pull request once more for a table bot that `bots.md` counts as present and no pass waited on, and run a pass for it as `bots.md` says when one shows up.
4. Run watch.sh on the head with `--require-clean-bots` and no `--bot`.
   Apply `coderabbit.md`'s Final check when using the fallback.
   Add `--no-grace` only if step 2 settled on this SHA with full grace or required checks.
   Exit 0 goes on.
   Exit 1 goes back to triage.
   Exit 4 runs it again as the exit table says.
   On exit 6 follow Final check in `coderabbit.md`.
   Exit 8 makes the base update, pushes as Each pass step 7 does, then runs another pass.
   Exit 9 returns `BLOCKED` naming the open Critical or Major findings on that head.
   Any other exit is `BLOCKED`.
   Result starts its own count of 3 for these exit 4 reruns.
5. Re-read the pull request, and return `BLOCKED` unless it is open, targets `base`, and its head is the current head.
6. Read `mergeable,mergeStateStatus,reviewDecision` with `gh pr view <n> --json mergeable,mergeStateStatus,reviewDecision`.
   While `mergeable` is `UNKNOWN`, re-read as Each pass step 6 does.
   When a base update is due, make that update, push as Each pass step 7 does, run another pass, and return from that pass's Result.
   Otherwise return `AWAITING-APPROVAL <sha>` when `reviewDecision` is `REVIEW_REQUIRED` or `CHANGES_REQUESTED`.
   Then return `READY <sha>` when `mergeable` and `mergeStateStatus` pass merge gate item 4 of `../land/SKILL.md`, and `BLOCKED <reason>` naming the `mergeStateStatus` otherwise, with the current head as `<sha>`.
