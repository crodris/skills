# Interrupted shipping runs

The T3 parent owns recovery across all shipping delegates for one request.
On first dispatch, record the task ID, mode, branch, checkout and zero recoveries in the parent thread.
On restart, read that record and the last attempt before acting.
Ask the child to record each completed stage, commit, review dispatch, checkout change and outstanding action in its thread before yielding.
Use the command's own completion notice for tests.
A separate monitor can keep a finished delegate waiting and prevent the parent from receiving its result.
Follow each dispatch's `next` without polling.

## On a completion notice

1. Ignore duplicate notices for a handled run or superseded child.
   Read `task_status` for the completed task and `t3_thread_read` with `view: "activity"` for its work and reviewer reports.
   Follow a continuation to the latest run, including one with no assistant message.
   If `hasPendingChildRuns`, an active run or a background task remains, follow `next` and leave it alone.
   Stop on `hasPendingQuestion` or `pendingApproval`.
2. Honor questions, approvals, cancellations, explicit blockers, failed gates and scheduled retries.
   Preserve a PR handoff or watch, hold result, quick push or merge.
   Never repeat these actions.
3. For a completed run with a missing result, check the branch, local and remote heads, working tree and PR state against the recorded work.
   Stop on conflicting evidence or an uncertain write.
   Recover completed reports from the actual dispatches using `../review-loop/models.md`.
   If interrupted during review, resume at triage only when the report check passes.
   Choose the first unfinished step from `settle`, `prove`, `simplify`, `review`, `triage`, `fix`, `confirm`, `push`, `file-pr`, `babysit` or `land`.
4. Run `node <full-send>/checkpoint.ts recover <step> <recoveries-used> <status> <workState> <outcome>`.
   Copy `status` and `workState` from `task_status`.
   Require the latest run to have completed as well.
   Use `missing` only for a finished delegate with no pending work or outcome from step 2, including a progress-only reply.
   Otherwise use `stop`.
   Only `RESUME <n> <step>` authorizes recovery.
   On `BLOCKED`, report the last completed step and what remains.
5. For a delegate started with `isolation: "worktree"`, report its worktree path and last completed step, and stop, since `delegate_task` cannot reopen another child's worktree.
   Record the source run ID and attempt `n` before dispatch.
   Automatically start a fresh Opus `delegate_task` with `clientRequestId` set to `<original-task-id>:recover:<n>`.
   Reuse the checkout the original delegate last recorded, such as a worktree that Settle the branch made, and name its path in the brief.
   Stop and report when that checkout is missing or not on the recorded branch.
   Keep the same mode.
   Pass the original brief, verified state, prior thread references, ledger, review budgets and next step.
   Resume there, preserving valid proof and completed reviews for the same SHA.
   Repeat only missing work and never skip a gate.
   The parent allows two recoveries total, including after a restart.
