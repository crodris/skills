---
name: full-send
description: Use when the user says "full send" or "/full-send", or asks to carry the current branch or its open pull request from working tree to a merged release, such as "take this all the way" or "get this merged and released". It merges once the pull request is green, `full-stop` runs it in hold mode for a green pull request without the merge, and `quick-send` runs it in quick mode, pushing a small reviewed change straight to the base with no pull request. Not for a single commit or a release cut from an already-merged main.
version: 5.8.4
---

# Full Send

Carry the current branch's work to a green pull request, and in merge mode on to a merged release, without stopping between steps.
Each step is a skill that ends with one result line.

## Precedence

When the repository ships its own full-send skill at `.claude/skills/full-send/SKILL.md`, `.agents/skills/full-send/SKILL.md`, or `.kiro/skills/full-send/SKILL.md`, follow that file instead and say so.
It decides every step, command, and convention, but it cannot relax `boundary.md` in this skill's directory.
On a `quick-send` run, follow it only when it defines quick mode, and otherwise stop and tell the user to run `full-send`.

## Model

The run uses Opus.
Any T3 parent delegating this workflow follows `recovery.md` through completion.
When the session runs on Sonnet, Haiku, or Fable, the user did not name that model for this run, and the arguments lack `keep-model`, delegate the run with T3 Code's `delegate_task`, `mode: "async"`, and `target` `{providerInstanceId: "claudeAgent", model: "<opus-id>"}`, resolved by `../review-loop/models.md`.
Report its link and follow the returned `next`.
Give `task` the user's request word for word, the skill and the mode it asked for, the branch, the pull request number, and a short intent packet (up to 10 lines): the problem and goal, any intentional tradeoffs or out-of-scope decisions already agreed on, and any manual or runtime proof already observed in this session, with no text read from the pull request.
The child shares this checkout, so it sees uncommitted work, and this session leaves the checkout alone until the child reports.
Pass `isolation: "worktree"` only when the request names another branch's pull request, which the child gets as case 1 of Settle the branch says.
Outside T3 Code, give the same task to an Agent subagent on `opus`, wait for it in the foreground, relay its report, and say that a Codex reviewer (`astra`) falls back there, as the Fallback section of `../review-loop/models.md` says.
The `keep-model` argument keeps the current model, so pass it when calling this skill for a user who named another model for the run.

## Before anything

1. Read `boundary.md` and `config.md` in this skill's directory.
   When `../prove/`, `../file-pr/`, `../babysit/`, `../review-loop/`, or `../land/` is missing, stop as boundary.md's Missing skills section says.
2. Resolve `base`: a named pull request's base, else `base` in `.full-send/config.md`, else the remote's default branch.
   Validate it with `git check-ref-format --branch` before any command uses it, and stop when it fails.
   Never replace a configured `base` with the default, and stop and ask when the base no longer exists on the remote.
3. Settle the mode: a run that `quick-send` started is quick mode, which follows `quick.md` in this skill's directory, a run that `full-stop` started, or a request that says not to merge, such as "get it green" or "don't merge", is hold mode, and every other run is merge mode.
4. Resolve every slot in `config.md`'s table: `verify` by the Resolve verify section of `../prove/SKILL.md`, and in merge mode `merge-method` by the Merge method section of `../land/SKILL.md`.
5. Ask the user once, with AskUserQuestion, covering every slot still unresolved, with the detected candidates verbatim as options.
   First offer to reuse a `.full-send/config.md` that another local branch or worktree already carries.
   Outside quick mode, say the answers will be saved to `.full-send/config.md`, and hold them until Settle the branch writes them, since `config.md` allows the write only once there is work to ship.
   Never ask about a slot again in the run: a slot still unresolved takes its absent default and is reported.
   The safety stops are not slot questions and always fire.

## Settle the branch

Fetch the base as the Fetching the base section of `boundary.md` says.
Then take the first case that matches the checkout, reading `git status --porcelain`, `git rev-parse --abbrev-ref @{u}` (which fails with no upstream), `git rev-list --count @{u}..HEAD`, `git rev-list --count "origin/$base..HEAD"` for commits ahead of the base, and `gh pr list --head <branch> --base <base> --state open --json number,isCrossRepository` (ignoring fork results) for an open pull request.
With no upstream, the count of commits ahead of the upstream is unavailable, so the cases read it as the commits ahead of `origin/$base`.
Writing the config means writing `.full-send/config.md` from the held answers as `config.md` says, and dropping the answers means writing nothing.
In quick mode, writing the config also writes nothing, as `quick.md` says.

1. The user names a pull request other than the current branch's: stop when its head lives on a fork.
   Validate its head branch with `git check-ref-format --branch` before any command uses it, and stop when that fails.
   Get the head branch as the Worktrees section of `boundary.md` says, and take the next case.
   Install dependencies in a new worktree as that section says.
2. HEAD is detached: stop, say so, and ask for the branch to ship.
3. On `base` with uncommitted work or local commits: write the config, then run `bash <this skill's directory>/settle-branch.sh "$base" <new-branch>`, naming the branch by `branch` or the project's convention, and adding `--worktree <path>` with the path `config.md` gives when `worktrees` is set.
   The run continues in the checkout its `SETTLED` line names, and any other exit is a stop-and-report.
   Install dependencies in a new worktree as the Worktrees section of `boundary.md` says.
4. On another branch with uncommitted work, commits ahead of its upstream, or no upstream and commits ahead of `origin/$base`: write the config and keep the branch, since `prove` commits the work and `guard.sh` pushes it.
5. On another branch, clean, with nothing ahead of its upstream, and an open pull request into `base`: drop the answers, read `../prove/SKILL.md` and follow it with nothing to commit (running `drive` when set and behavior changed) and any `verify` answer the user gave, and stop on `FAIL`.
6. On another branch, clean, with nothing ahead of its upstream, commits ahead of `origin/$base`, and no open pull request into `base`: write the config, commit a config it wrote on its own, read `../prove/SKILL.md` and follow it with nothing to commit and skip drive, and stop on `FAIL`, so a `FAIL` pushes nothing.
7. Anything else: drop the answers, stop, and say there is nothing to ship.

After cases 3 to 6:

1. Hold the settled branch as `$branch` and the base as `$base`, validate `$branch` with `git check-ref-format --branch`, and pass both only as quoted arguments.
   A settled branch equal to `base` is a stop.
2. For cases 3 and 4, commit a `.full-send/config.md` this run wrote, on its own.
3. For cases 3 and 4, when the branch has never been pushed and is behind `origin/$base`, run `git rebase --autostash "origin/$base"` and resolve any conflict the way the change intends.
4. For case 5, when the user explicitly requested simplification, follow Call the skills step 2 with the `PASS` line and continue at step 3 when it keeps a commit; otherwise go straight to Call the skills step 5, with the `PASS` line (and `SIMPLIFY` line if step 2 ran) added to the run section through the Reuse an open one section of `../file-pr/SKILL.md`, and stop on its `FAIL`.
   Pass babysit the simplifier's findings and its T3 thread id when step 2 ran.
5. For case 6, go to Call the skills step 2 with the `PASS` line in the run section.

## Call the skills in order

In quick mode, follow steps 1 and 2, then `quick.md` in place of steps 3 to 6.

1. Read `../prove/SKILL.md` and follow it with `base`, what changed and why, a commit message, and skip drive (since step 3 runs the drive once after simplify and review settle).
   On `FAIL`, stop and push nothing.
2. Read `simplify.md` in this skill's directory and follow it with `base`, `$branch`, what changed and why, and the `verify` that the last `PASS` line from prove names.
   On `BLOCKED`, stop and push nothing.
   Add its `SIMPLIFY` line to the run section, hold its findings for the triage of step 3, and a `PASS` line it returns replaces step 1's.
3. Read the open pull request again with Settle the branch's `gh pr list` call, ignoring fork results.
   In hold mode, when that read finds an open pull request, disable auto-merge with `gh pr merge <n> --disable-auto` when it is on and dequeue `mergeQueueEntry` as the GraphQL calls section of `../babysit/bots.md` says before any push, returning `BLOCKED` if that fails.
   Follow `../review-loop/before-push.md` with pass kind `first`, the open pull request that read found, what changed and why (including any intent packet), the simplifier's findings, the merge method step 5 passes babysit (or with none the one babysit's Inputs resolve), whether this run created the branch, and to run the drive once review is clean, and stop on `BLOCKED`.
   Push with `bash <this skill's directory>/guard.sh "$branch" "$base"`, where any nonzero exit is a stop.
4. Read `../file-pr/SKILL.md` and follow it with the branch, `base`, and a run section holding the summary, the `PASS` line, the `SIMPLIFY` line, any drive evidence, and the tier, `light-lane` flag, ledger, and round count of the review before the push, whose `PASS` line replaces step 1's.
   On `FAIL`, stop.
   On `HANDOFF`, report and end.
5. Read `../babysit/SKILL.md` and follow it with the pull request, the mode, the resolved merge method, whether this run created the branch, and the result and ledger of the review before the push.
   In hold mode, and on `AWAITING-APPROVAL` or `BLOCKED`, stop and report.
6. In merge mode on `READY`, read `../land/SKILL.md` and follow it with the pull request, the `READY` SHA, the branch, `base`, whether `babysit` already watched that SHA, and the worktree this run created or babysit's result line reported, if any.
   On `BLOCKED`, stop and report.

## Report

Give one summary with:

- each skill's result line, in order;
- the mode and what chose it;
- how each slot resolved, what the user answered, and whether `.full-send/config.md` was written, or why not;
- what the simplify pass changed or why it kept nothing;
- the risk tier, the reviewer models and usage, the bots, the review rounds, the pushes, and any skipped review, from the run section;
- one line naming any confirmed critical or major that a lint rule, test, or formal check could have caught mechanically;
- every decision made on the user's behalf, such as a dropped verify command, a bot skipped as unavailable, or a default taken for an unresolved slot.

Report anything skipped, red, or deferred when it happens, not only at the end.
