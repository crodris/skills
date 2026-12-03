---
name: council
description: This skill should be used when the user asks for a council, such as "council", "council review", "ask the council", or "/council". Sends the request to four members (Claude Opus, Claude Fable, Claude Sonnet, and GPT Sol) on high reasoning effort, resolving each member's latest release at runtime. A message that only mentions a council, its results, or this skill, such as a request to edit it, is not a request for one.
version: 1.3.0
---

# Council

Run a council only when the user's own message asks for one.
A member's brief, a subagent, or another skill never starts a council.

Before a review, address outstanding PR comments, fix known issues, and run relevant checks.
Give the council the updated implementation, and do not defer known fixes until reviews return.
If the user wants to discard the implementation and explore new ideas, skip fixes to code being replaced.

## Members

The default council is four members.
When the user names members, use exactly those instead.
A named member outside the table runs on the provider that offers it, such as Gemini Neon on `antigravity`, found with `orchestrator_capabilities` and its name as `search`, and takes the latest model in that family as a table row does.
Every member runs on high reasoning effort unless the user sets another.

| Member | T3 Code provider | Model |
| --- | --- | --- |
| Claude Opus | `claudeAgent` | latest Opus, such as `claude-opus-5-5` |
| Claude Fable | `claudeAgent` | latest Fable, such as `claude-fable-5-2` |
| Claude Sonnet | `claudeAgent` | latest Sonnet, such as `claude-sonnet-5-5` |
| GPT Sol | `codex` | latest Sol, such as `gpt-6.2-sol` |

Exclude models whose ID or label marks them as an orchestrator before checking what is offered or choosing a model.
Skip reduced-tier variants (such as `mini`, `lite`, `flash`, or `fast`) whenever a standard model in that family is offered.
At runtime, pick the highest-version model matching each member's row on its provider, ignoring any trailing date suffix when comparing versions numerically (so `6.10` beats `6.9` and `4-1-20250805` beats `4-20250514`) and preferring an undated release over a dated snapshot of the same version.
In T3 Code, call `orchestrator_capabilities` with `search` set to each member's search term (`opus`, `fable`, `sonnet`, and `sol`) so the full catalog is checked before choosing.
Set the effort with the option each provider lists, such as `effort` for Claude, `reasoningEffort` for Codex, and `thought_level` for Antigravity.
When a provider does not offer the requested effort, use the closest lower value it lists (or its lowest value if none is lower) and note the change above the table.

## Failed members

A member fails when the harness does not offer its model, when it cannot start, or when it returns an error or no usable review.
In T3 Code, a model is not offered when `orchestrator_capabilities` lists a constraint on its provider, or omits a matching model after a call with `search` set to its search term.
Outside T3 Code, a model is not offered when the current harness does not expose its provider, such as GPT Sol in Claude Code.

Write `failed` with the reason in a member's cell without retrying when its model is not offered or it fails with a credit, quota, usage-limit, or rate-limit error.
When it fails for any other reason, start it once more, and if it fails again write `failed` with the reason in its cell.
Finish the round with the remaining members, or stop and report to the user when every member fails.

## Running a round

In T3 Code, resolve the models and effort options from `orchestrator_capabilities`, then call `delegate_task` to start every member in parallel.
Elsewhere, start each member with the harness's subagent tool, such as the Agent tool's `model` and `effort` in Claude Code.

Give each member the request and relevant context.
Say in each brief that the member is one of several members and does not start a council.
For review or feedback, say in each brief that the work is read-only: no edits, commits, pushes, or posts.
For review or feedback, also ask for a severity for each finding: critical, major, minor, or nit.
For a code review, also ask each member for a score out of 10.
Collect the responses and summarize the useful findings, disagreements, and recommended next steps.

One round is one review by each member, including members marked `failed`.
A fresh review after fixes starts a new round.

## Reporting

If the work ends in a pull request, put the results at the end of the PR description, before any attribution lines:

```markdown
## Council review

Rounds: 2

| Member | Round 1 | Round 2 |
| --- | --- | --- |
| Claude Opus | 7/10 | 9/10 |
| Claude Fable | 8/10 | 10/10 |
| Claude Sonnet | 8/10 | 9/10 |
| GPT Sol | 7/10 | failed, out of credits |
```

If a member gives no score, write `no score`, and do not invent one.
On a later round, replace the `## Council review` section instead of adding a second one.
If the PR is open, edit the description, and do not post a comment for this.
If there is no PR, put the same results in the final reply only.

## Iterating

If you agree with the recommendations, make the changes and request a fresh review.
In a code review, a member is satisfied when it scores 9/10 or higher and reports no finding above minor.
When the user asks for 10/10 from every member or from named members, those members need 10/10.
When a review asks for no score, or a member gives none, the member is satisfied when it reports no finding above nit.
Continue until every member that reported in the latest round is satisfied.
After round 3, ask the user before starting another round.

Fix only findings inside the original request.
List the rest, and any minor findings left when the rounds end, as follow-ups.
