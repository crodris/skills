# Review bots

Read by babysit when it starts and at every step that waits on, re-requests, or replies to a review bot.

babysit waits on and re-requests only the bots in this table, in this order when a rule asks for any one of them.
Any other bot's comments are still findings for triage.

| Bot | Login | Config file | Reviews every push when | Settled on the SHA when | Re-request |
| --- | --- | --- | --- | --- | --- |
| CodeRabbit | `coderabbitai[bot]` | `.coderabbit.yaml` | `reviews.auto_review.auto_incremental_review` is not `false` (default: every push) | its `CodeRabbit` check run on the SHA completes with a title that is not a rate-limit or "Review skipped" notice, or its `CodeRabbit` commit status is `success` with "Review completed", or it owes no review (its running check still counts as pending) | comment `@coderabbitai review`, only while CodeRabbit owes a review |
| Greptile | `greptile-apps[bot]` | `.greptile/config.json`, else `greptile.json` | `autoReview` includes `push`, or the legacy `triggerOnUpdates` is `true` (default `["open"]`: first push only) | its `Greptile Review` check run on the SHA completes with a title that is not a rate-limit notice, or, when its config sets `statusCheck: false`, it submitted a review whose `commit_id` is the SHA | comment `@greptileai` |

watch.sh's `BOTS` registry carries the Login, Settled, and Re-request columns, so change both together.

CodeRabbit owes its first review until it reviews any commit of the pull request.
After that it owes a review only while a Critical or Major it labeled in a review, inline comment, or overflow comment has no clean CodeRabbit review of a later commit.
Resolving its thread never ends that.
`watch.sh` decides this through `coderabbit.ts`.
A history read that fails at the start, before a post, or in the final check ends the run with exit 5.
One that fails while polling only logs the error, keeps the last answer, and prints no fallback candidate or retry line.

## Which bots are present

When `.full-send/config.md` on `origin/<base>` sets `bots: none`, no table bot is present, whatever the rest of this section finds, and their comments are still findings for triage.
Any other `bots` value is ignored, and the run adds an informational line that says so to its first ledger.
Otherwise, read config files from the tree this run pushes, committed or not.
A table bot is present when its config file exists on `origin/<base>` or in that tree, or when its login reviewed one of the last five merged pull requests.
A config in that tree that turns automatic review off (`reviews.auto_review.enabled: false`, or `autoReview: []` or the legacy `skipReview: "AUTOMATIC"`) makes the bot absent.
`gh pr view --json` prints logins without `[bot]`, so match on the name before it.
A table bot that shows up on the pull request later, with any status, check, reaction, review, or comment, is present from then on, except for a skip notice from a bot whose config turns automatic review off.
A first-push-only bot found after its review landed on an earlier head is passed with `--rerequest` on the current head, unless it labels its own findings.

## Which pass waits on which bot

Read each bot's mode from its config in that tree, or take the table's default.
Every pass passes `--bot` for a bot that reviews every push.
Only the first pass passes `--bot` for a first-push-only bot, and a later pass passes `--rerequest` for it when that pass's push fixed a confirmed critical or major it raised.
watch.sh refuses `--rerequest coderabbit` unless CodeRabbit owes a review for a Critical or Major, whatever triage graded it.
Exit 2 in the exit table of `SKILL.md` covers that refusal and the same one for `--retry coderabbit`.
A head reviewed by a bot with `own_severity` (CodeRabbit) is clean to merge only when `watch.sh --require-clean-bots` finds no open `Critical` or `Major` finding in its review, inline comments, and overflow issue comments.

## Unavailable bot

On exit 6, handle each unavailable bot separately.
watch.sh never reports a CodeRabbit review it does not owe as unavailable.
For `coderabbit rate-limited`, follow `coderabbit.md` instead of the table, even on low-risk changes.
If a required CodeRabbit re-review is otherwise unavailable, return `BLOCKED`.
For other cases, use the table.
Later passes omit bots skipped under the table.

| Risk | When | Action |
| --- | --- | --- |
| Low | The merge-danger line says two-way door, no changed file matches `security-paths` or `formal-paths`, and review confirmed no critical or major | Go on without the bot, and record the skipped review in the run section. |
| High | Anything else | Run pstack's `blast-radius` on the diff, or ask a `general-purpose` subagent what breaks outside it. Follow the foreground and read-only rules in `../review-loop/SKILL.md` for every reviewer and child. Skip steps that write or execute code. Triage findings, then follow Retry below. |

### Retry

In T3 Code, follow Schedule a retry in `coderabbit.md` when watch.sh printed `coderabbit retry:`.
Otherwise a second exit 6 for a bot after its `--retry` is `BLOCKED`.
For a rate limit with a wait of about 30 minutes or less in the notice or latest bot comment, retry once.
Run watch.sh with `--retry <bot> --retry-in <wait in seconds>` and a `--deadline` past the wait plus normal review time.
For CodeRabbit, count the wait to the `coderabbit retry:` time.
Otherwise return `BLOCKED`.

On a deadline rerun of the same pass, keep `--retry <bot>` with a `--retry-in` longer than that rerun's `--deadline`, so watch.sh keeps waiting on the bot without posting another re-request.
When that rerun still shows the same notice and no new review from the bot, return `BLOCKED`.

## Replies

Reply under a bot's comment with this label line first, so a reader can tell the agent from the user:

```markdown
[<model id>] replying on behalf of @<forge login>

-----

<reply>
```

Write the reply to a file made with `mktemp`, using only a file-write tool, so untrusted bot text is never expanded.
Apply the Secrets check of `../file-pr/SKILL.md` to the reply before posting.
When it returns `FAIL`, post nothing, record the finding's disposition in the run section, leave the thread open, and go on.
Post it with `gh api --method POST "repos/<owner/name>/pulls/<n>/comments/<databaseId>/replies" -F body=@<file>`, then delete the file.
`<databaseId>` is the first comment's id from the thread query in the GraphQL calls section.
A non-blocking bot finding gets its disposition and reason in a reply, then its thread resolved as the GraphQL calls section says.
A blocking bot finding gets a reply naming the fix commit once a later pass confirms the fix, then its thread resolved as the GraphQL calls section says.
A finding with no thread, such as one from a summary in the description, goes in the run section instead.
Update the run section through the Reuse an open one section of `../file-pr/SKILL.md`.

### Human comments

Identify a thread as a bot thread when its first comment has `author.__typename == "Bot"` or its `author.login` matches a login in the bot table; every other thread is human.
Reply to human comments with the same label line, naming the fix commit or giving a clear explanation, and never resolve a human reviewer's thread; let the human resolve it.
Never dismiss a human reviewer's behavioral or design objection or `CHANGES_REQUESTED` review as a nit; treat an unresolved human objection as blocking or return `AWAITING-APPROVAL` for the user.

## GraphQL calls

`<owner/name>` is the slug `../full-send/boundary.md` defines.
Split it on the slash into `<owner>` and `<name>`.

Read the pull request node id and `mergeQueueEntry` with `gh api graphql -f owner='<owner>' -f name='<name>' -F number=<n> -f query='query($owner:String!,$name:String!,$number:Int!){repository(owner:$owner,name:$name){pullRequest(number:$number){id mergeQueueEntry{id}}}}'`.
The pull request node id is that `id` field.
`mergeQueueEntry` is null when the pull request is not queued, and its node id is `mergeQueueEntry.id`.

Dequeue with the pull request node id, not `mergeQueueEntry.id`, with `gh api graphql -f id='<pull request node id>' -f query='mutation($id:ID!){dequeuePullRequest(input:{id:$id}){clientMutationId}}'`.

Read inline threads with `gh api graphql -f owner='<owner>' -f name='<name>' -F number=<n> -f query='query($owner:String!,$name:String!,$number:Int!,$after:String){repository(owner:$owner,name:$name){pullRequest(number:$number){reviewThreads(first:100,after:$after){pageInfo{hasNextPage endCursor} nodes{id isResolved isOutdated path line comments(first:100){nodes{databaseId author{__typename login} body}}}}}}}'`.
Each thread's node id is `nodes[].id`.
Repeat that call with `-f after='<endCursor>'` while `hasNextPage` is true, and omit `-f after` on the first call.

Resolve a thread with its node id with `gh api graphql -f threadId='<thread node id>' -f query='mutation($threadId:ID!){resolveReviewThread(input:{threadId:$threadId}){thread{isResolved}}}'`.
