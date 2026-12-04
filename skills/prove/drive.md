# Drive

Read by `prove` and by `../review-loop/before-push.md` when `drive` is set in `.full-send/config.md` on `origin/<base>`.

`drive` names what exercises the running product and leaves evidence behind: a command such as `bin/drive.sh run`, or `skill:<name>` for a verification skill that writes its own drive for each change.
`skill:<name>` resolves only to a skill the repository ships under `.claude/skills/`, `.agents/skills/`, or `.kiro/skills/`, never to a personal, plugin, or added-directory skill of that name.
The skill and every command it launches stay inside `../full-send/boundary.md`.
Invoke a skill-valued drive with what changed and why; it launches the product, drives the changed behavior, and names where its evidence landed.
Give the drive a timeout, and treat one past it as failed.

A drive runs only when the diff changes behavior, meaning what the running product does.
Documentation, comments, tests, and tooling configuration do not.
A drive that leaves no evidence has not run.

## In direct prove

When `prove` runs directly (and the caller did not pass skip drive), run the drive once after the verify loop ends.
A failed drive is a failed round.
When the caller asked for a commit, fix the cause and go back to the verify loop's step 1, and the round counts against its cap of five; otherwise return `FAIL <what failed>` without changing the tree.
`prove` passes only when the last round passed verify with no fixes and the drive passed.
Return the evidence path with the `PASS` line, since the pull request body carries it.

## Before push and in post-push fixes

In `full-send`, `prove` and `simplify` skip the drive so the product is driven once on the settled branch in `../review-loop/before-push.md`, after review returns `CLEAN` and before the push.
When that drive fails, fix the cause, re-run `prove` (`verify` and `drive`), and run one delta confirm review on the fix commit before pushing; failing past the loop cap returns `BLOCKED <what failed>`.
After a push, `babysit` step 7 runs the drive once (through `../review-loop/before-push.md` when a delta review runs, or directly before pushing on a minor-only behavior fix) only when a post-push bot, CI, or human fix changes runtime behavior, and a failed drive returns `BLOCKED <what failed>`.
Put the latest evidence path in the pull request body.
A drive never replaces `verify`, a bot, or review.
