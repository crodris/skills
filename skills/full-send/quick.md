# Quick mode

Read by `full-send` in quick mode, which `quick-send` starts.
Quick mode lands a small change by pushing it straight to the base branch, with no pull request, so it spends no review-bot check.
It runs `full-send` through Call the skills step 2, then follows the steps below in place of steps 3 to 6.

## Before the steps

- Settle the branch cases 1 and 5 name an open pull request, so stop there and tell the user to run `full-send` on that pull request.
- Resolve `merge-method` as merge mode does.

## Steps

1. Follow `../review-loop/before-push.md` as Call the skills step 3 says, with no open pull request and pass kind `first`.
   On `BLOCKED`, stop and push nothing.
2. When the risk tier is not Small / light, or the ledger holds an open critical or major finding, stop and push nothing.
   Tell the user the tier and that `full-send` ships the branch through a pull request.
3. Fetch the base as the Fetching the base section of `boundary.md` says.
   When `git merge-base --is-ancestor "origin/$base" HEAD` fails, run `git rebase "origin/$base"`, follow `../prove/SKILL.md` with nothing to commit and skip drive, and repeat from step 1.
   Stop when the base moves a third time.
4. With `merge-method: squash`, run `git reset --soft "origin/$base"` and commit once, titled like the repository's commits, with each old commit subject in the body.
   The tree stays the reviewed head's, so the review record still covers the new commit.
5. Push with `git push origin "HEAD:refs/heads/<base>"`, writing the base name literally and never through a variable, since the review gate reads the push by a dry run.
   Never force the push.
   When git rejects it because the base moved, go back to step 3.
6. Watch the base pipeline as the Release section of `../land/SKILL.md` says, with the pushed SHA as the merge commit.
   When it fails, report the failed run and that the base is red, and offer the fix as a new quick send.
   Never revert or force-push the base.
7. Clean up:
   - When this run created a worktree, remove it as the Worktrees section of `boundary.md` says.
   - In a checkout that has `$branch` checked out, run `git switch "$base"` and then `git merge --ff-only "origin/$base"`.
   - Fetch the base again, and when `git merge-base --is-ancestor "$branch" "origin/$base"` passes, delete the branch with `git branch -D -- "$branch"`, and otherwise keep it and report why.
   - Leave any remote copy of the branch in place and name it in the cleanup result.

## Result

End with `LANDED <sha> quick`, then the release result and the cleanup result, each in one line, or with `BLOCKED <reason>`.
Give the summary in the Report section of `SKILL.md`, which has no `file-pr`, `babysit`, or `land` line in quick mode.
