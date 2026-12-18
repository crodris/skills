---
name: catch-up
description: Gets the user back into flow on an old thread, or drops and cleans it up when the work is no longer needed. Use when the user says "catch up", "catch me up", or "/catch-up".
version: 1.0.0
---

# Catch Up

Get the user back into flow on an old thread with minimal cognitive load, or clear it out if the work is no longer needed.

A "catch up" request authorizes closing this thread's own pull requests and issues, posting the teammate handoff comment, rebasing this thread's branch with `--force-with-lease`, cleaning up task-started resources, and settling on Drop.
Never merge or close a teammate's pull request.
When the `rewrite` skill can be invoked, call the Skill tool with "rewrite" on each GitHub comment before posting.
Check every GitHub comment for secrets and private details before posting, and verify that GitHub returned the comment URL.

## 1. Check if the work is still needed

Fetch the latest `origin` and verify against live GitHub and the current default branch:

- Was this thread's pull request already merged or closed?
- Does the problem still exist on the base branch (the pull request's base, else the default branch), or was it fixed, removed, or obsoleted by newer architecture?
- Is a core teammate already further along with a merged fix or a further-along open pull request?
- Is the work still significant enough to deserve the user's attention?

Choose **DROP** only when the evidence is clear.
Choose **CONTINUE** when the work is still needed or when dropping is a borderline call.

## 2A. DROP - close, notify, clean up, settle

1. **Close:** Close this thread's open pull request(s) and obsolete issues this thread opened, with a one-line reason.
   If closing in favor of a teammate's open pull request, leave the shared bug or feature issue open for their pull request to close.
2. **Notify:** If closed in favor of a teammate's open pull request, comment on their pull request linking this thread's closed pull request, stating it was closed in favor of theirs, and asking them to let the user know directly if theirs will not merge.
3. **Clean up:** Stop task-started processes and resources (dev servers, watchers, tunnels, preview processes, temp databases, and temp branches) strictly by recorded handle (task ID, PID after checking its command line, database name, or branch name), never by port, process name, or pattern.
   Leave shared data, unhandled items, and user-owned dirty worktree files untouched and note them.
   In T3 Code, call `unwatch_pull_request` if watching.
4. **Settle:** If every close and comment succeeded, call `t3_thread_organize` with `settle` as your last tool call when in T3 Code, then post a brief receipt.
   On any failure, report the blocker and leave the thread unsettled.

## 2B. CONTINUE - modernize and ELI5

1. **Modernize:**
   - Check base-branch changes since divergence for conceptual conflicts (changed APIs, invariants, or deleted or moved paths), since a clean rebase does not prove the implementation still fits.
   - If the goal still holds but the implementation no longer fits, stop before pushing and note the smallest credible rewrite in the ELI5.
   - Otherwise rebase this thread's branch onto the freshly fetched base (use and remove a detached disposable worktree if the active worktree has uncommitted user edits), verify intent with `git range-diff`, run focused checks for the touched area, and push only this thread's branch with `--force-with-lease` pinned to the pre-rebase head SHA.
   - After pushing from a disposable worktree, leave the active worktree and its edits untouched, and say in the ELI5 that its local branch still points at the pre-rebase head, so the user should commit or stash those edits and then run `git pull --rebase origin <this thread's branch>`.
   - With no pull request yet, rebase a clean local branch onto the latest base and leave dirty edits untouched.
2. **ELI5:** Leave the thread unsettled and summarize in plain English so the user can scan it in 15 seconds, with no commit logs or diff play-by-play:
   - **What this is:** One sentence on the problem and why it still matters.
   - **Where it's at:** Pull request or issue link, what is built, rebase or rework status, and live CI and review state.
   - **What's left:** 1 to 3 bullets on actual blockers or remaining work.
   - **Next step:** One concrete action or single decision, recommendation first.
