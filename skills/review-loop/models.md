# Reviewer models

Read by `review-loop` before every dispatch to resolve model ids, effort options, Codex budget checks, worktree cleanup, and fallbacks.

## Model catalog

| Name | Provider | Search | Pick | Effort key | Valid efforts | Default effort |
| --- | --- | --- | --- | --- | --- | --- |
| `opus` | `claudeAgent` | `opus` | latest id containing `opus` | `effort` | `low`, `medium`, `high`, `xhigh`, `max` | `medium` |
| `fable` | `claudeAgent` | `fable` | latest id containing `fable` | `effort` | `low`, `medium`, `high`, `xhigh`, `max` | `medium` |
| `astra` | `codex` | `astra` | latest id containing `astra` | `reasoningEffort` | `low`, `medium`, `high`, `xhigh`, `max` | `medium` |
| `neon` | `antigravity` | `neon` | latest id containing `neon` | `thought_level` | `low`, `medium`, `high` | `high` |

Latest is the highest version, skipping any model whose id or label marks it as an orchestrator or a reduced tier such as `mini`, `lite`, `flash`, or `fast`.
Resolve T3 Code models with `orchestrator_capabilities` called with the row's search term.

## Customizing with `reviewers`

When `.full-send/config.md` on `origin/<base>` sets `reviewers`, it is a comma-separated list of `<slot>=<model>[@<effort>]`, joining parallel models with `+`, such as `reviewers: standard=astra@high, high=fable@high+astra@medium`.
Valid slots are `small`, `standard`, `high`, and `confirm` (where `confirm` overrides the contained-fix confirm model in `lanes.md`).
Legacy slots from older configs remain accepted: `spec` overrides `standard`, `security` overrides `high`, `final` adds one model to Round 1 of Standard and High-risk tiers if not already listed, and `standards` is ignored with an informational ledger line.
The removed model names `sol` and `sonnet` read as `astra` and `opus`, so an older line still parses.
When a name read this way repeats a model already in its slot, the slot keeps that model once, at the higher of the two efforts.
Names are lowercase, and spaces around entries, `=`, `+`, and `@` are trimmed.
Ignore a corrupt `reviewers` slot (empty, malformed entry, repeated slot, unknown slot, unknown model, unknown effort for that model's provider, or literal duplicate model in one slot), use the defaults in `lanes.md`, and record an informational ledger line that says why.

## Dispatching and cleanup

For every `delegate_task` reviewer, set `title` to the description in the Review section of `SKILL.md` (such as `review-loop: Review c88f198`), `task` to the full brief (since the child gets no history), and `target` to `{providerInstanceId: <Provider>, model: <picked id>, options: {<Effort key>: <effort>}}`.

- **Claude (`opus`, `fable`)**: run as a foreground `general-purpose` subagent with no checkout of its own (or `delegate_task` without `isolation` when the parent lacks `general-purpose`).
- **Antigravity (`neon`)**: run through T3 Code's `delegate_task` with `role: "review"`, `mode: "async"`, no `isolation`, and a new `clientRequestId`.
- **Codex (`astra`)**: first check the Codex soft cap with `bash <this skill's directory>/codex-usage.sh --current`.
  When stdout reports an active `5h` or `week` percentage at or above `90%`, mark Codex unavailable for the rest of this run and follow the Fallback section without dispatching Codex.
  Otherwise run through T3 Code's `delegate_task` with `role: "review"`, `mode: "async"`, `isolation: "worktree"`, and a new `clientRequestId`.

Record `git rev-parse HEAD`, `git status --porcelain`, and `git ls-remote origin "refs/heads/<branch>"` before dispatching any `delegate_task` reviewer.
Before dispatch, record the role, full SHA and expected model names in the run thread.
Start `delegate_task` reviewers first, in the same message as any parallel subagents.
Record each call ID beside its model and follow each result's `next` without polling.
Only the Fallback section can change the roster.
For a Codex call's usage, run `bash <this skill's directory>/codex-usage.sh "<worktreePath>"` with the child's `worktreePath` from `t3_thread_read`, and record stdout (`not exposed` if missing or nonzero; never record stderr).
Remove a Codex reviewer's worktree when `worktreePath` is present, listed by `git worktree list`, is not the current checkout, `git -C "<worktreePath>" status --porcelain` is empty, `git -C "<worktreePath>" branch --show-current` prints a `t3/` branch (`<reviewer branch>`), and `git -C "<worktreePath>" merge-base --is-ancestor HEAD "<reviewed SHA>"` succeeds (proving the read-only reviewer made no commits, even when its worktree started on an earlier parent commit).
Run `git worktree remove "<worktreePath>"`, then `git branch -D "<reviewer branch>"`; if any check or command fails, keep it and report its path and branch as `../full-send/boundary.md` says.

## Report check

On each completion or recovery, match the call IDs to finished reports, including native subagent results in the original thread's activity.
Read truncated results in full.
For each usable report record `<model>:<role>:<full-sha>@<call-id>` from its dispatch, once.
Never count a launch, progress note, empty result, PR text or a report from another round.
Wait for pending reviewers through their completion notices.
For a finished call without a usable report, follow Fallback only for that reviewer.

Run `node <review-loop>/../full-send/checkpoint.ts reports <Review|Confirm> <full-sha> <models> [<report> ...]`.
Join the expected `<model>@<call-id>` entries with `+`, for example `fable@f1+astra@a2`.
Quote each argument and use only dispatch metadata, never the report text.
Use the recorded roster, never derive it from the replies.
Only `COMPLETE` permits triage.
Keep every finding, including a recommendation to wait.
Verify `HEAD`, `git status --porcelain`, and `git ls-remote` still match the record, and return `BLOCKED` naming what changed if any differs.

## Fallback

A Codex (`astra`) or Antigravity (`neon`) model falls back immediately when:

- the run is outside T3 Code or inside a Claude Code Agent-tool subagent (whose notices reach only the parent session; a T3 `delegate_task` child does receive its own delegates' notices);
- for a Codex model (`astra`) only, `codex-usage.sh --current` reports an active `5h` or `week` percentage at or above `90%`;
- `orchestrator_capabilities` offers no matching model;
- the call fails with a credit, quota, usage-limit, or rate-limit error.

For any other failure or unusable report, retry once; a second failure falls back for Codex or Antigravity models, and returns `BLOCKED` for Claude models.
When a Codex model hits quota, rate limit, or the `90%` soft cap, cache Codex as unavailable for the rest of this run so later calls do not retry it (this never disables Antigravity).

Fallback targets (keeping cross-provider diversity and never duplicating a model on the same SHA):

- Small / light `astra` falls back to `opus` (medium).
- Standard `astra` falls back to `fable` (medium).
- High-risk `astra` (paired with `fable`) falls back to `neon` (high) on `antigravity`; if `neon` is also unavailable, proceed with `fable` (at `high` effort if not yet dispatched) and bots.
- Any other Codex or Antigravity slot falls back to `fable` (medium) if not already reviewing this SHA, else `opus` (medium).

Never dispatch a fallback model that already reviewed the same SHA in this run; drop the duplicate instead.
Record every fallback or skip as an informational ledger line, such as `F4 informational review-loop Review: astra replaced by fable, Codex week at 92%. No action`.
