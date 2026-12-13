# Quick mode

Read by `full-send` in quick mode, which `quick-send` starts.
Quick mode lands a small change by pushing it straight to the base branch, with no pull request, so it spends no review-bot check.
It runs `full-send` through Call the skills step 2, then follows the steps below in place of steps 3 to 6.

## Throughout the run

- Stop when the user names a pull request, or when `gh pr list --head <branch> --state open --json number,isCrossRepository` finds an open one, ignoring fork results.
  Check this before Settle the branch takes a case, and again before each push.
  Tell the user to run `full-send` on that pull request.
- Stop when `base` holds a character other than a letter, a digit, `.`, `_`, `/`, or `-`, since the push writes it into a command literally.
- Stop unless `git remote get-url --push --all origin` prints exactly what `git remote get-url origin` prints, so the push reaches the repository the run reads.
- Stop unless `git config --type=bool --get push.followTags` prints nothing or `false`, since the push would also send local tags.
- Write no `.full-send/config.md`, and use an answer for this run only, since a change that holds that file is never Small / light.
- Never ask about `merge-method`.

## Steps

1. Record `git rev-parse "refs/remotes/origin/$base"` as the reviewed base.
   Follow `../review-loop/before-push.md` as Call the skills step 3 says, with no open pull request and pass kind `first`.
   On `BLOCKED`, stop and push nothing.
   When it returns a head that no reviewer read, such as after Round 1's minor fixes, run one more round on that head with pass kind `fixes`, since the review gate needs a record for the pushed commit.
2. Stop and push nothing when any of these holds, and tell the user why and that `full-send` ships the branch through a pull request:
   - The risk tier is not Small / light.
   - The ledger holds an open critical or major finding.
   - A changed file holds behavior that nothing exercised, as the proof coverage item of the Merge gate section of `../land/SKILL.md` says.
3. Fetch the base as the Fetching the base section of `boundary.md` says.
   When `git merge-base --is-ancestor "origin/$base" HEAD` fails, run `git rebase "origin/$base"`, and follow `../prove/SKILL.md` with nothing to commit and skip drive.
   Stop on its `FAIL`, and otherwise repeat from step 1.
   Stop when the base moves a third time.
4. Stop unless `git rev-parse HEAD` is the reviewed head that step 1 returned.
   When `merge-method` resolves to `squash` without a question, as the Merge method section of `../land/SKILL.md` says, soft reset to `origin/$base` and commit once.
   Title the commit in the style of the repository log, with each old commit subject in the body.
   Record the full SHA of `HEAD` as the candidate.
   Stop unless `git diff --quiet <reviewed head> <candidate>` passes, so the pushed tree is the reviewed one.
   Stop unless `git merge-base --is-ancestor <reviewed base> <candidate>` passes, so the push can only move the base forward.
5. When `release` is not `none`, first wait until `gh run list --repo <owner/name> --branch "$base" --limit 100 --json status --jq '[.[] | select(.status != "completed")] | length'` prints `0`, since a release must not overlap the push.
   Run it every 30 seconds for up to 60 minutes, and stop when that time runs out or the command fails.
   Push with `git push --force-with-lease="refs/heads/<base>:<reviewed base>" origin "<candidate>:refs/heads/<base>"`, as its own command.
   The lease makes git reject the push when the base no longer holds the reviewed base, even when someone reset it to an older commit.
   Write both SHAs and the base name literally, never through a variable, since the review gate reads the push by a dry run.
   Never use `--force` or a `+` refspec, and never leave out the lease value.
   When git rejects the push, fetch the base again.
   Repeat from step 1 when `origin/$base` differs from the reviewed base and still contains it, and stop otherwise.
6. Watch the base pipeline as the Release section of `../land/SKILL.md` says, with the pushed SHA as the merge commit.
   When it fails, report the failed run and that the base is red, and offer the fix as a new quick send.
   Never revert or force-push the base.
7. Clean up, from a checkout other than a worktree this run created:
   - Remove a worktree this run created, as the Worktrees section of `boundary.md` says.
   - In the worktree that holds `$base`, update it to `origin/$base` without creating a merge commit.
     When none holds it, run `git switch "$base"` first in the checkout that holds `$branch`.
     Report a refusal and go on.
   - Fetch the base again.
     When `git merge-base --is-ancestor "refs/heads/$branch" "origin/$base"` passes and no worktree has `$branch` checked out, run `git branch -D -- "$branch"`.
     Otherwise keep the branch and report why.
   - Leave any remote copy of the branch in place and name it in the cleanup result.
   - After the steps above, when `post-merge` names a command and none of them was refused, run it in the worktree that holds `$base`, only when that worktree is at `origin/$base` with no uncommitted tracked changes.
     Report a nonzero exit in the cleanup result, and when the command did not run, report it as skipped and why.

## Result

End with `LANDED <sha> quick`, then the release result and the cleanup result, each in one line, or with `BLOCKED <reason>`.
Give the summary in the Report section of `SKILL.md`, which has no `file-pr`, `babysit`, or `land` line in quick mode.
