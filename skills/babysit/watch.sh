#!/usr/bin/env bash
# watch.sh - wait until a pull request's checks and review bots settle on one
# pinned head SHA, with one GraphQL call per poll, and exit with a code that
# says how it ended. babysit runs it instead of a hand-written loop.
#
# usage: watch.sh <pr-number> <head-sha> --repo <owner/name>
#          [--bot <bot>]... [--rerequest <bot>]... [--retry <bot>]...
#          [--retry-in <seconds, default 0>] [--silent-after <seconds, default 600>]
#          [--deadline <seconds, default 1800>] [--interval <seconds, default 30>]
#          [--no-grace] [--require-clean-bots] [--coderabbit-fallback <fable> <astra>]
#   <bot> is coderabbit or greptile.
#   --no-grace sets SETTLE_GRACE to 0 for an already-watched SHA while still
#   enforcing required checks and the no-checks-registered guard.
#   --require-clean-bots exits 9 when CodeRabbit, the own_severity bot,
#   has a Critical or Major finding still open on <head-sha>: a review body on
#   that SHA, an overflow issue comment for it, or an inline comment the bot
#   posted on that SHA (original_commit_id) or that sits on it (commit_id) with
#   an unresolved review thread. GitHub moves an inline comment's commit_id to
#   the current head while its line still exists, so a finding posted on an older
#   head and since resolved does not count. A thread still open on a comment whose
#   line has since changed keeps an older commit_id, so it does not count either.
#
# CodeRabbit's reviews, inline comments, and issue comments go through
# coderabbit.ts, which says whether CodeRabbit owes its first review, owes a
# review of a fix for a Critical or Major it labeled, or owes none. A pull
# request with no CodeRabbit review, comment, check, or `@coderabbitai` mention
# owes its first review, and watch.sh gives that answer without running node.
# A CodeRabbit that owes none settles on any skip, rate limit, or silence, and
# its running check still counts as pending. That read runs when a poll first shows
# CodeRabbit unsettled, when its notice changes, every WATCH_REFRESH seconds
# while a request is pending, right before each re-request and the deadline
# retry line, and in the final check. A rate-limit block in CodeRabbit's summary
# that names <head-sha> is a notice, and an unanswered `@coderabbitai review`
# counts as this run's post. A rate limit in CodeRabbit's check run or status on
# <head-sha> answers an earlier request, as a summary notice does. A CodeRabbit
# check run or status counts as a review only when it completed at or after the
# pull request's creation, so a shared commit reviewed under another pull request
# settles nothing.
# A rate limit on --bot coderabbit prints a fallback candidate line when
# other bots settled, this run posted no CodeRabbit re-request, CodeRabbit
# owes its first review, and the pull request has at most 100 commits, and a retry line, "coderabbit retry: <time> in
# <seconds>s, id <id>", when the notice names its wait. A --retry held past
# the deadline by a later reset also prints that retry line. --coderabbit-fallback
# requires the PR marker from coderabbit.md and implies --require-clean-bots.
# --require-clean-bots exits 6 while CodeRabbit owes a fix review, and on a
# marked pull request while it owes its first review and no assessments came.
# With no --bot it waits on the checks alone.
# A GitHub Actions workflow on the SHA that has not finished counts as a pending
# check, and one that failed before creating any check run counts as a failed
# check. A SHA with no check run or commit status at all never passes while the
# base branch has a pull request workflow (a pull_request or pull_request_target
# trigger in a workflow's `on:` block) or a required check: it prints "no checks
# registered yet" and keeps waiting until the deadline, or exits 8 at once when
# the pull request is CONFLICTING, since GitHub runs no pull_request workflow on
# a conflicting pull request, even inside the wait for late checks. A base with
# no such workflow settles as before.
# When the base branch's rulesets or branch protection name required
# checks, it settles once each of them has reported and finished. Otherwise it
# never settles in its first SETTLE_GRACE seconds, so a check or workflow that
# registers late is still waited on.
# --rerequest <bot> implies --bot <bot> and posts the bot's re-request comment
# once, after a poll finds the pull request open on <head-sha> and the bot not
# settled; a notice older than that post is then ignored.
# --rerequest coderabbit exits 2 before any poll unless CodeRabbit owes a fix
# review, and posts only while it still does. It checks that such a finding is
# open, not that this push fixed it; babysit decides that.
# --retry <bot> implies --bot <bot> and asks again for a review that a rate limit
# stopped, once, no sooner than --retry-in seconds after the start; for
# CodeRabbit it exits 2 before any poll unless a review is owed, and waits until
# the retry time its notice names.
#
# | Exit | Meaning                                                              |
# | ---- | -------------------------------------------------------------------- |
# | 0    | settled, every check passed                                          |
# | 1    | settled, one or more checks failed; prints each failed check's name  |
# | 2    | usage error, gh or jq missing, or a --rerequest or --retry for a     |
# |      | CodeRabbit review it does not owe                                    |
# | 3    | head moved: it is no longer <head-sha>                               |
# | 4    | deadline passed before settling; prints what is still pending, which |
# |      | includes "no checks registered" for a SHA that has none              |
# | 5    | forge error: 3 consecutive failed polls, a failed re-request         |
# |      | comment, or a failed read of CodeRabbit's history before a post or   |
# |      | in the final check, or of the pull request's review threads,         |
# |      | including a finding with no thread; prints the error text            |
# | 6    | a bot cannot review; prints "<bot> <reason>: <notice>", where the    |
# |      | reason is rate-limited or out-of-credits only when every other bot   |
# |      | is settled or itself unavailable, no check is pending, no required   |
# |      | check is missing, and the grace window allows it, or silent (no      |
# |      | status, check, review, or comment on the SHA after --silent-after    |
# |      | seconds or at the deadline, with nothing else pending), or a prior   |
# |      | CodeRabbit review rules out the first-review fallback, or CodeRabbit |
# |      | owes a fix review, or the marked PR lacks review evidence for this   |
# |      | head, or the fallback lacks its PR marker                            |
# | 7    | pull request is no longer open (MERGED or CLOSED); prints its state  |
# | 8    | the base branch moved since the start and the new base commits touch |
# |      | files this pull request changes, after every check passed, or a      |
# |      | CONFLICTING pull request has no check registered, at any point       |
# | 9    | --require-clean-bots found a Critical or Major bot finding still     |
# |      | open on <head-sha> (see the option above for what counts as open)    |
#
# stdout gets a status line on each poll whose status changed, then any
# coderabbit fallback candidate and retry lines, then one verdict line. gh's stderr is
# passed through, except from the review reads, which name a failure instead.
# The first poll that finds the pull request open on <head-sha> appends
# "<head-sha> <UTC time>" to full-send/watch.log under $XDG_STATE_HOME, or under
# ~/.local/state when that is unset or not absolute, so a merge gate can tell
# that this head was watched. A failed write warns on stderr and changes no exit.
# Requires bash, gh, and jq, and Node 22.18 or later for coderabbit.ts.

# shellcheck disable=SC2016 # jq and GraphQL programs use $ for their own variables.
set -euo pipefail

finish() {
  echo "verdict: $1: $2"
  case $1 in
    passed) exit 0 ;;
    failed) exit 1 ;;
    usage) exit 2 ;;
    moved) exit 3 ;;
    deadline) exit 4 ;;
    forge) exit 5 ;;
    unavailable) exit 6 ;;
    closed) exit 7 ;;
    base-moved) exit 8 ;;
    bot-findings) exit 9 ;;
  esac
}

{ command -v gh && command -v jq; } >/dev/null || finish usage "watch.sh needs gh and jq on PATH"

# After a fresh push, workflows register over many seconds, and a fast one can
# pass before a slow one exists, so with no required checks to wait for,
# settling waits this long. WATCH_GRACE overrides it for tests.
SETTLE_GRACE=${WATCH_GRACE:-120}
# While a requested CodeRabbit review is pending and not running, its summary
# comment can gain a rate-limit notice with no new check, so watch.sh reads the
# history again this often. WATCH_REFRESH overrides it for tests.
CR_REFRESH=${WATCH_REFRESH:-300}
MAX_FAILED_POLLS=3

# Mirrors the table in bots.md; change both together.
# login is the GraphQL login, which has no [bot] suffix.
# A bot settles on whichever of status, check_run, or review_on_sha it defines.
# own_severity matches the bot's own Critical or Major label in a comment body,
# in each CodeRabbit format: "</picture> Major**", "**🟠 Major**", and "_🟠 Major_".
# It is written for both jq and JavaScript, so coderabbit.ts reads the same one.
# history marks the bot whose review history coderabbit.ts reads.
# A status's skipped pattern is a notice that asks for a re-request, in a status
# description or a check run title.
# A skipped check run is a re-request notice, not a settle.
# A check run whose title is a rate-limit or out-of-credits notice is that notice, not a settle.
# CodeRabbit reports a check run on newer installs and a commit status on older ones.
# Either one settles it apart from a skipped check run or a notice title.
BOTS='{
  "coderabbit": {
    "login": "coderabbitai",
    "rerequest": "@coderabbitai review",
    "own_severity": "(</picture>|🔴|🟠)\\s*\\*{0,2}\\s*(Critical|Major)",
    "history": true,
    "check_run": "CodeRabbit",
    "status": {"context": "CodeRabbit", "settled": "Review completed", "skipped": "Review skipped"}
  },
  "greptile": {
    "login": "greptile-apps",
    "rerequest": "@greptileai",
    "check_run": "Greptile Review",
    "review_on_sha": true
  }
}'

QUERY='query($owner:String!,$repo:String!,$n:Int!,$sha:GitObjectID!){repository(owner:$owner,name:$repo){
 pullRequest(number:$n){state createdAt headRefOid body baseRefName baseRef{target{oid}}
  files(first:100){pageInfo{hasNextPage} nodes{path}}
  reviews(last:30){nodes{author{login} commit{oid} submittedAt body}}
  comments(last:30){nodes{author{login} updatedAt body}}
  commits(last:100){totalCount nodes{commit{oid statusCheckRollup{contexts(first:100){nodes{...context}}}}}}}
 object(oid:$sha){... on Commit{committedDate statusCheckRollup{contexts(first:100){pageInfo{hasNextPage} nodes{...context}}}
  checkSuites(first:100){pageInfo{hasNextPage} nodes{status conclusion workflowRun{workflow{name}} checkRuns(first:1){totalCount}}}}}}}
fragment context on StatusCheckRollupContext{__typename
 ... on CheckRun{name status conclusion title completedAt checkSuite{app{slug}}}
 ... on StatusContext{context state description createdAt creator{login}}}'

# Prints the failure text of a response that counts as a failed poll, else nothing.
ERRORS='
if .errors then [.errors[]? | .message // tojson] | join("; ") | if . == "" then "GraphQL errors field" else . end
elif (.data.repository.pullRequest | type) != "object" then "response has no pull request"
elif .data.repository.object.statusCheckRollup.contexts.pageInfo.hasNextPage == true
then "more than 100 checks on the SHA; watch.sh reads only the first 100"
elif .data.repository.object.checkSuites.pageInfo.hasNextPage == true
then "more than 100 check suites on the SHA; watch.sh reads only the first 100"
else empty end'

# Reduces one GraphQL response to a verdict. Inputs: $sha, $bots (ids in order),
# $registry, $rerequested (bot id -> epoch seconds of this run's re-request, or of
# an unanswered one coderabbit.ts found), $posting (ids this run posts a re-request
# for on its own: --rerequest and --retry), $required (required check names, empty
# when none were found), $grace_over (whether SETTLE_GRACE has passed), and $cr
# (coderabbit.ts's answer, or owed "unknown" before watch.sh has read it).
# A history bot that owes no review settles, and its check run or status still
# counts as a pending check while a review runs.
REDUCE='
def epoch: sub("\\.[0-9]+"; "") | fromdateiso8601;
def fresh($since): $since == null or (. != null and epoch >= $since);
def author: .author.login // "" | sub("\\[bot\\]$"; "");
# A status passes on SUCCESS and waits on PENDING or EXPECTED; a check run waits until COMPLETED and passes on SUCCESS, NEUTRAL, or SKIPPED; anything else failed.
def kind:
  if (.state | type) == "string" then
    if .state == "SUCCESS" then "passed"
    elif .state == "PENDING" or .state == "EXPECTED" then "pending"
    else "failed" end
  elif .status != "COMPLETED" then "pending"
  elif .conclusion == "SUCCESS" or .conclusion == "NEUTRAL" or .conclusion == "SKIPPED" then "passed"
  else "failed" end;
# Phrases, never loose words, because review bodies discuss code.
def notice($skipped):
  if test("reached the [0-9]+-credit limit|trial (has )?(ended|expired)|upgrade (your|to a paid) plan"; "i") then "out-of-credits"
  elif test("rate limit(ed\\b| exceeded)"; "i") then "rate-limited"
  elif $skipped != null and test($skipped; "i") then "rerequest"
  else null end;
# Only the first line: a real notice opens with its phrase, and a summary below it may quote code.
def body_notice: (split("\n")[0] // "") | notice(null);

def bot_check($b):
  $b.check_run != null and .name == $b.check_run and (.checkSuite.app.slug // "") == $b.login;
def bot_status($b):
  $b.status != null and .context == $b.status.context and (.creator.login // "" | sub("\\[bot\\]$"; "")) == $b.login;

.data.repository as $repo
| $repo.pullRequest as $pr
| ($repo.object.committedDate // null) as $committed
# Only a GitHub Actions suite has a workflow run; other apps leave theirs QUEUED forever.
# A finished workflow fails through its check runs, or as itself when it failed before creating any.
| [$repo.object.checkSuites.nodes // [] | .[] | select(.workflowRun != null)] as $workflows
| [ ($repo.object.statusCheckRollup.contexts.nodes // [] | .[] | . + {kind: kind, label: (.name // .context)}),
    ($workflows[] | "workflow \(.workflowRun.workflow.name)" as $label
     | if .status != "COMPLETED" then {kind: "pending", label: $label}
       elif .checkRuns.totalCount == 0 and (.conclusion | IN("SUCCESS", "NEUTRAL", "SKIPPED") | not)
       then {kind: "failed", label: $label}
       else empty end)
  ] as $checks
| def since_pr($b): $b.history != true or (. != null and $pr.createdAt != null and epoch >= ($pr.createdAt | epoch));
  def bot($b; $since; $posts):
    ([$checks[] | select(bot_status($b))] | last) as $status
    | [$pr.reviews.nodes // [] | .[] | select(author == $b.login and .commit.oid == $sha)] as $reviews
    | [$pr.comments.nodes // [] | .[]
       | select(author == $b.login and $committed != null and (.updatedAt | epoch) >= ($committed | epoch))] as $comments
    # A bot with a status gives no notices in comments or reviews, since its walkthrough comments quote code.
    # A check run has no timestamp, so a skip counts only before this run posts its re-request.
    | [ ($status | select(. != null and (.createdAt | fresh($since)))
         | {kind: (.description // "" | notice($b.status.skipped)), text: .description}),
        ($reviews[], $comments[] | select($b.status == null and (.submittedAt // .updatedAt | fresh($since)))
         | {kind: (.body // "" | body_notice), text: .body}),
        ($checks[] | select($since == null and bot_check($b)
           and .status == "COMPLETED" and .conclusion == "SKIPPED")
         | {kind: "rerequest", text: "\(.name) check run skipped"}),
        ($checks[] | select(bot_check($b) and .status == "COMPLETED"
           and (.title // "" | notice($b.status.skipped)) != null and (.completedAt | fresh($since)))
         | {kind: (.title | notice($b.status.skipped)), text: .title}),
        ($cr.limit | select($b.history == true and . != null and (.at | fresh($since)))
         | {kind: "rate-limited", text: .text})
      | select(.kind != null) ] as $notices
    # A history bot settles only on a report from after the pull request opened, as reviewed() counts them.
    | ( ($status != null and $status.state == "SUCCESS"
         and ($status.description // "" | contains($b.status.settled)) and ($status.createdAt | since_pr($b)))
        or any($checks[]; bot_check($b) and .status == "COMPLETED"
           and .conclusion != "SKIPPED" and (.title // "" | notice($b.status.skipped)) == null
           and (.completedAt | since_pr($b)))
        or ($b.review_on_sha == true and any($reviews[]; .body // "" | body_notice == null))
      ) as $settled
    | (any($checks[]; bot_check($b) and .status != "COMPLETED") or $status.state == "PENDING") as $progress
    | ($status != null or ($reviews | length) > 0 or ($comments | length) > 0
       or any($checks[]; bot_check($b))
       or ($b.history == true and $cr.limit != null and ($cr.limit.at | fresh($since)))) as $seen
    | ([$notices[] | select(.kind == "out-of-credits")] | first) as $credits
    | ([$notices[] | select(.kind == "rate-limited")] | first) as $limited
    | ([$notices[] | select(.kind == "rerequest")] | first) as $rerequest
    # A rate limit this run will re-request on its own waits for that post instead of ending the run.
    | if $b.history == true and $cr.owed == "none" then {state: "settled"}
      elif $credits then {state: "out-of-credits", notice: $credits.text}
      elif $settled then {state: "settled"}
      elif $limited and $posts and $since == null then {state: "rerequest", notice: $limited.text}
      elif $limited then {state: "rate-limited", notice: $limited.text}
      elif $rerequest then {state: "rerequest", notice: $rerequest.text}
      else {state: "pending"} end
    | . + {seen: $seen, progress: $progress};
  # Each commit of the last 100 and the SHA on which the check run or status of a
  # history bot reported a completed review, as {commit, at}, so a review with no
  # review object still counts after a later push. Only a report at or after the
  # creation of the pull request counts, since a shared commit can carry a review
  # of another pull request, and with no creation time none counts.
  def reviewed($b):
    [ ($pr.commits.nodes // [] | .[].commit | {oid, contexts: (.statusCheckRollup.contexts.nodes // [])}),
      {oid: $sha, contexts: $checks} ]
    | map(.oid as $commit
      | [ (.contexts[] | select(bot_check($b) and .status == "COMPLETED"
            and .conclusion == "SUCCESS" and (.title // "" | notice($b.status.skipped)) == null) | .completedAt),
          (.contexts[] | select(bot_status($b) and .state == "SUCCESS"
            and (.description // "" | contains($b.status.settled))) | .createdAt) ]
      | map(select(. != null and since_pr($b)))
      | select(length > 0) | {commit: $commit, at: max_by(epoch)});
  # Each time the check run or status of a history bot reported a rate limit on the SHA, as {at}.
  def limited($b):
    [ ($checks[] | select(bot_check($b) and .status == "COMPLETED"
        and (.title // "" | notice($b.status.skipped)) == "rate-limited") | .completedAt),
      ($checks[] | select(bot_status($b) and (.description // "" | notice($b.status.skipped)) == "rate-limited") | .createdAt) ]
    | map(select(. != null) | {at: .});
  [$bots[] as $id | {id: $id} + bot($registry[$id]; $rerequested[$id] // null; $id | IN($posting[]))] as $botstates
| [$required[] | . as $name | select(any($checks[]; .label == $name) | not)] as $missing
| ($grace_over or ($required | length) > 0) as $may_settle
| {
    pr: (if $pr.state != "OPEN" then "closed" elif $pr.headRefOid != $sha then "moved" else "open" end),
    state: $pr.state,
    head: $pr.headRefOid,
    require_head_review: ($pr.body // "" | contains("<!-- coderabbit:require-head-review -->")),
    checks: {
      passed: ($checks | map(select(.kind == "passed")) | length),
      failed: ($checks | map(select(.kind == "failed")) | length),
      pending: ($checks | map(select(.kind == "pending")) | length),
      failed_names: [$checks[] | select(.kind == "failed") | .label],
      pending_names: [$checks[] | select(.kind == "pending") | .label]
    },
    may_settle: $may_settle,
    missing_required: $missing,
    base: ($pr.baseRef.target.oid // null),
    files: [$pr.files.nodes // [] | .[].path],
    files_truncated: ($pr.files.pageInfo.hasNextPage == true),
    commits_truncated: (($pr.commits.totalCount // 0) > 100),
    bots: ($botstates | map({(.id): .state}) | add // {}),
    reviewed: ($registry | with_entries(select(.value.history == true) | .value = reviewed(.value))),
    limited: ($registry | with_entries(select(.value.history == true) | .value = limited(.value))),
    seen: ($botstates | map({(.id): .seen}) | add // {}),
    progress: ($botstates | map({(.id): .progress}) | add // {}),
    notices: ($botstates | map(select(.notice != null) | {(.id): .notice}) | add // {})
  }
| .outcome = (
    if .pr != "open" then .pr
    # Unavailable only when a bot is rate-limited or out of credits, every
    # other bot is settled or itself unavailable, no check is pending, no
    # required check is missing, and the grace window allows settling.
    elif any(.bots[]; . == "out-of-credits" or . == "rate-limited")
      and all(.bots[]; . == "settled" or . == "out-of-credits" or . == "rate-limited")
      and .checks.pending == 0 and ($missing | length) == 0 and $may_settle then "unavailable"
    elif all(.bots[]; . == "settled") and .checks.pending == 0 and ($missing | length) == 0 and $may_settle
    then (if .checks.failed > 0 then "failed" else "passed" end)
    else "waiting" end)'

STATUS_LINE='"checks \(.checks.passed) passed \(.checks.failed) failed \(.checks.pending) pending"
  + (.bots | to_entries | map(" | \(.key) \(.value)") | join(""))'

STILL_PENDING='[
  (if .checks.pending > 0 then "checks \(.checks.pending_names | join(", "))"
   elif .checks.passed + .checks.failed == 0 then "no checks registered"
   else empty end),
  (if (.missing_required | length) > 0 then "required checks not reported: \(.missing_required | join(", "))" else empty end),
  (if .may_settle | not then "the \($grace)-second wait for late checks" else empty end),
  (.bots | to_entries[] | select(.value != "settled") | "\(.key) \(.value)")
] | join("; ")'

usage() {
  echo "usage: watch.sh <pr-number> <head-sha> --repo <owner/name> [--bot coderabbit|greptile]... [--rerequest coderabbit|greptile]... [--retry coderabbit|greptile]... [--retry-in <seconds>] [--silent-after <seconds>] [--deadline <seconds>] [--interval <seconds>] [--no-grace] [--require-clean-bots] [--coderabbit-fallback <fable> <astra>]" >&2
  echo "  --rerequest <bot> implies --bot <bot> and posts its re-request comment once, after a poll finds the pull request open on <head-sha> and the bot not settled" >&2
  echo "  --rerequest coderabbit exits 2 unless a Critical or Major it labeled has no later clean review" >&2
  echo "  --retry <bot> implies --bot <bot> and asks again, once, for a rate-limited review no sooner than --retry-in seconds after the start; for coderabbit it exits 2 unless a review is owed, and waits for its notice's retry time" >&2
  echo "  --no-grace skips the late-check settle grace window for a SHA already watched" >&2
  echo "  --coderabbit-fallback <fable> <astra> needs the PR marker in coderabbit.md and both model:high:sha:low:merge assessments. It implies --require-clean-bots" >&2
  echo "  --require-clean-bots exits 9 if CodeRabbit has a Critical or Major finding still open on <head-sha>: posted on it, or on it with an unresolved review thread, and 6 while it owes a review" >&2
  finish usage "$1"
}

add() { jq -c --arg b "$1" 'if any(.[]; . == $b) then . else . + [$b] end'; }

pr='' sha='' repo='' deadline=1800 interval=30 retry_in=0 silent_after=600 bots='[]' forced='[]' retry='[]' require_clean_bots=0
fallback=()
while [ $# -gt 0 ]; do
  case $1 in
    --coderabbit-fallback)
      [ $# -ge 3 ] || usage "$1 needs both assessments"
      fallback+=("$2" "$3")
      require_clean_bots=1
      shift 3
      ;;
    --no-grace)
      SETTLE_GRACE=0
      shift
      ;;
    --require-clean-bots)
      require_clean_bots=1
      shift
      ;;
    --repo | --bot | --rerequest | --retry | --retry-in | --silent-after | --deadline | --interval)
      [ $# -ge 2 ] || usage "$1 needs a value"
      case $1 in
        --repo) repo=$2 ;;
        --deadline) deadline=$2 ;;
        --interval) interval=$2 ;;
        --retry-in) retry_in=$2 ;;
        --silent-after) silent_after=$2 ;;
        --bot | --rerequest | --retry)
          jq -e --arg b "$2" 'has($b)' <<<"$BOTS" >/dev/null || usage "unknown bot $2"
          bots=$(add "$2" <<<"$bots")
          [ "$1" != --rerequest ] || forced=$(add "$2" <<<"$forced")
          [ "$1" != --retry ] || retry=$(add "$2" <<<"$retry")
          ;;
      esac
      shift 2
      ;;
    -*) usage "unknown option $1" ;;
    *)
      if [ -z "$pr" ]; then pr=$1; elif [ -z "$sha" ]; then sha=$1; else usage "unexpected argument $1"; fi
      shift
      ;;
  esac
done

[[ $pr =~ ^[1-9][0-9]*$ ]] || usage "pr-number must be a positive integer"
[[ $sha =~ ^[0-9a-f]{40}$ ]] || usage "head-sha must be a full 40-hex SHA"
if [ "${#fallback[@]}" -gt 0 ]; then
  [ "$bots" = '[]' ] || usage "--coderabbit-fallback cannot accompany --bot, --retry or --rerequest"
  if [ "${#fallback[@]}" != 2 ] || [ "${fallback[0]}" != "fable:high:$sha:low:merge" ] ||
    [ "${fallback[1]}" != "astra:high:$sha:low:merge" ]; then
    usage "need low-risk merge recommendations from Fable and Astra on $sha"
  fi
fi
[[ $repo =~ ^[^/[:space:]]+/[^/[:space:]]+$ ]] || usage "--repo <owner/name> is required"
[[ $deadline =~ ^[0-9]+$ ]] || usage "--deadline must be whole seconds"
[[ $interval =~ ^[0-9]+$ ]] || usage "--interval must be whole seconds"
[[ $retry_in =~ ^[0-9]+$ ]] || usage "--retry-in must be whole seconds"
[[ $silent_after =~ ^[0-9]+$ ]] || usage "--silent-after must be whole seconds"
[[ $SETTLE_GRACE =~ ^[0-9]+$ ]] || usage "WATCH_GRACE must be whole seconds"
[[ $CR_REFRESH =~ ^[0-9]+$ ]] || usage "WATCH_REFRESH must be whole seconds"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
errfile=$work/err

# GraphQL for the review threads of the pull request: whether each is resolved,
# and the databaseId of its first comment, which is the REST comment id of the
# finding. Replies are never the finding, so only the first comment is read.
THREADS_QUERY='query($owner: String!, $name: String!, $number: Int!, $endCursor: String) {
  repository(owner: $owner, name: $name) { pullRequest(number: $number) {
    reviewThreads(first: 100, after: $endCursor) {
      pageInfo { hasNextPage endCursor }
      nodes { isResolved comments(first: 1) { nodes { databaseId } } }
    }
  } }
}'

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CR_UNKNOWN='{"owed":"unknown","limit":null}'
# coderabbit.ts's answer for a pull request with no CodeRabbit review, comment,
# check, or `@coderabbitai` mention.
CR_UNTOUCHED='{"owed":"first","obligation":null,"limit":null,"requestedAt":null,"head":{"reviews":false,"overflow":false,"posted":false,"moved":[]}}'
cr=$CR_UNKNOWN cr_read='' cr_error='' verdict='' rerequested='{}'

member() { jq -e --arg b "$1" 'any(.[]; . == $b)' <<<"$2" >/dev/null; }

# Reads CodeRabbit's reviews, review comments, issue comments, and commits, every
# page, and sets $cr to coderabbit.ts's answer for <head-sha>, with the completed
# reviews the last poll saw in CodeRabbit's checks on <head-sha> and the pull
# request's last 100 commits, and the rate limits it saw in its checks on
# <head-sha>. Returns 1 with $cr_error set when a read or the decision fails, and
# leaves $cr as it was. An unanswered `@coderabbitai review` counts as this run's
# re-request, so no restart posts a second one. Only a read after a poll adopts a
# request, since a rate limit in a check answers one and only a poll reads checks.
coderabbit_history() {
  local path rc out at checks limits
  for path in "pulls/$pr/reviews" "pulls/$pr/comments" "issues/$pr/comments" "pulls/$pr/commits"; do
    rc=0
    gh api --paginate "repos/$repo/$path" >"$work/${path//\//-}" 2>"$errfile" || rc=$?
    if [ "$rc" != 0 ]; then
      cr_error="reading coderabbit findings failed: $(tr '\n' ' ' <"$errfile")"
      return 1
    fi
  done
  checks='[]' limits='[]'
  if [ -n "$verdict" ]; then
    checks=$(v -c '.reviewed.coderabbit // []' | tr -d '\r')
    limits=$(v -c '.limited.coderabbit // []' | tr -d '\r')
  fi
  rc=0
  # A pull request CodeRabbit never touched owes its first review and nothing
  # else, so that answer needs no node, which a repository may pin too old.
  # Every page must be a JSON array, so a malformed read still goes to node and fails.
  if [ "$checks $limits" = '[] []' ] &&
    jq -en --argjson registry "$BOTS" \
      --slurpfile reviews "$work/pulls-$pr-reviews" --slurpfile comments "$work/pulls-$pr-comments" \
      --slurpfile issues "$work/issues-$pr-comments" --slurpfile commits "$work/pulls-$pr-commits" \
      '[$reviews, $comments, $issues, $commits] | all(.[]; length > 0 and all(.[]; type == "array")) and
        ([.[0:3][][][]] | all(.[];
          (.user.login // "" | sub("\\[bot\\]$"; "")) != $registry.coderabbit.login and
          (.body // "" | ascii_downcase | contains("@coderabbitai") | not)))' >/dev/null 2>&1; then
    out=$CR_UNTOUCHED
  else
    out=$({ command -v node >/dev/null || { echo "node is not on PATH" >&2; exit 1; }
      jq -n --arg head "$sha" --argjson checks "$checks" --argjson limits "$limits" --argjson registry "$BOTS" \
        --slurpfile reviews "$work/pulls-$pr-reviews" --slurpfile comments "$work/pulls-$pr-comments" \
        --slurpfile issues "$work/issues-$pr-comments" --slurpfile commits "$work/pulls-$pr-commits" \
        '{head: $head, login: $registry.coderabbit.login, pattern: $registry.coderabbit.own_severity,
          reviews: ($reviews | add), comments: ($comments | add), issueComments: ($issues | add),
          commits: ($commits | add), checks: $checks, limitChecks: $limits}' |
        node "$here/coderabbit.ts"; } 2>"$errfile") || rc=$?
  fi
  if [ "$rc" != 0 ] || ! jq -e '.owed | IN("first", "fix", "none")' <<<"$out" >/dev/null 2>&1; then
    cr_error="cannot verify CodeRabbit review history: $(tr '\n' ' ' <"$errfile")"
    return 1
  fi
  cr=$(jq -c . <<<"$out" | tr -d '\r')
  cr_read=1
  at=$(jq -r '.requestedAt // empty' <<<"$cr" | tr -d '\r')
  if [ -n "$at" ] && [ -n "$verdict" ] && [ "$(jq 'has("coderabbit")' <<<"$rerequested")" = false ]; then
    rerequested=$(jq -c --argjson t "$(jq -rn --arg at "$at" '$at | fromdateiso8601')" '.coderabbit = $t' <<<"$rerequested")
  fi
}

cr_get() { jq -r "$@" <<<"$cr" | tr -d '\r'; }

# Checks CodeRabbit for a Critical or Major finding still open on <head-sha>
# across reviews, inline comments, and overflow issue comments, as coderabbit.ts
# sorts them, and exits 9 (bot-findings) on the first. A review body matches by
# commit_id, which GitHub does not move. An inline comment matches when the bot
# posted it on <head-sha> (original_commit_id), resolved or not, or when its
# commit_id is <head-sha> and its review thread is unresolved, since GitHub moves
# commit_id to the current head while the line still exists. Only a top-level
# comment (no in_reply_to_id) is a finding, and a finding with no thread in
# GraphQL's answer is a forge error, not a pass. Then it applies the review that
# CodeRabbit still owes, the marker, and the fallback pair.
check_clean_bots() {
  local out rc sha7=${sha:0:7} ids owed marker
  coderabbit_history || finish forge "$cr_error"
  if [ "$(cr_get '.head.reviews or .head.overflow or .head.posted')" = true ]; then
    finish bot-findings "coderabbit reported Critical or Major findings on $sha7"
  fi
  ids=$(cr_get -c '.head.moved')
  if [ "$ids" != '[]' ]; then
    rc=0
    out=$(gh api graphql --paginate -f query="$THREADS_QUERY" -f owner="${repo%%/*}" -f name="${repo#*/}" -F number="$pr" 2>"$errfile") || rc=$?
    [ "$rc" = 0 ] || finish forge "reading coderabbit review threads failed: $(tr '\n' ' ' <"$errfile")"
    rc=0
    jq -se --argjson ids "$ids" 'if length > 0 and all(.[]; (.data.repository.pullRequest.reviewThreads.nodes | type) == "array")
      then [.[].data.repository.pullRequest.reviewThreads.nodes[]] as $t
        | if all($ids[]; . as $id | any($t[]; .comments.nodes[0].databaseId == $id))
          then any($t[]; (.isResolved | not) and ((.comments.nodes[0].databaseId) as $d | $ids | index($d) != null))
          else error("no thread for a finding") end
      else error("no threads") end' \
      <<<"$out" >/dev/null 2>"$errfile" || rc=$?
    case $rc in
      0) finish bot-findings "coderabbit reported Critical or Major findings on $sha7" ;;
      1) ;;
      *) finish forge "reading coderabbit review threads failed: the answer has no threads, or none for a finding" ;;
    esac
  fi
  owed=$(cr_get .owed)
  marker=$(v .require_head_review)
  if [ "${#fallback[@]}" -gt 0 ]; then
    [ "$marker" = true ] || finish unavailable "record the CodeRabbit review requirement before using the fallback"
    [ "$owed" = first ] || finish unavailable "CodeRabbit already reviewed this pull request"
  elif [ "$owed" = fix ]; then
    finish unavailable "CodeRabbit review required on $sha: its Critical or Major on $(cr_get '.obligation.commit[0:7]') has no clean CodeRabbit review of a later commit"
  elif [ "$owed" = first ] && [ "$marker" = true ]; then
    finish unavailable "CodeRabbit review required on $sha"
  fi
}

# Succeeds when watch.sh may ask the bot for a review: always for a bot without
# own_severity, and for CodeRabbit only while coderabbit.ts says it owes one of
# the kinds in $2, since only its first review or its own Critical or Major label
# spends one (bots.md, Which pass waits on which bot). A failed read ends the run.
owes() {
  [ "$(jq -r --arg b "$1" '.[$b].history // false' <<<"$BOTS")" = true ] || return 0
  coderabbit_history || finish forge "$cr_error"
  [ "$(cr_get --argjson kinds "$2" '.owed | IN($kinds[])')" = true ]
}

# --rerequest asks for the review of a fix, and --retry for any review still owed.
# A Windows jq writes CRLF, and $(...) drops only the last CR, so each jq call
# that can print several lines drops them with tr.
for bot in $(jq -r '.[]' <<<"$forced" | tr -d '\r'); do
  owes "$bot" '["fix"]' ||
    finish usage "--rerequest $bot: no $bot finding on pull request $pr carries its own Critical or Major label without a later clean review"
done
for bot in $(jq -r '.[]' <<<"$retry" | tr -d '\r'); do
  owes "$bot" '["first", "fix"]' ||
    finish usage "--retry $bot: $bot reviewed pull request $pr, and no finding carries its own Critical or Major label without a later clean review"
done

# Prints the base branch's required check names as a JSON array, from its
# rulesets and its branch protection. A read that fails, such as protection
# that needs admin access, adds nothing, so the grace period applies instead.
required_checks() {
  local rules protection branch
  # Encoded, so a base such as release&ci or feat#x reads its own endpoint.
  branch=$(jq -rn --arg b "$1" '$b | @uri')
  rules=$(gh api "repos/$repo/rules/branches/$branch" 2>/dev/null |
    jq -c '[.[]? | select(.type == "required_status_checks") | .parameters.required_status_checks[]?.context]' 2>/dev/null) ||
    rules='[]'
  protection=$(gh api "repos/$repo/branches/$branch/protection/required_status_checks" 2>/dev/null |
    jq -c '[(.contexts // [])[], (.checks // [])[].context]' 2>/dev/null) || protection='[]'
  jq -cn --argjson a "${rules:-[]}" --argjson b "${protection:-[]}" '$a + $b | unique'
}

# Sets $verdict on success; sets $error and returns 1 on a failed poll.
poll() {
  local out rc=0
  grace_over=false
  [ $((SECONDS - start)) -lt "$SETTLE_GRACE" ] || grace_over=true
  out=$(gh api graphql -f query="$QUERY" -f owner="${repo%%/*}" -f repo="${repo#*/}" -F n="$pr" -f sha="$sha" 2>"$errfile") || rc=$?
  if [ "$rc" != 0 ]; then
    error=$(cat "$errfile")
    [ -n "$error" ] || error="gh exited $rc"
    return 1
  fi
  cat "$errfile" >&2
  [ -n "$out" ] || { error="gh returned no output"; return 1; }
  error=$(jq -r "$ERRORS" <<<"$out" 2>&1) || { error="unreadable response: $error"; return 1; }
  [ -z "$error" ] || return 1
  base_ref=$(jq -r '.data.repository.pullRequest.baseRefName // empty' <<<"$out")
  if [ -z "$required" ]; then
    if [ -n "$base_ref" ]; then required=$(required_checks "$base_ref"); else required='[]'; fi
  fi
  response=$out
  reduce
}

# Reduces the last poll's response again, as after coderabbit.ts answers anew.
reduce() {
  local reduced
  reduced=$(jq -c --arg sha "$sha" --argjson bots "$bots" --argjson registry "$BOTS" \
    --argjson rerequested "$rerequested" --argjson posting "$(jq -cn --argjson a "$forced" --argjson b "$retry" '$a + $b')" \
    --argjson required "$required" --argjson grace_over "$grace_over" --argjson cr "$cr" "$REDUCE" <<<"$response" 2>&1) ||
    { error="unreadable response: $reduced"; return 1; }
  verdict=$reduced
}

# Prints the bots of the verdict that ask for a re-request now.
wanted() {
  v -c --argjson forced "$forced" '.progress as $running | [.bots | to_entries[]
    | select(.key != "coderabbit" or ($running.coderabbit | not))
    | select(.value == "rerequest" or (.value == "pending" and (.key | IN($forced[])))) | .key]'
}

v() { jq -r "$@" <<<"$verdict"; }

# Posts the re-request comment of each bot in the JSON array $1 that this run
# has not re-requested yet. A failed post ends the run, because a post that may
# have landed must not be retried. A --retry bot posts only after --retry-in,
# and CodeRabbit only after its notice's retry time. Right before CodeRabbit's
# post, coderabbit.ts reads its history again: a review that is no longer owed
# (for --rerequest, a fix review), an unanswered request, a rate-limit notice
# for this head, or a later retry time posts nothing, and the next poll acts on
# it. Then the pull request is read again, since the comment names no commit:
# a moved head or a closed pull request ends the run before the post.
waiting_retry() { cr_get -e '.limit.retryAt // "" | . != "" and (fromdateiso8601 > now)' >/dev/null; }

rerequest() {
  local bot comment rc now
  for bot in $(jq -r '.[]' <<<"$1" | tr -d '\r'); do
    [ "$(jq --arg b "$bot" 'has($b)' <<<"$rerequested")" = false ] || continue
    if member "$bot" "$retry"; then
      [ $((SECONDS - start)) -ge "$retry_in" ] || continue
    fi
    if [ "$(jq -r --arg b "$bot" '.[$b].history // false' <<<"$BOTS")" = true ]; then
      waiting_retry && continue
      coderabbit_history || finish forge "$cr_error"
      reduce || finish forge "$error"
      [ "$(jq --arg b "$bot" 'has($b)' <<<"$rerequested")" = false ] || continue
      member "$bot" "$(wanted)" || continue
      if member "$bot" "$forced" && ! member "$bot" "$retry"; then [ "$(cr_get .owed)" = fix ] || continue; fi
      waiting_retry && continue
      rc=0
      now=$(gh pr view "$pr" --repo "$repo" --json state,headRefOid --jq '"\(.state) \(.headRefOid)"' 2>"$errfile") || rc=$?
      [ "$rc" = 0 ] || finish forge "reading the pull request before the re-request failed: $(tr '\n' ' ' <"$errfile")"
      now=${now%$'\r'}
      case $now in
        "OPEN $sha") ;;
        OPEN\ *) finish moved "head is ${now#OPEN }, not $sha" ;;
        *) finish closed "pull request is ${now%% *}, not OPEN" ;;
      esac
    fi
    rerequested=$(jq -c --arg b "$bot" --argjson t "$(date +%s)" '.[$b] = $t' <<<"$rerequested")
    comment=$(jq -r --arg b "$bot" '.[$b].rerequest' <<<"$BOTS")
    rc=0
    gh pr comment "$pr" --repo "$repo" --body "$comment" >&2 2>"$errfile" || rc=$?
    cat "$errfile" >&2
    [ "$rc" = 0 ] || finish forge "re-request for $bot failed: $(tr '\n' ' ' <"$errfile")"
  done
}

# Succeeds when a workflow file on stdin lists pull_request or pull_request_target
# as a trigger. It reads only the top-level `on:` block, in its scalar, list, and
# mapping forms, so the same words in a step, a name, or an expression such as
# github.event.pull_request do not count. Comments are ignored.
workflow_has_pr_trigger() {
  # The block is captured before grep reads it: grep -q exits on its first match,
  # and an awk still writing to it would die of SIGPIPE, which pipefail reports as
  # no trigger once the block is more than a pipe buffer long.
  local trigger_block
  trigger_block=$(awk '
    /^[[:space:]]*#/ { next }
    { sub(/[[:space:]]+#.*$/, "") }
    /^("on"|\047on\047|on|true):/ { in_on = 1; rest = $0; sub(/^[^:]*:/, "", rest); print rest; next }
    in_on && /^[^[:space:]-]/ { in_on = 0 }
    in_on { print }
  ')
  grep -qE '(^|[^[:alnum:]_])pull_request(_target)?([^[:alnum:]_]|$)' <<<"$trigger_block"
}

# Succeeds when a workflow file on the base branch has a pull_request or
# pull_request_target trigger, which is when a SHA with no checks is a wait and
# not a pass. A listing that fails for any reason but a 404, a listing jq cannot
# read, or a file that cannot be read counts as yes, since waiting is the safe
# answer, and each of the three prints why on stderr. The ref goes in as a parameter,
# so a branch name with & or # reads the right ref.
# Read once, on the first poll that needs it.
pr_ci_configured() {
  local out paths path file
  if [ -z "$pr_ci" ]; then
    pr_ci=no
    if out=$(gh api --method GET "repos/$repo/contents/.github/workflows" -f ref="$base_ref" 2>"$errfile"); then
      if paths=$(jq -r '(if type == "array" then .[] else empty end)
        | select(.type == "file" and (.name | test("\\.ya?ml$"))) | .path' <<<"$out" 2>"$errfile" | tr -d '\r'); then
        while IFS= read -r path; do
          [ -n "$path" ] || continue
          file=$(gh api --method GET -H 'Accept: application/vnd.github.raw' "repos/$repo/contents/$path" -f ref="$base_ref" 2>"$errfile") || {
            echo "could not read $path on $base_ref, so assuming it runs pull request CI: $(cat "$errfile")" >&2
            pr_ci=yes
            break
          }
          if workflow_has_pr_trigger <<<"$file"; then pr_ci=yes; break; fi
        done <<<"$paths"
      else
        echo "could not read the workflow listing of $base_ref, so assuming it runs pull request CI: $(cat "$errfile")" >&2
        pr_ci=yes
      fi
    elif ! grep -q 'HTTP 404' "$errfile"; then
      echo "could not list the workflows of $base_ref, so assuming it runs pull request CI: $(cat "$errfile")" >&2
      pr_ci=yes
    fi
  fi
  [ "$pr_ci" = yes ]
}

# Succeeds when the SHA has no check run or commit status at all and the base is
# known to run pull request CI: a required check is named, or a workflow on the
# base has a pull_request trigger.
no_checks_where_ci_is_expected() {
  [ "$(v '.checks.passed + .checks.failed + .checks.pending')" = 0 ] &&
    { [ "$required" != '[]' ] || pr_ci_configured; }
}

record_watch() {
  local state=${HOME:-}/.local/state log
  case ${XDG_STATE_HOME:-} in /*) state=$XDG_STATE_HOME ;; esac
  log=$state/full-send/watch.log
  { mkdir -p "$(dirname "$log")" && printf '%s %s\n' "$sha" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >>"$log"; } ||
    echo "could not record this watch in $log" >&2
}

failed_poll() {
  failures=$((failures + 1))
  echo "poll failed ($failures of $MAX_FAILED_POLLS): $error" >&2
}

# Prints "base moved: <old>..<new> touches <files>" and succeeds when the base
# branch moved since the first poll and its new commits touch a file this pull
# request changes. Every move counts when the pull request has over 100 files.
# A compare that lists 300 or more files counts as touching too, since GitHub caps the list there.
base_moved() {
  local now out rc=0 touched
  now=$(v '.base // ""')
  [ -n "$first_base" ] && [ -n "$now" ] && [ "$now" != "$first_base" ] || return 1
  if [ "$(v .files_truncated)" = true ]; then
    touched="this pull request's files (more than 100)"
  else
    out=$(gh api "repos/$repo/compare/$first_base...$now" 2>"$errfile") || rc=$?
    [ "$rc" = 0 ] || finish forge "comparing the moved base failed: $(tr '\n' ' ' <"$errfile")"
    touched=$(jq -r --argjson files "$(v -c .files)" '[.files[]?.filename | select(IN($files[]))] | join(", ")' <<<"$out")
    if [ -z "$touched" ] && [ "$(jq '.files | length' <<<"$out")" -ge 300 ]; then
      touched="this pull request's files (the base changed 300 or more files)"
    fi
  fi
  [ -n "$touched" ] || return 1
  echo "base moved: ${first_base:0:7}..${now:0:7} touches $touched"
}

# Prints "<bot> <reason>: <notice>" for every rate-limited or out-of-credits bot.
unavailable_bots() {
  v '. as $v | [.bots | to_entries[] | select(.value == "out-of-credits" or .value == "rate-limited") | .key]
    | map("\(.) \($v.bots[.]): \($v.notices[.] // "" | gsub("\\s+"; " ") | .[0:200])") | join("; ")'
}

# Prints the bots that never showed a status, check, review, or comment on the
# SHA, when nothing else is still pending. A rate-limited or out-of-credits bot
# is not still pending, and a settled bot, such as a CodeRabbit that owes no
# review, is not silent.
silent_bots() {
  v '. as $v | [.seen | to_entries[] | select(.value == false and $v.bots[.key] != "settled") | .key] as $silent
    | if ($silent | length) > 0 and .checks.pending == 0 and (.missing_required | length) == 0
         and all(.bots | to_entries[]; .value == "settled" or .value == "rate-limited" or .value == "out-of-credits" or (.key | IN($silent[])))
      then $silent | join(", ") else "" end'
}

# Names the silent bots. An unavailable bot beside them is named too.
silent_verdict() {
  local text extra
  text="$(silent_bots) silent: no status, check, review, or comment on $sha within ${1}s"
  extra=$(unavailable_bots)
  if [ -n "$extra" ]; then echo "$extra; $text"; else echo "$text"; fi
}

# Reads CodeRabbit's history when the poll first shows it unsettled, again when
# its notice changes, and every CR_REFRESH seconds while it is pending with no
# review running, so its owed review and rate-limit notice are current before
# watch.sh settles, finishes, or names a fallback candidate. A failed read here
# leaves the history as it was, which names no candidate and settles nothing.
refresh_coderabbit() {
  local key state
  member coderabbit "$bots" || return 0
  state=$(v .bots.coderabbit)
  [ "$state" != settled ] || return 0
  key="$state|$(v '.notices.coderabbit // ""')"
  if [ -n "$cr_read" ]; then
    if [ "$state" = pending ]; then
      [ "$(v .progress.coderabbit)" = false ] && [ $((SECONDS - cr_at)) -ge "$CR_REFRESH" ] || return 0
    else
      [ "$key" != "$cr_key" ] || return 0
    fi
  fi
  cr_key=$key cr_at=$SECONDS
  if coderabbit_history; then reduce || true; else echo "$cr_error" >&2; fi
}

# Prints the fallback candidate line for a first automatic review that a rate
# limit stopped, and the retry line when CodeRabbit's notice names its wait. A
# review CodeRabbit does not owe settles instead, so it never reaches here. It
# reads the history again first, since a review can land without changing the
# notice that refresh_coderabbit keys on. A failed read prints neither line,
# and a read that settles CodeRabbit returns 1, so the caller polls again. A
# pull request with over 100 commits names no candidate, since the poll reads
# CodeRabbit's checks on the last 100 only.
coderabbit_lines() {
  [ "$(v .bots.coderabbit)" = rate-limited ] || return 0
  if ! coderabbit_history; then
    echo "$cr_error" >&2
    return 0
  fi
  reduce || finish forge "$error"
  [ "$(v .bots.coderabbit)" = rate-limited ] || return 1
  if [ "$(cr_get .owed)" = first ] && [ "$(v .commits_truncated)" = false ] &&
    v -e 'all(.bots | del(.coderabbit)[]; . == "settled")' >/dev/null &&
    ! member coderabbit "$forced" && ! member coderabbit "$retry" &&
    [ "$(jq 'has("coderabbit")' <<<"$rerequested")" = false ]; then
    echo "coderabbit fallback candidate: $sha"
  fi
  coderabbit_retry
}

coderabbit_retry() {
  local since
  since=$(jq -r '.coderabbit // "null"' <<<"$rerequested")
  cr_get --argjson since "$since" --argjson now "$(date +%s)" --arg prefix "coderabbit-retry:$repo#$pr:${sha:0:7}" \
    'select(.limit.retryAt != null and .limit.at != null and ($since == null or (.limit.at | fromdateiso8601) >= $since))
     | "coderabbit retry: \(.limit.retryAt) in \([(.limit.retryAt | fromdateiso8601) - $now, 0] | max)s, id \($prefix):\(.limit.at | fromdateiso8601)"'
}

start=$SECONDS failures=0 shown='' error='' required='' first_base='' recorded=''
base_ref='' pr_ci='' no_checks='' outcome='' response='' grace_over=false cr_key='' cr_at=0
while :; do
  if poll; then
    failures=0
    [ -n "$first_base" ] || first_base=$(v '.base // ""')
    if [ -z "$recorded" ] && [ "$(v .pr)" = open ]; then
      record_watch
      recorded=1
    fi
    refresh_coderabbit
    line=$(v "$STATUS_LINE")
    [ "$line" = "$shown" ] || { echo "$line"; shown=$line; }
    outcome=$(v .outcome)
    # GitHub runs no pull_request workflow on a conflicting pull request, so
    # waiting for a check that cannot come is pointless, in the grace window, with
    # a required check missing, or with a bot still pending.
    if { [ "$outcome" = passed ] || [ "$outcome" = waiting ]; } && no_checks_where_ci_is_expected &&
      [ "$(gh pr view "$pr" --repo "$repo" --json mergeable --jq .mergeable 2>/dev/null || true)" = CONFLICTING ]; then
      finish base-moved "no checks registered: the pull request is CONFLICTING with $base_ref, so GitHub runs no pull_request workflow on it"
    fi
    case $outcome in
      moved) finish moved "head is $(v .head), not $sha" ;;
      closed) finish closed "pull request is $(v .state), not OPEN" ;;
      unavailable)
        if coderabbit_lines; then finish unavailable "$(unavailable_bots)"; fi
        ;;
      failed)
        base_moved || true
        finish failed "$(v '.checks.failed_names | join(", ")')"
        ;;
      passed)
        if no_checks_where_ci_is_expected; then
          [ -n "$no_checks" ] || echo "no checks registered yet: $base_ref has a pull request workflow, so waiting for one on $sha"
          no_checks=1
        else
          if base_moved; then finish base-moved "$(v '"\(.checks.passed) checks passed"')"; fi
          [ "$require_clean_bots" = 0 ] || check_clean_bots
          finish passed "$(v '"\(.checks.passed) checks passed"')"
        fi
        ;;
      waiting) rerequest "$(wanted)" ;;
    esac
  else
    failed_poll
  fi
  [ "$failures" -lt "$MAX_FAILED_POLLS" ] || finish forge "${error//$'\n'/ }"
  if [ -n "$verdict" ] && [ $((SECONDS - start)) -ge "$silent_after" ] && [ -n "$(silent_bots)" ] && coderabbit_lines; then
    finish unavailable "$(silent_verdict "$silent_after")"
  fi
  if [ $((SECONDS - start)) -ge "$deadline" ]; then
    if [ -n "$verdict" ] && [ -n "$(silent_bots)" ] && coderabbit_lines; then
      finish unavailable "$(silent_verdict "$deadline")"
    fi
    if [ -n "$verdict" ]; then
      # CodeRabbit can edit its summary to a later reset with no new notice text,
      # so the retry line reads the history again, and a failed read prints none.
      if member coderabbit "$retry" && coderabbit_history && reduce &&
        member coderabbit "$(wanted)" && waiting_retry; then
        coderabbit_retry
      fi
      finish deadline "still pending: $(v --argjson grace "$SETTLE_GRACE" "$STILL_PENDING")"
    fi
    finish deadline "no poll succeeded"
  fi
  sleep "$interval"
done
