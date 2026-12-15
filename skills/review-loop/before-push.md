# Review before the push

Read by `full-send` step 3 and by `babysit` before pushing fixes, so every push lands clean and CI runs once without fix pushes canceling it.
A round is one Review, Triage, and Fix on local commits, a pass that pushes nothing.

Inputs: the committed head, `base`, the pull request if one is open, what changed and why (including any intent packet), any simplifier findings, the pass kind, the merge method, whether the branch is exclusively this run's, the ledger so far, and whether to run `drive` once review is clean.

## Rounds

1. Pin the head with `git rev-parse HEAD`.
2. Follow the Review section of `SKILL.md` on that SHA.
   With no pull request open, check the diff against what changed and why.
3. Follow the Triage section of `SKILL.md`, skipping pull request reads while none is open, and comparing the pinned SHA with `git rev-parse HEAD` in step 2.
4. Decide the next action using the Blocking and Budget sections of `SKILL.md`:
   - On `RESTART`, an unresolved human objection that cannot be fixed safely, or any `BLOCKED <reason>`: return `BLOCKED <reason>` and push nothing.
   - When any blocking condition holds (verify failure, confirmed `critical` or `major`, or an unanswered human `CHANGES_REQUESTED` comment): apply the batch through the Fix section, then start the next round on the new head with pass kind `fixes` (unless only human comments were answered with no code changes, in which case go to step 5).
   - When nothing blocks and Round 1 has worthwhile contained minors: apply them in one batch through the Fix section and go straight to step 5 without starting Round 2.
   - When nothing blocks: go to step 5.
5. When `drive` is set on `origin/<base>`, the caller asked to run it, and the diff changes runtime behavior, run `drive` once here as `../prove/drive.md` says (including its fix and delta confirm path on failure, counting against `SKILL.md`'s Budget cap).
6. With `merge-method: rebase`, the caller's pass kind `first`, a branch that has not been pushed yet and is exclusively this run's, and `fixup!` commits on it, record the current head as the reviewed head, fold them with `GIT_SEQUENCE_EDITOR=true git rebase -i --autosquash "$(git merge-base "origin/$base" HEAD)"`, and return `BLOCKED` unless `git diff --quiet <reviewed head> HEAD` passes (leaving post-push folds to `babysit` Result step 1).
7. Return `CLEAN <sha>` (the full head after the last round, drive fix, or fold) with the risk tier, `light-lane` flag, ledger, round count, last `PASS` line from `prove`, and the drive's evidence path when a drive ran.

The caller pushes only while `git rev-parse HEAD` equals that `<sha>`, and returns `BLOCKED` otherwise.
The round cap, disputed-twice stop, and going-in-circles stop in the Budget section of `SKILL.md` apply across all rounds.
