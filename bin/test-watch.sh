#!/usr/bin/env bash
# test-watch.sh - run skills/babysit/watch.sh against a fake gh that replays
# fixture responses in order, one per poll with the last one repeating, and
# logs every call. A poll's fixture is N.json, or N.err to fail with that
# stderr text, and comment.err makes every `gh pr comment` fail the same way.
# `gh api --paginate` of a pull request's review comments, reviews, issue
# comments, or commits prints pr-comments.json, pr-reviews.json,
# pr-issue-comments.json, or pr-commits.json, else an empty list, or N.<that
# name> after the Nth poll when it exists, or readK.<that name> on the Kth read
# of that list, which wins over both, and pr-comments.err makes it fail with
# that stderr text.
# `gh api` of the base's rulesets prints rules.json, else an empty list; of its
# branch protection prints protection.json, else fails with HTTP 404; and of a
# compare prints compare.json, else no files.
# `gh pr view` of the state and head prints pr-view.txt, else "<state> <head>"
# from the last poll's fixture; any other `gh pr view` prints the first line of
# mergeable.txt, else nothing. `gh api` of
# the base's workflow folder prints the files in the workflows/ fixture folder as
# a contents listing, or fails with HTTP 404 when there is no such folder, or
# with the text of workflows.err, or prints the text of workflows.bad as the
# listing, and of one workflow file prints that file, or fails with the text of
# workflow-read.err.
# `gh api graphql` of a pull request's review threads prints threads.json, else
# one page with no threads, and threads.err makes it fail with that stderr text.
# Each case checks the exit code and, where it matters, stdout or the gh call log.
# WATCH_GRACE is 0 unless a case sets it, so a case settles on its first poll.
# A poll-delay file holds the seconds every `gh api graphql` call sleeps first.
# The last cases give watch.sh a jq that writes CRLF, as a Windows jq does.
set -euo pipefail
export WATCH_GRACE=0

WATCH="$(cd "$(dirname "$0")/.." && pwd)/skills/babysit/watch.sh"
SHA=1111111111111111111111111111111111111111
OLD=2222222222222222222222222222222222222222
BASE_A=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
BASE_B=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
# shellcheck disable=SC2016 # the backticks are part of Greptile's notice text.
CREDIT='`crodris` has reached the 50-credit limit for trial accounts. Upgrade to keep reviewing.'
failures=0
tmp=$(mktemp -d)
cleanup() { rm -rf "$tmp"; }
trap cleanup EXIT
export XDG_STATE_HOME="$tmp/state"

mkdir "$tmp/bin"
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$FIXTURES/gh.log"
if [ "$1 $2" = "pr comment" ] && [ -e "$FIXTURES/comment.err" ]; then cat "$FIXTURES/comment.err" >&2; exit 1; fi
if [ "$1 $2" = "api --paginate" ]; then
  if [ -e "$FIXTURES/pr-comments.err" ]; then cat "$FIXTURES/pr-comments.err" >&2; exit 1; fi
  case $3 in */issues/*/comments) f=pr-issue-comments.json ;; */comments) f=pr-comments.json ;; */reviews) f=pr-reviews.json ;; */commits) f=pr-commits.json ;; *) f=none ;; esac
  n=$(cat "$FIXTURES/polls" 2>/dev/null || echo 0)
  r=$(( $(cat "$FIXTURES/reads.$f" 2>/dev/null || echo 0) + 1 ))
  echo "$r" > "$FIXTURES/reads.$f"
  if [ -e "$FIXTURES/read$r.$f" ]; then f=read$r.$f; elif [ -e "$FIXTURES/$n.$f" ]; then f=$n.$f; fi
  if [ -e "$FIXTURES/$f" ]; then cat "$FIXTURES/$f"; else echo '[]'; fi
  exit 0
fi
if [ "$1 $2" = "pr view" ]; then
  case "$*" in *headRefOid*)
    if [ -e "$FIXTURES/pr-view.txt" ]; then cat "$FIXTURES/pr-view.txt"; exit 0; fi
    n=$(cat "$FIXTURES/polls" 2>/dev/null || echo 1)
    while [ "$n" -gt 1 ] && [ ! -e "$FIXTURES/$n.json" ]; do n=$((n - 1)); done
    jq -r '.data.repository.pullRequest | "\(.state) \(.headRefOid)"' "$FIXTURES/$n.json"
    exit 0 ;;
  esac
  if [ -e "$FIXTURES/mergeable.txt" ]; then cat "$FIXTURES/mergeable.txt"; fi
  exit 0
fi
if [ "$1" = api ]; then
  endpoint=
  for arg in "$@"; do case $arg in repos/*) endpoint=$arg; break ;; esac; done
  case $endpoint in
    repos/*/contents/.github/workflows)
      if [ -e "$FIXTURES/workflows.err" ]; then cat "$FIXTURES/workflows.err" >&2; exit 1; fi
      if [ -e "$FIXTURES/workflows.bad" ]; then cat "$FIXTURES/workflows.bad"; exit 0; fi
      [ -d "$FIXTURES/workflows" ] || { echo "HTTP 404: Not Found" >&2; exit 1; }
      # shellcheck disable=SC2046 # the fixture file names have no spaces.
      jq -n --args '[$ARGS.positional[] | {type: "file", name: ., path: (".github/workflows/" + .)}]' \
        $(ls "$FIXTURES/workflows"); exit 0 ;;
    repos/*/contents/.github/workflows/*)
      if [ -e "$FIXTURES/workflow-read.err" ]; then cat "$FIXTURES/workflow-read.err" >&2; exit 1; fi
      cat "$FIXTURES/workflows/${endpoint##*/}"; exit 0 ;;
    repos/*/rules/branches/*) if [ -e "$FIXTURES/rules.json" ]; then cat "$FIXTURES/rules.json"; else echo '[]'; fi; exit 0 ;;
    repos/*/protection/required_status_checks)
      if [ -e "$FIXTURES/protection.json" ]; then cat "$FIXTURES/protection.json"; exit 0; fi
      echo "HTTP 404: Branch not protected" >&2; exit 1 ;;
    repos/*/compare/*) if [ -e "$FIXTURES/compare.json" ]; then cat "$FIXTURES/compare.json"; else echo '{"files": []}'; fi; exit 0 ;;
  esac
fi
[ "$1 $2" = "api graphql" ] || exit 0
case "$*" in *reviewThreads*)
  if [ -e "$FIXTURES/threads.err" ]; then cat "$FIXTURES/threads.err" >&2; exit 1; fi
  if [ -e "$FIXTURES/threads.json" ]; then cat "$FIXTURES/threads.json"; else
    echo '{"data":{"repository":{"pullRequest":{"reviewThreads":{"nodes":[]}}}}}'; fi
  exit 0 ;;
esac
[ ! -e "$FIXTURES/poll-delay" ] || sleep "$(cat "$FIXTURES/poll-delay")"
n=$(( $(cat "$FIXTURES/polls" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$FIXTURES/polls"
while [ "$n" -gt 1 ] && [ ! -e "$FIXTURES/$n.json" ] && [ ! -e "$FIXTURES/$n.err" ]; do n=$((n - 1)); done
if [ -e "$FIXTURES/$n.err" ]; then cat "$FIXTURES/$n.err" >&2; exit 1; fi
cat "$FIXTURES/$n.json"
STUB
chmod +x "$tmp/bin/gh"
PATH="$tmp/bin:$PATH"

check_run() {
  local app=${6:-}
  if [ -z "$app" ]; then
    case $1 in CodeRabbit) app=coderabbitai ;; "Greptile Review") app=greptile-apps ;; *) app=github-actions ;; esac
  fi
  jq -cn --arg n "$1" --arg s "$2" --arg c "${3:-}" --arg title "${4:-}" --arg at "${5:-2020-01-01T00:05:00Z}" --arg app "$app" \
    '{__typename: "CheckRun", name: $n, status: $s, conclusion: (if $c == "" then null else $c end),
      title: (if $title == "" then null else $title end), completedAt: $at,
      checkSuite: (if $app == "none" then null else {app: {slug: $app}} end)}'
}
status() {
  local creator=${5:-}
  if [ -z "$creator" ]; then
    case $1 in CodeRabbit) creator=coderabbitai ;; *) creator=ci ;; esac
  fi
  jq -cn --arg c "$1" --arg s "$2" --arg d "$3" --arg t "${4:-2020-01-01T00:05:00Z}" --arg creator "$creator" \
    '{__typename: "StatusContext", context: $c, state: $s, description: $d, createdAt: $t,
      creator: (if $creator == "none" then null else {login: $creator} end)}'
}
# pr_commits <sha>@<date>...: pull request commits in order, oldest to newest.
pr_commits() {
  printf '%s\n' "$@" | jq -Rn '[inputs | split("@") | {sha: .[0], commit: {committer: {date: .[1]}}}]' > "$dir/pr-commits.json"
}
review() { jq -cn --arg l "$1" --arg o "$2" --arg b "$3" \
  '{author: {login: $l}, commit: {oid: $o}, submittedAt: "2020-01-01T00:05:00Z", body: $b}'; }
# suite <slug> <status> [workflow-name] [conclusion] [check-run-count]
# A COMPLETED suite defaults to SUCCESS with 1 check run.
suite() { jq -cn --arg a "$1" --arg s "$2" --arg w "${3:-}" --arg c "${4:-}" --arg r "${5:-}" \
  '{status: $s, app: {slug: $a}, workflowRun: (if $w == "" then null else {workflow: {name: $w}} end),
    conclusion: (if $c != "" then $c elif $s == "COMPLETED" then "SUCCESS" else null end),
    checkRuns: {totalCount: (if $r != "" then ($r | tonumber) elif $s == "COMPLETED" then 1 else 0 end)}}'; }

# response <state> <headRefOid> [reviews] <check>...
# The check suites come from $SUITES, by default one completed CI workflow.
# The base branch main is at $BASE, by default BASE_A, and the pull request
# changes the paths in the JSON array $FILES, by default none. It was created at
# $PR_CREATED, by default before every check time the cases use.
response() {
  local state=$1 head=$2 reviews=$3 ci_done='[{"status":"COMPLETED","conclusion":"SUCCESS","app":{"slug":"github-actions"},"workflowRun":{"workflow":{"name":"CI"}},"checkRuns":{"totalCount":1}}]'
  shift 3
  printf '%s\n' "$@" | jq -s --arg state "$state" --arg head "$head" --argjson reviews "$reviews" \
    --argjson suites "${SUITES:-$ci_done}" --arg name "${BASE_NAME:-main}" --arg base "${BASE:-$BASE_A}" --argjson files "${FILES:-[]}" \
    --arg created "${PR_CREATED:-2020-01-01T00:00:00Z}" '{data: {repository: {
    pullRequest: {state: $state, createdAt: $created, body: "", headRefOid: $head, baseRefName: $name, baseRef: {target: {oid: $base}},
      files: {pageInfo: {hasNextPage: false}, nodes: [$files[] | {path: .}]},
      reviews: {nodes: $reviews}, comments: {nodes: []}},
    object: {committedDate: "2020-01-01T00:00:00Z",
      statusCheckRollup: (if . == [] then null else {contexts: {nodes: .}} end),
      checkSuites: {nodes: $suites}}}}}'
}

case_dir() { dir=$(mktemp -d "$tmp/case.XXXX"); }

# finding <file> <login> <label line>: one comment or review by <login> whose body opens with <label line>.
finding() { jq -n --arg l "$2" --arg b "$3" '[{user: {login: $l}, body: ($b + "\n\n**Fix the thing.**")}]' > "$dir/$1"; }
# cr_review <file> <commit> <time> <state> <body>: append one CodeRabbit review page.
cr_review() { jq -n --arg c "$2" --arg at "$3" --arg st "$4" --arg b "$5" \
  '[{user: {login: "coderabbitai[bot]"}, commit_id: $c, submitted_at: $at, state: $st, body: $b}]' >> "$dir/$1"; }
CR_CRIT='**<picture><img src="x.svg" alt=""></picture> Critical** · **Security**'
CR_MAJOR='**<picture><img src="x.svg" alt=""></picture> Major** · **Functional Correctness**'
CR_MINOR='**<picture><img src="x.svg" alt=""></picture> Minor** · **Functional Correctness**'

# A case still running after this many seconds is killed and gets exit 124, so
# a case whose verdict never comes, or a broken deadline, fails the suite
# instead of hanging CI.
CASE_TIMEOUT=30
# run gives every case this --deadline unless the case passes its own, so the
# verdict a case waits for, never the wall clock, ends it.
# Only the cases that test the deadline itself pass a short one.
NO_DEADLINE=86400

run() {
  local pid watchdog
  got=0
  FIXTURES=$dir "$WATCH" --deadline "$NO_DEADLINE" "$@" > "$dir/out" 2> "$dir/err" &
  pid=$!
  # The trap kills the sleep too, so a finished case leaves no stray process.
  # A watchdog killed before it has set that trap runs the EXIT trap it inherited,
  # which deletes $tmp mid-run, so the script holds none while it forks.
  # Only the main shell takes it back: a case that calls run in a subshell must not.
  trap - EXIT
  (
    trap 'kill "${timer:-}" 2>/dev/null; exit 0' TERM
    sleep "$CASE_TIMEOUT" &
    timer=$!
    wait "$timer"
    kill "$pid" 2>/dev/null && touch "$dir/timed-out"
  ) &
  watchdog=$!
  if [ "$BASH_SUBSHELL" = 0 ]; then trap cleanup EXIT; fi
  wait "$pid" || got=$?
  kill "$watchdog" 2>/dev/null || true
  wait "$watchdog" 2>/dev/null || true
  [ ! -e "$dir/timed-out" ] || got=124
  touch "$dir/gh.log"
}

expect_exit() {
  if [ "$got" = "$2" ]; then echo "ok: $1"; else
    echo "FAIL: $1 (exit $got, want $2)"; sed 's/^/  | /' "$dir/out" "$dir/err"; failures=$((failures + 1)); fi
}

expect_in() {
  if grep -qF -- "$3" "$dir/$2"; then echo "ok: $1"; else
    echo "FAIL: $1 ($2 lacks '$3')"; sed 's/^/  | /' "$dir/$2"; failures=$((failures + 1)); fi
}

expect_count() {
  local n
  n=$(grep -cF -- "$3" "$dir/$2" || true)
  if [ "$n" = "$4" ]; then echo "ok: $1"; else echo "FAIL: $1 ($n lines with '$3' in $2, want $4)"; failures=$((failures + 1)); fi
}

BUILD=$(check_run build COMPLETED SUCCESS)
CR_DONE=$(status CodeRabbit SUCCESS "Review completed")

case_dir
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "checks passed and CodeRabbit review completed exits 0" 0
expect_in "status line names every check state and bot" out "checks 2 passed 0 failed 0 pending | coderabbit settled"

case_dir
response OPEN $SHA '[]' "$BUILD" "$(check_run lint COMPLETED FAILURE)" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a failed check run exits 1" 1
expect_in "the failed check's name is printed" out "verdict: failed: lint"

case_dir
response OPEN $OLD '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a moved head exits 3" 3
expect_in "the moved head is printed" out "head is $OLD"

case_dir
response MERGED $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a merged pull request exits 7" 7
expect_in "the merged state is printed" out "pull request is MERGED"

case_dir
response CLOSED $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a closed pull request exits 7" 7
expect_in "the closed state is printed" out "pull request is CLOSED"

case_dir
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED SUCCESS)" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a completed CodeRabbit check run settles with no status" 0

case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MAJOR"
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED SKIPPED)" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED SUCCESS)" > "$dir/2.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "a skipped CodeRabbit check run is re-requested, then a success settles" 0
expect_count "a skipped CodeRabbit check run posts one re-request" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1

case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MINOR"
cr_review pr-reviews.json "$OLD" 2020-01-01T00:02:00Z COMMENTED "Actionable comments posted: 1"
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED SKIPPED)" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a skipped CodeRabbit check run settles when CodeRabbit owes no review" 0
expect_count "a skipped review that is not owed posts nothing" gh.log "pr comment" 0

case_dir
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit IN_PROGRESS)" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0 --deadline 1
expect_exit "an in-progress CodeRabbit check run does not settle" 4

case_dir
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a rate-limited CodeRabbit check run exits 6" 6
expect_in "a rate-limited check run names the bot, the reason, and the notice" out "verdict: unavailable: coderabbit rate-limited: Review rate limited"
expect_in "a first automatic rate limit identifies the candidate head" out "coderabbit fallback candidate: $SHA"
expect_count "a rate-limited check run under --bot posts nothing" gh.log "pr comment" 0

case_dir
cr_review pr-reviews.json "$OLD" 2020-01-01T00:02:00Z COMMENTED "$CR_MINOR"
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a rate limit on a review CodeRabbit does not owe settles" 0
expect_count "an earlier CodeRabbit review, from any run, rules out the candidate" out "coderabbit fallback candidate" 0
echo "HTTP 502" > "$dir/pr-comments.err"
rm "$dir/pr-reviews.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a rate limit with unreadable review history exits 6" 6
expect_count "unreadable review history rules out the candidate" out "coderabbit fallback candidate" 0

marked_pr() {
  response OPEN "$1" '[]' "$BUILD" | jq '.data.repository.pullRequest.body = "<!-- coderabbit:require-head-review -->"'
}
case_dir
marked_pr "$SHA" > "$dir/1.json"
fable="fable:high:$SHA:low:merge"
astra="astra:high:$SHA:low:merge"
fallback() { run 7 $SHA --repo o/r --no-grace --coderabbit-fallback "$@"; }
fallback "$fable" "$astra"
expect_exit "two low-risk recommendations on this head pass the final check" 0
expect_count "the fallback spends no CodeRabbit review" gh.log "pr comment" 0
fallback "$fable" "$fable"
expect_exit "the same reviewer cannot fill both seats" 2
fallback "fable:high:$SHA:medium:wait" "$astra"
expect_exit "Fable can veto the fallback" 2
fallback "fable:medium:$SHA:low:merge" "$astra"
expect_exit "an assessment below high effort does not qualify" 2
fallback "$fable" "astra:high:$SHA:low:wait"
expect_exit "low risk without a merge recommendation does not qualify" 2
fallback "fable:high:$OLD:low:merge" "$astra"
expect_exit "an assessment expires after a push" 2
fallback "$fable"
expect_exit "a missing reviewer blocks the fallback" 2
fallback "$fable" "$astra" --coderabbit-fallback "$fable" "$astra"
expect_exit "extra assessments do not override the original pair" 2
fallback "$fable" "$astra" --retry coderabbit --deadline 0
expect_exit "a CodeRabbit re-review cannot use the fallback" 2
expect_count "a rejected fallback posts nothing" gh.log "pr comment" 0
printf '%s\n' '[{"user":{"login":"someone"}}]' '[{"user":{"login":"coderabbitai[bot]"},"state":"COMMENTED","body":"Actionable comments posted: 0"}]' > "$dir/pr-reviews.json"
fallback "$fable" "$astra"
expect_exit "a prior CodeRabbit review rules out the first-review fallback" 6
echo 'null' > "$dir/pr-reviews.json"
fallback "$fable" "$astra"
expect_exit "unreadable review history cannot qualify" 5

case_dir
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
fallback "$fable" "$astra"
expect_exit "the fallback cannot start without a persistent review requirement" 6
expect_in "a missing marker needs a ledger update" out "record the CodeRabbit review requirement"
run 7 "$SHA" --repo o/r --require-clean-bots
expect_exit "ordinary pull requests still use the normal merge gate" 0

case_dir
marked_pr "$SHA" > "$dir/1.json"
run 7 "$SHA" --repo o/r --require-clean-bots
expect_exit "a marked pull request cannot omit both assessments" 6
expect_in "the missing review names the unreviewed head" out "CodeRabbit review required on $SHA"

case_dir
marked_pr "$SHA" > "$dir/1.json"
jq -n --arg old "$OLD" '[{user:{login:"coderabbitai[bot]"},commit_id:$old,state:"COMMENTED",body:"Minor",submitted_at:"2020-01-01T00:02:00Z"}]' > "$dir/pr-reviews.json"
fallback "$fable" "$astra"
expect_exit "a late review of an earlier commit requires triage" 6
expect_in "a late review is reported for triage" out "CodeRabbit already reviewed this pull request"
fixed=3333333333333333333333333333333333333333
marked_pr "$fixed" > "$dir/1.json"
run 7 "$fixed" --repo o/r --require-clean-bots
expect_exit "after a late Minor-only review, the marker no longer requires CodeRabbit" 0

case_dir
marked_pr "$SHA" > "$dir/1.json"
jq -n --arg old "$OLD" --arg b "$CR_MAJOR" '[{user:{login:"coderabbitai[bot]"},commit_id:$old,state:"COMMENTED",body:$b,submitted_at:"2020-01-01T00:02:00Z"}]' > "$dir/pr-reviews.json"
fixed=3333333333333333333333333333333333333333
marked_pr "$fixed" > "$dir/1.json"
run 7 "$fixed" --repo o/r --require-clean-bots
expect_exit "a fix after a late Major still needs review with no fallback flag" 6
expect_in "the missing review names the fix and the finding" out "CodeRabbit review required on $fixed: its Critical or Major on ${OLD:0:7}"
jq -n --arg s "$fixed" '[{user:{login:"someone"},commit_id:$s,state:"APPROVED",submitted_at:"2020-01-01T00:03:00Z"},{user:{login:"coderabbitai"},commit_id:$s,state:"DISMISSED",submitted_at:"2020-01-01T00:03:00Z"}]' >> "$dir/pr-reviews.json"
run 7 "$fixed" --repo o/r --require-clean-bots
expect_exit "a human or dismissed review cannot cover the fix" 6
jq -n --arg s "$fixed" '[{user:{login:"coderabbitai[bot]"},commit_id:$s,state:"COMMENTED",submitted_at:"2020-01-01T00:01:00Z",body:"Actionable comments posted: 0"}]' > "$dir/early.json"
cat "$dir/early.json" >> "$dir/pr-reviews.json"
run 7 "$fixed" --repo o/r --require-clean-bots
expect_exit "a clean CodeRabbit review from before the Major does not cover it" 6
jq -n --arg s "$fixed" '[{user:{login:"coderabbitai[bot]"},commit_id:$s,state:"COMMENTED",submitted_at:"2020-01-01T00:04:00Z",body:"Actionable comments posted: 0"}]' >> "$dir/pr-reviews.json"
run 7 "$fixed" --repo o/r --require-clean-bots
expect_exit "a later clean CodeRabbit review of the fix on a later page covers it" 0
run 7 "$fixed" --repo o/r --coderabbit-fallback "fable:high:$fixed:low:merge" "astra:high:$fixed:low:merge"
expect_exit "a review on the fix must be triaged before the final check" 6

case_dir
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review rate limited")" > "$dir/1.json"
jq -n --arg s "$SHA" --arg b "$CR_MAJOR" '[{user:{login:"coderabbitai"},original_commit_id:$s,body:$b}]' > "$dir/pr-comments.json"
fallback "$fable" "$astra"
expect_exit "a late CodeRabbit Major still blocks two low-risk recommendations" 9

# CodeRabbit owes one review per pull request, and another only after a Critical
# or Major it labeled, until a clean review of a later commit covers the fix.
MID=4444444444444444444444444444444444444444
# cr_inline <commit> <time> <body>: CodeRabbit's inline comment posted on <commit>.
cr_inline() { jq -n --arg c "$1" --arg at "$2" --arg b "$3" \
  '[{id: 201, user: {login: "coderabbitai[bot]"}, commit_id: $c, original_commit_id: $c, created_at: $at, body: $b}]' > "$dir/pr-comments.json"; }
# summary_clean <commit> <author>: CodeRabbit's summary after a review of <commit> with nothing actionable.
summary_clean() { jq -n --arg c "$1" --arg l "${2:-coderabbitai[bot]}" '{user: {login: $l}, created_at: "2020-01-01T00:00:30Z", updated_at: "2020-01-01T00:08:00Z",
  body: ("<!-- This is an auto-generated comment: summarize by coderabbit.ai -->\n<!-- recent_review_status_start -->\n\nNo actionable comments were generated in the recent review.\n\n<!-- recent_review_status_end -->\n<!-- final_review_risk_coverage:{\"sourceCommitId\":\"" + $c + "\",\"coveredCommitId\":\"" + $c + "\",\"kind\":\"reviewed\"} -->")}'; }
# summary_limit <head> [updated_at] [author] [prefix]: CodeRabbit's summary as it reads
# after a rate limit stopped a review of <head>, as on crodris/skills PR 129.
summary_limit() { jq -n --arg h "$1" --arg at "${2:-2020-01-01T00:06:00Z}" --arg l "${3:-coderabbitai[bot]}" --arg q "${4:-}" '{user: {login: $l}, created_at: "2020-01-01T00:00:30Z", updated_at: $at,
  body: (["<!-- coderabbit-ai-generated:v1 -->", "", "<!-- This is an auto-generated comment: summarize by coderabbit.ai -->",
    "<!-- This is an auto-generated comment: rate limited by coderabbit.ai -->", "", "> [!WARNING]", "> ## Review limit reached", "> ",
    "> - [ ] <!-- {\"checkboxId\":\"83ef12ed\",\"headCommitId\":\"" + $h + "\"} --> **Run on-demand review**", "> ",
    "> <sub>This review includes 15 billable files and costs up to $3.75.</sub>", "> ",
    "> **Or wait 36 minutes for your next included review.**", "",
    "<!-- end of auto-generated comment: rate limited by coderabbit.ai -->"] | map($q + .) | join("\n"))}'; }
request() { jq -n --arg at "$1" '{user: {login: "crodris"}, created_at: $at, updated_at: $at, body: "@coderabbitai review"}'; }
SKIPPED_CR=$(check_run CodeRabbit COMPLETED SKIPPED)
LIMITED_CR=$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")

case_dir
cr_review pr-reviews.json "$OLD" 2020-01-01T00:02:00Z COMMENTED "$CR_MINOR"
response OPEN $SHA '[]' "$BUILD" "$LIMITED_CR" > "$dir/1.json"
run 7 $SHA --repo o/r --retry coderabbit --interval 0
expect_exit "--retry refuses a review CodeRabbit does not owe after a Minor-only review" 2
expect_count "a refused --retry posts nothing" gh.log "pr comment" 0
expect_count "a refused --retry never polls" gh.log "api graphql" 0

case_dir
pr_commits "$OLD@2020-01-01T00:00:30Z" "$MID@2020-01-01T00:02:30Z" "$SHA@2020-01-01T00:04:00Z"
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
cr_review pr-reviews.json "$MID" 2020-01-01T00:03:00Z APPROVED "LGTM"
response OPEN $SHA '[]' "$BUILD" "$SKIPPED_CR" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a skipped head settles after a clean review of a later commit covered an old Major" 0
expect_count "an old Major covered by a clean review spends no re-request" gh.log "pr comment" 0
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "--rerequest refuses an old Major that a later clean review covered" 2

case_dir
marked_pr "$SHA" | jq --argjson cr "$(check_run CodeRabbit COMPLETED SUCCESS Finished 2020-01-01T00:07:00Z)" \
  '.data.repository.object.statusCheckRollup = {contexts: {nodes: [$cr]}}' > "$dir/1.json"
run 7 "$SHA" --repo o/r --require-clean-bots
expect_exit "a marked pull request passes on a completed CodeRabbit check of the head with no review object" 0
summary_clean "$OLD" | jq -s . > "$dir/pr-issue-comments.json"
marked_pr "$SHA" > "$dir/1.json"
run 7 "$SHA" --repo o/r --require-clean-bots
expect_exit "a summary that covers an earlier commit with nothing actionable counts as CodeRabbit's review" 0
summary_clean "$OLD" crodris | jq -s . > "$dir/pr-issue-comments.json"
run 7 "$SHA" --repo o/r --require-clean-bots
expect_exit "a summary copied by someone else is no review" 6
summary_clean "$OLD" | jq -s '.[0].body |= sub("No actionable comments were generated"; "Actionable comments were generated")' > "$dir/pr-issue-comments.json"
run 7 "$SHA" --repo o/r --require-clean-bots
expect_exit "a summary without its no-actionable status is no review" 6
summary_clean "$OLD" | jq -s '.[0].body |= gsub("\n"; "\n> ") | .[0].body |= ("> " + .)' > "$dir/pr-issue-comments.json"
run 7 "$SHA" --repo o/r --require-clean-bots
expect_exit "a quoted summary is no review" 6

case_dir
jq -n --arg o "$OLD" --arg b "$CR_MAJOR" '[{user: {login: "coderabbitai[bot]"}, created_at: "2020-01-01T00:01:00Z", body: ("<!-- coderabbit-collapsed-overflow:v1:" + $o + ":0 -->\n" + $b + "\n\nOverflow.")}]' > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "--rerequest accepts a Major that CodeRabbit labeled only in an overflow comment" 0
expect_count "the overflow Major's re-request posts once" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1

case_dir
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review skipped")" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a NEUTRAL Review skipped check run is re-requested while a fix review is owed" 0
expect_count "a NEUTRAL skip does not settle a fix review" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1

case_dir
summary_limit "$SHA" | jq -s . > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" "$SKIPPED_CR" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a skipped check with CodeRabbit's rate-limit summary on the first review exits 6" 6
expect_in "the summary's notice names the head" out "coderabbit rate-limited: Review limit reached on ${SHA:0:7}"
expect_in "the first automatic review's rate limit names the candidate" out "coderabbit fallback candidate: $SHA"
expect_in "the retry time adds the wait and two minutes to the notice" out "coderabbit retry: 2020-01-01T00:44:00Z in 0s, id coderabbit-retry:o/r#7:${SHA:0:7}:1577837160"
expect_count "a rate-limit summary posts nothing" gh.log "pr comment" 0

case_dir
summary_limit "$OLD" | jq -s . > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a rate-limit summary for another head is not a notice for this one" 0
{ summary_limit "$SHA" 2020-01-01T00:06:00Z crodris; summary_limit "$SHA" 2020-01-01T00:06:00Z "coderabbitai[bot]" "> "; } | jq -s . > "$dir/pr-issue-comments.json"
rm "$dir/polls"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a rate-limit block quoted by a person or in a blockquote is not a notice" 0
expect_count "a quoted notice names no retry" out "coderabbit retry" 0

case_dir
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
summary_limit "$SHA" | jq -s . > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" "$LIMITED_CR" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a rate-limited fix review exits 6" 6
expect_count "a fix review never names a fallback candidate" out "coderabbit fallback candidate" 0
expect_in "a rate-limited fix review names when to retry" out "coderabbit retry: 2020-01-01T00:44:00Z"

case_dir
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
summary_limit "$SHA" 2099-01-01T00:00:00Z | jq -s . > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" "$SKIPPED_CR" > "$dir/1.json"
run 7 $SHA --repo o/r --retry coderabbit --interval 0 --deadline 2
expect_exit "a retry waits for the updated reset time instead of exiting 6" 4
expect_count "a retry before the updated reset time posts nothing" gh.log "pr comment" 0
expect_in "a retry held past the deadline can be scheduled at the new reset time" out "coderabbit retry: 2099-01-01T00:38:00Z"
expect_in "the deadline retry uses the updated notice ID" out "id coderabbit-retry:o/r#7:${SHA:0:7}:4070908800"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0 --deadline 0
expect_count "a regular re-request does not schedule a deadline retry" out "coderabbit retry:" 0

response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit PENDING "Review in progress")" > "$dir/1.json"
run 7 $SHA --repo o/r --retry coderabbit --interval 0 --deadline 0
expect_count "a review in progress at the deadline schedules nothing" out "coderabbit retry:" 0

summary_limit "$SHA" | jq -s . > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" "$SKIPPED_CR" > "$dir/1.json"
run 7 $SHA --repo o/r --retry coderabbit --retry-in 30 --interval 0 --deadline 0
expect_count "a local retry delay does not schedule an expired notice" out "coderabbit retry:" 0

case_dir
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
summary_limit "$SHA" 2099-01-01T00:00:00Z | jq -s . > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --retry coderabbit --silent-after 0 --interval 0 --deadline 1
expect_exit "a summary-only rate limit held past --silent-after exits 4 instead of silent" 4
expect_in "a summary-only rate limit held past the deadline prints the retry line" out "coderabbit retry: 2099-01-01T00:38:00Z"

case_dir
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
{ summary_limit "$SHA"; request 2020-01-01T00:07:00Z; } | jq -s . > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" "$LIMITED_CR" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --retry coderabbit --interval 0
expect_exit "a retry after an unanswered request waits on that request" 0
expect_count "a request after the latest notice is never posted twice" gh.log "pr comment" 0

case_dir
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
request 2020-01-01T00:07:00Z | jq -s . > "$dir/1.pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "a request that appears after the start is read right before posting" 0
expect_count "the live read before posting finds the request" gh.log "pr comment" 0

case_dir
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
summary_limit "$SHA" | jq -s . > "$dir/pr-issue-comments.json"
summary_limit "$SHA" 2099-01-01T00:00:00Z | jq -s . > "$dir/2.pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" "$LIMITED_CR" > "$dir/1.json"
WATCH_REFRESH=0 run 7 $SHA --repo o/r --retry coderabbit --interval 0
expect_exit "a rate limit written into the summary after the retry exits 6" 6
expect_count "a second rate limit is never re-requested" gh.log "pr comment" 1
expect_in "the new notice names a new retry" out "id coderabbit-retry:o/r#7:${SHA:0:7}:4070908800"

case_dir
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
summary_limit "$SHA" | jq -s . > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" "$LIMITED_CR" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited" 2099-01-01T00:00:00Z)" > "$dir/2.json"
run 7 $SHA --repo o/r --retry coderabbit --interval 0
expect_exit "a fresh rate-limited check run after --retry exits 6 without a new summary" 6
expect_count "a stale summary from before --retry prints no retry line" out "coderabbit retry:" 0

case_dir
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
cr_review pr-reviews.json "$OLD" 2020-01-01T00:01:01Z COMMENTED "Actionable comments posted: 1"
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit PENDING "Review in progress")" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "the review that posted a Major never covers it" 0
jq -n --arg o "$OLD" --arg b "$CR_MAJOR" '[{user: {login: "coderabbitai[bot]"}, created_at: "2020-01-01T00:01:00Z", body: ($b + "\n\nReview for `" + $o[0:7] + "`.")}]' > "$dir/pr-issue-comments.json"
rm "$dir/pr-comments.json" "$dir/polls"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "a review of the commit an overflow comment names by its short SHA never covers its Major" 0
finding pr-comments.json "coderabbitai[bot]" "$CR_MAJOR"
rm "$dir/pr-issue-comments.json" "$dir/pr-reviews.json" "$dir/polls"
cr_review pr-reviews.json "$MID" 2020-01-01T00:03:00Z COMMENTED "LGTM"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "a Major with no time is never covered" 0

case_dir
{ request 2020-01-01T00:04:00Z; summary_limit "$SHA"; } | jq -s . > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" "$LIMITED_CR" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --retry coderabbit --interval 0
expect_count "a request that the rate limit answered does not stop the retry" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1

case_dir
cr_review pr-reviews.json "$SHA" 2020-01-01T00:30:00Z COMMENTED "$CR_MAJOR"
summary_limit "$SHA" | jq -s . > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" | jq '.data.repository.pullRequest.comments.nodes = [{author: {login: "coderabbitai"}, updatedAt: "2020-01-01T00:30:00Z", body: "Summary."}]' > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0 --deadline 1
expect_exit "a rate-limit notice that a later review of the head answered is not current" 4

case_dir
cr_review pr-reviews.json "$OLD" 2020-01-01T00:02:00Z COMMENTED "$CR_MINOR"
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit IN_PROGRESS)" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0 --deadline 1
expect_exit "a review in progress is waited on even when none is owed" 4
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
rm "$dir/polls"
run 7 $SHA --repo o/r --bot coderabbit --interval 0 --silent-after 0
expect_exit "a review that is not owed and never starts settles at once" 0
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "$CREDIT")" > "$dir/1.json"
rm "$dir/polls"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "an exhausted credit allowance does not block a review that is not owed" 0

case_dir
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "$CREDIT")" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "CodeRabbit out of credits remains unavailable" 6
expect_count "an exhausted credit allowance is not a rate limit" out "coderabbit fallback candidate" 0

case_dir
response OPEN $SHA '[]' "$(check_run build COMPLETED FAILURE)" "$(status CodeRabbit SUCCESS "Review rate limited")" > "$dir/1.json"
fallback "$fable" "$astra"
expect_exit "low-risk recommendations cannot waive failed CI" 1

case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MAJOR"
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" > "$dir/1.json"
cp "$dir/1.json" "$dir/2.json"
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED SUCCESS "Review completed")" > "$dir/3.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "a rate limit from before the re-request is ignored, then a completed review settles" 0
expect_count "a rate-limited check run posts one re-request" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1

case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MAJOR"
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited" 2099-01-01T00:00:00Z)" > "$dir/2.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "a fresh rate-limited CodeRabbit check run after the re-request exits 6" 6
expect_count "a rate-limited re-review cannot start the fallback" out "coderabbit fallback candidate" 0
expect_count "a fresh rate limit after the re-request posts one re-request" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1

case_dir
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review paused")" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0 --deadline 1
expect_exit "a CodeRabbit success without Review completed never settles" 4
expect_in "CodeRabbit is reported pending" out "still pending: coderabbit pending"

case_dir
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review rate limited")" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a rate-limited CodeRabbit exits 6 at once" 6
expect_in "the bot, the reason, and the notice are printed" out "verdict: unavailable: coderabbit rate-limited: Review rate limited"
expect_count "a rate limit under --bot posts nothing" gh.log "pr comment" 0

case_dir
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review rate limited")" > "$dir/1.json"
cp "$dir/1.json" "$dir/2.json"
cp "$dir/1.json" "$dir/3.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/4.json"
run 7 $SHA --repo o/r --retry coderabbit --interval 0
expect_exit "--retry re-requests a rate-limited CodeRabbit, then settles" 0
expect_count "--retry posts exactly one re-request comment" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1
expect_count "--retry posts no other comment" gh.log "pr comment" 1
expect_in "a notice older than the re-request reads as pending" out "| coderabbit pending"

case_dir
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review rate limited")" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review rate limited" 2099-01-01T00:00:00Z)" > "$dir/2.json"
run 7 $SHA --repo o/r --retry coderabbit --interval 0
expect_exit "a second rate limit after the --retry post exits 6" 6
expect_count "a retry cannot start the fallback" out "coderabbit fallback candidate" 0
expect_count "a second rate limit is never re-requested" gh.log "pr comment" 1

# Each poll takes 2 seconds.
# It fails when run stops giving every case a long default deadline.
case_dir
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review rate limited")" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review rate limited" 2099-01-01T00:00:00Z)" > "$dir/2.json"
echo 2 > "$dir/poll-delay"
run 7 $SHA --repo o/r --retry coderabbit --interval 0
expect_exit "a case that needs two slow polls is not ended by the clock" 6

case_dir
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review rate limited")" > "$dir/1.json"
run 7 $SHA --repo o/r --retry coderabbit --retry-in 30 --interval 0 --deadline 1
expect_exit "--retry waits out --retry-in before posting" 4
expect_count "--retry posts nothing before --retry-in" gh.log "pr comment" 0

case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MAJOR"
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review skipped: incremental reviews are disabled")" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "--rerequest waits on the bot and settles past an older skipped notice" 0
expect_count "--rerequest posts exactly one re-request comment" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1
expect_count "--rerequest posts no other comment" gh.log "pr comment" 1
first_poll=$(grep -n '^api graphql' "$dir/gh.log" | head -1 | cut -d: -f1)
first_post=$(grep -n '^pr comment' "$dir/gh.log" | head -1 | cut -d: -f1)
if [ -n "$first_poll" ] && [ -n "$first_post" ] && [ "$first_poll" -lt "$first_post" ]; then echo "ok: --rerequest posts after the first poll"; else
  echo "FAIL: --rerequest posts after the first poll (poll line ${first_poll:-none}, post line ${first_post:-none})"; failures=$((failures + 1)); fi

case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MINOR"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/1.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "--rerequest refuses a bot whose findings it labeled Minor at most" 2
expect_in "the refusal names the missing label" out "carries its own Critical or Major label"
expect_count "a refused --rerequest posts nothing" gh.log "pr comment" 0
expect_count "a refused --rerequest never polls" gh.log "api graphql" 0

case_dir
finding pr-comments.json "someone-else" "$CR_MAJOR"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/1.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "--rerequest ignores a Major label in another author's comment" 2

case_dir
finding pr-reviews.json "coderabbitai" "**🟠 Major** | **⚡ Quick win**"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "--rerequest accepts the older emoji Major label in a review body" 0
expect_count "the emoji-labelled re-request posts once" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1

case_dir
finding pr-comments.json "coderabbitai[bot]" "_⚠️ Potential issue_ | _🟠 Major_"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/1.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "--rerequest accepts the italic Major label" 0

case_dir
finding pr-comments.json "coderabbitai[bot]" "_🟡 Minor_ | _⚡ Quick win_"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/1.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "--rerequest refuses the italic Minor label" 2

case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MINOR"
cr_review pr-reviews.json "$OLD" 2020-01-01T00:02:00Z COMMENTED "Actionable comments posted: 1"
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review skipped: incremental reviews are disabled")" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "--bot settles a skipped incidental review after a Minor-only review" 0
expect_count "a skipped incidental review posts no re-request" gh.log "pr comment" 0

case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MAJOR"
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review skipped: incremental reviews are disabled")" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "--bot re-requests a skipped notice when the bot labeled a Major" 0
expect_count "the labelled --bot re-request posts once" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1

case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MAJOR"
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review skipped: incremental reviews are disabled")" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review rate limited" 2099-01-01T00:00:00Z)" > "$dir/2.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a rate limit after a --bot re-request exits 6" 6
expect_count "a rate-limited --bot re-request cannot start the fallback" out "coderabbit fallback candidate" 0

case_dir
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$(check_run "Greptile Review" COMPLETED SUCCESS)" > "$dir/2.json"
run 7 $SHA --repo o/r --rerequest greptile --interval 0
expect_exit "--rerequest greptile needs no label, since Greptile labels nothing" 0
expect_count "--rerequest greptile posts once" gh.log "pr comment 7 --repo o/r --body @greptileai" 1

case_dir
echo "HTTP 502: Bad Gateway" > "$dir/pr-comments.err"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/1.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "a failed read of the bot's findings exits 5" 5
expect_in "the failed read's stderr is printed" out "reading coderabbit findings failed: HTTP 502"

case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MAJOR"
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit PENDING "Review in progress")" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "--rerequest waits for a running review to finish" 0
expect_count "--rerequest never duplicates a running review" gh.log "pr comment" 0
case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MAJOR"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "--rerequest settles a bot that showed no notice" 0
expect_count "--rerequest posts for a bot that showed no notice" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1

case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MAJOR"
response MERGED $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review skipped")" > "$dir/1.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "--rerequest on a merged pull request exits 7" 7
expect_count "--rerequest posts nothing on a merged pull request" gh.log "pr comment" 0

case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MAJOR"
response OPEN $OLD '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review skipped")" > "$dir/1.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "--rerequest on a moved head exits 3" 3
expect_count "--rerequest posts nothing on a moved head" gh.log "pr comment" 0

case_dir
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review rate limited")" > "$dir/1.json"
echo "HTTP 502: Bad Gateway" > "$dir/comment.err"
run 7 $SHA --repo o/r --retry coderabbit --interval 0
expect_exit "a failed re-request comment exits 5" 5
expect_in "the failed comment's stderr is printed" out "re-request for coderabbit failed: HTTP 502"
expect_count "a failed re-request comment is never retried" gh.log "pr comment" 1

case_dir
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit PENDING "Review in progress")" |
  jq '.data.repository.pullRequest.comments.nodes = [{author: {login: "coderabbitai"}, updatedAt: "2020-01-01T00:05:00Z",
    body: "<!-- This is an auto-generated comment: summarize by coderabbit.ai -->\n## Walkthrough\nReturns 429 with \"Rate limit exceeded\" and shows \"Upgrade your plan\" for free users."}]' > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "notice phrases in a CodeRabbit walkthrough are not notices" 0
expect_count "a CodeRabbit walkthrough triggers no re-request" gh.log "pr comment" 0

case_dir
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit PENDING "Review in progress")" |
  jq '.data.repository.pullRequest.comments.nodes = [{author: {login: "coderabbitai"}, updatedAt: "2020-01-01T00:05:00Z",
    body: "Upgrade your plan is now shown to free users once they hit rate limit exceeded."}]' > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "CodeRabbit comments are never read as notices, even on their first line" 0
expect_count "a CodeRabbit comment triggers no re-request" gh.log "pr comment" 0

case_dir
response OPEN $SHA "[$(review greptile-apps $SHA "<h3>Greptile Summary</h3>
Adds backoff when the API answers rate limit exceeded.")]" "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --bot greptile --interval 0
expect_exit "a notice phrase below a Greptile summary's first line still settles" 0
expect_count "a Greptile summary triggers no re-request" gh.log "pr comment" 0

case_dir
response OPEN $SHA "[$(review greptile-apps $SHA "Rate limit exceeded, try again later.")]" "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --bot greptile --interval 0
expect_exit "a Greptile rate-limit review exits 6" 6
expect_in "the Greptile rate limit is printed" out "verdict: unavailable: greptile rate-limited: Rate limit exceeded"
expect_count "a Greptile rate limit under --bot posts nothing" gh.log "pr comment" 0

case_dir
response OPEN $SHA "[$(review greptile-apps $SHA "<h3>Greptile Summary</h3>
The new rate limiter looks right.")]" "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --bot greptile --interval 0
expect_exit "a review that names a rate limiter is not a rate limit" 0

case_dir
response OPEN $SHA '[]' "$BUILD" "$(check_run "Greptile Review" COMPLETED SUCCESS)" |
  jq --arg b "$CREDIT" '.data.repository.pullRequest.comments.nodes =
    [{author: {login: "greptile-apps"}, updatedAt: "2019-12-31T00:00:00Z", body: $b}]' > "$dir/1.json"
run 7 $SHA --repo o/r --bot greptile --interval 0
expect_exit "a notice comment older than the commit is ignored" 0

case_dir
response OPEN $SHA '[]' "$BUILD" "$(check_run test IN_PROGRESS)" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "a check that stays pending exits 4 at the deadline" 4
expect_in "the pending check is printed" out "still pending: checks test"
expect_count "an unchanged status is printed once" out "checks 1 passed" 1

case_dir
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
WATCH_GRACE=60 run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "an empty rollup with no bots does not settle early" 4
expect_in "the empty rollup is reported" out "no checks registered"

CR_SKIPPED=$(status CodeRabbit SUCCESS "Review skipped: 574 files exceed the limit of 150")
CI_QUEUED="[$(suite github-actions QUEUED CI)]"
CI_RUNNING="[$(suite github-actions IN_PROGRESS CI)]"
CI_DONE="[$(suite github-actions COMPLETED CI)]"

case_dir
SUITES=$CI_QUEUED response OPEN $SHA '[]' "$CR_SKIPPED" > "$dir/1.json"
SUITES=$CI_RUNNING response OPEN $SHA '[]' "$CR_SKIPPED" "$(check_run test IN_PROGRESS)" > "$dir/2.json"
SUITES=$CI_DONE response OPEN $SHA '[]' "$CR_SKIPPED" "$(check_run test COMPLETED SUCCESS)" > "$dir/3.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a queued workflow with no check runs yet waits, then passes" 0
expect_in "the queued workflow counts as pending on the first poll" out "checks 1 passed 0 failed 1 pending"
expect_count "it settles only on the third poll" gh.log "api graphql" 3

case_dir
SUITES=$CI_QUEUED response OPEN $SHA '[]' "$CR_SKIPPED" > "$dir/1.json"
SUITES=$CI_RUNNING response OPEN $SHA '[]' "$CR_SKIPPED" "$(check_run test IN_PROGRESS)" > "$dir/2.json"
SUITES=$CI_DONE response OPEN $SHA '[]' "$CR_SKIPPED" "$(check_run test COMPLETED FAILURE)" > "$dir/3.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a queued workflow whose check run later fails exits 1" 1
expect_in "the workflow's failed check is printed" out "verdict: failed: test"

case_dir
SUITES="[$(suite vercel QUEUED),$(suite github-actions QUEUED),$(suite github-actions COMPLETED CI)]" response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a queued suite from another app or with no workflow run is ignored" 0

case_dir
SUITES="[$(suite github-actions COMPLETED CI STARTUP_FAILURE 0)]" response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a workflow that fails before creating check runs exits 1" 1
expect_in "the failed workflow is printed" out "verdict: failed: workflow CI"

case_dir
SUITES="[$(suite github-actions COMPLETED CI SKIPPED 0)]" response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a skipped workflow with no check runs passes" 0

case_dir
SUITES='[]' response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
WATCH_GRACE=60 run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "a passed check with no workflow registered does not settle early" 4
expect_in "the grace window is reported" out "60-second wait for late checks"

# A SHA with no check run or status at all passes only when the base has no
# workflow that runs on pull requests.
workflow() { mkdir -p "$dir/workflows"; printf '%s\n' "$2" > "$dir/workflows/$1"; }

case_dir
workflow ci.yml $'on:\n  pull_request:\n  push:\n    branches: [main]'
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "no checks with a pull_request workflow on the base waits until the deadline" 4
expect_in "the missing checks are reported as not registered yet" out "no checks registered yet: main has a pull request workflow"
expect_in "the deadline verdict says no checks registered" out "still pending: no checks registered"
expect_count "the not registered line is printed once" out "no checks registered yet" 1

case_dir
workflow ci.yml $'on:\n  pull_request:'
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
SUITES="$CI_DONE" response OPEN $SHA '[]' "$BUILD" > "$dir/2.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "checks that register after a wait with none settle" 0
expect_in "the later poll passed" out "verdict: passed: 1 checks passed"

case_dir
workflow ci.yml $'on:\n  pull_request:'
echo CONFLICTING > "$dir/mergeable.txt"
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "no checks on a conflicting pull request exits 8" 8
expect_in "the verdict names the conflict" out "verdict: base-moved: no checks registered: the pull request is CONFLICTING with main"

case_dir
workflow ci.yml $'on:\n  pull_request:'
echo MERGEABLE > "$dir/mergeable.txt"
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "no checks on a mergeable pull request still waits" 4

case_dir
workflow ci.yml $'on:\n  pull_request_target:'
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "a pull_request_target workflow counts as CI" 4

case_dir
workflow release.yml $'# runs on pull_request later\non:\n  push:\n    tags: ["v*"]'
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "no checks with only a push workflow on the base passes as before" 0
expect_in "the empty pass is reported" out "verdict: passed: 0 checks passed"

case_dir
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "no checks with no workflows on the base passes as before" 0

# Only a pull_request or pull_request_target trigger counts, in every form the
# `on:` key takes, and the same words anywhere else do not.
case_dir
workflow ci.yml 'on: [push, pull_request]'
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "a pull_request trigger in a flow list counts as CI" 4

case_dir
workflow ci.yml 'on: pull_request'
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "a scalar pull_request trigger counts as CI" 4

case_dir
workflow ci.yml $'name: CI\non:\n- push\n- pull_request\njobs:\n  t:\n    runs-on: ubuntu-latest'
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "a pull_request trigger in a block list counts as CI" 4

case_dir
workflow ci.yml $'"on":\n  pull_request:\n    paths: ["src/**"]'
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "a quoted on key with a filtered pull_request counts as CI" 4

case_dir
workflow ci.yml $'\'on\': pull_request'
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "a single-quoted on key counts as CI" 4

case_dir
workflow release.yml $'on:\n  push:\n    tags: ["v*"]\njobs:\n  t:\n    if: github.event_name == \'pull_request\' || github.event.pull_request.draft\n    steps:\n      - run: echo pull_request'
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "pull_request in a step or an expression is not a trigger" 0

case_dir
workflow review.yml 'on: pull_request_review'
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a pull_request_review trigger is not a pull_request trigger" 0

# The base ref goes to gh as a parameter, so a branch name with & or # is read.
case_dir
workflow ci.yml 'on: pull_request'
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_in "the workflow listing passes the ref as a parameter" gh.log "api --method GET repos/o/r/contents/.github/workflows -f ref=main"
expect_in "the workflow read passes the ref as a parameter" gh.log "repos/o/r/contents/.github/workflows/ci.yml -f ref=main"
expect_count "no request carries the ref in the URL" gh.log "?ref=" 0

# A listing or read that fails for any reason but a 404 counts as CI configured.
case_dir
echo "HTTP 403: Resource not accessible" > "$dir/workflows.err"
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "a workflow listing that fails with a 403 waits" 4
expect_in "the listing failure is printed" err "could not list the workflows of main"
expect_in "the listing failure's text is printed" err "HTTP 403: Resource not accessible"

case_dir
echo "not json" > "$dir/workflows.bad"
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "a workflow listing that is not JSON waits" 4
expect_in "the unreadable listing is printed" err "could not read the workflow listing of main"

case_dir
workflow ci.yml 'on: push'
echo "HTTP 500: Server Error" > "$dir/workflow-read.err"
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "a workflow file that cannot be read waits" 4
expect_in "the read failure is printed" err "could not read .github/workflows/ci.yml on main"

# The trigger is found in an on: block longer than a pipe buffer (64 KiB on Linux,
# so about 4000 lines of 40 bytes is over it on both systems).
case_dir
mkdir -p "$dir/workflows"
{ printf 'on:\n  pull_request:\n    paths:\n'; for _ in $(seq 1 4000); do printf '      - "src/some/long/path/segment/**"\n'; done; } > "$dir/workflows/ci.yml"
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "a pull_request trigger followed by a very long block counts as CI" 4

# A base with # or / in its name reads its own required checks.
case_dir
BASE_NAME='release#1/x' SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_in "the rulesets are read for the encoded base" gh.log "repos/o/r/rules/branches/release%231%2Fx"
expect_in "branch protection is read for the encoded base" gh.log "repos/o/r/branches/release%231%2Fx/protection/required_status_checks"

# GitHub runs no pull_request workflow on a conflicting pull request, so exit 8
# comes at once, inside the grace window, with a required check missing, and
# with a bot still pending.
case_dir
workflow ci.yml 'on: pull_request'
echo CONFLICTING > "$dir/mergeable.txt"
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
WATCH_GRACE=60 run 7 $SHA --repo o/r --interval 0
expect_exit "no checks on a conflicting pull request exits 8 inside the grace window" 8

case_dir
echo '[{"type": "required_status_checks", "parameters": {"required_status_checks": [{"context": "build"}]}}]' > "$dir/rules.json"
echo CONFLICTING > "$dir/mergeable.txt"
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "no checks on a conflicting pull request with a required check exits 8" 8
expect_in "the verdict names the conflict" out "verdict: base-moved: no checks registered: the pull request is CONFLICTING with main"

case_dir
workflow ci.yml 'on: pull_request'
echo CONFLICTING > "$dir/mergeable.txt"
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "no checks on a conflicting pull request with a pending bot exits 8" 8

case_dir
workflow release.yml 'on: push'
echo CONFLICTING > "$dir/mergeable.txt"
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "no checks on a conflicting pull request with no pull request CI passes as before" 0

case_dir
workflow ci.yml 'on: pull_request'
echo CONFLICTING > "$dir/mergeable.txt"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a conflicting pull request whose checks ran settles as before" 0

GUARD_DONE=$(suite github-actions COMPLETED Guard)
case_dir
SUITES="[$GUARD_DONE]" response OPEN $SHA '[]' "$(check_run guard COMPLETED SUCCESS)" > "$dir/1.json"
SUITES="[$GUARD_DONE,$CI_QUEUED]" response OPEN $SHA '[]' "$(check_run guard COMPLETED SUCCESS)" > "$dir/2.json"
SUITES="[$GUARD_DONE,$(suite github-actions COMPLETED CI)]" response OPEN $SHA '[]' \
  "$(check_run guard COMPLETED SUCCESS)" "$(check_run test COMPLETED FAILURE)" > "$dir/3.json"
WATCH_GRACE=2 run 7 $SHA --repo o/r --interval 0
expect_exit "a workflow that registers after another one passed is still waited on" 1
expect_in "the late workflow's failed check is printed" out "verdict: failed: test"

case_dir
SUITES=$CI_QUEUED response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "a workflow that stays queued exits 4 at the deadline" 4
expect_in "the queued workflow is printed" out "workflow CI"

case_dir
echo "HTTP 502: Bad Gateway (https://api.github.com/graphql)" > "$dir/1.err"
run 7 $SHA --repo o/r --interval 0
expect_exit "three failed gh calls exit 5" 5
expect_in "gh's stderr text is printed" out "HTTP 502: Bad Gateway"
expect_count "it gives up after exactly three polls" gh.log "api graphql" 3

case_dir
echo "HTTP 502: Bad Gateway" > "$dir/1.err"
cp "$dir/1.err" "$dir/2.err"
response OPEN $SHA '[]' "$BUILD" "$(check_run test IN_PROGRESS)" > "$dir/3.json"
cp "$dir/1.err" "$dir/4.err"
cp "$dir/1.err" "$dir/5.err"
response OPEN $SHA '[]' "$BUILD" "$(check_run test COMPLETED SUCCESS)" > "$dir/6.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a successful poll resets the failed-poll count" 0

case_dir
response OPEN $SHA '[]' "$BUILD" | jq '.data.repository.object.statusCheckRollup.contexts.pageInfo.hasNextPage = true' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "more than 100 checks is a failed poll" 5
expect_in "the check limit is printed" out "more than 100 checks on the SHA; watch.sh reads only the first 100"

case_dir
response OPEN $SHA '[]' "$BUILD" | jq '.data.repository.object.checkSuites.pageInfo.hasNextPage = true' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "more than 100 check suites is a failed poll" 5
expect_in "the check suite limit is printed" out "more than 100 check suites on the SHA; watch.sh reads only the first 100"

case_dir
echo '{"errors": [{"type": "RATE_LIMITED", "message": "API rate limit exceeded for user ID 1."}]}' > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a GraphQL errors field counts as a failed poll" 5
expect_in "the GraphQL error message is printed" out "API rate limit exceeded for user ID 1."

case_dir
response OPEN $SHA "[$(review greptile-apps $SHA "$CREDIT")]" "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --bot greptile --interval 0
expect_exit "a Greptile credit-limit review on the SHA exits 6" 6
expect_in "the bot, the reason, and its notice are printed" out "greptile out-of-credits: \`crodris\` has reached the 50-credit limit"

case_dir
response OPEN $SHA "[$(review greptile-apps $SHA "$CREDIT")]" "$BUILD" "$(status CodeRabbit SUCCESS "Review rate limited")" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --bot greptile --interval 0
expect_exit "two unavailable bots exit 6" 6
expect_count "another unavailable bot prevents the fallback" out "coderabbit fallback candidate" 0
expect_in "the first unavailable bot is named" out "coderabbit rate-limited: Review rate limited"
expect_in "the second unavailable bot is named too" out "greptile out-of-credits:"

case_dir
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --bot greptile --interval 0 --deadline 1
expect_exit "a rate-limited CodeRabbit beside a Greptile that never posts exits 6" 6
expect_in "the verdict names the rate-limited CodeRabbit" out "coderabbit rate-limited: Review rate limited"
expect_in "the verdict names the silent Greptile" out "greptile silent: no status, check, review, or comment on $SHA within 1s"

case_dir
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --bot greptile --silent-after 0 --interval 0 --deadline 30
expect_exit "a rate-limited CodeRabbit beside a silent Greptile exits 6" 6
expect_in "the verdict names the rate-limited CodeRabbit" out "coderabbit rate-limited: Review rate limited"
expect_in "the verdict names the silent Greptile" out "greptile silent: no status, check, review, or comment on $SHA within 0s"
expect_count "it ends on the first poll" gh.log "api graphql" 1

case_dir
summary_limit "$SHA" | jq -s . > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" "$LIMITED_CR" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --bot greptile --silent-after 0 --interval 0 --deadline 30
expect_exit "a rate-limited CodeRabbit with a wait beside a silent Greptile exits 6" 6
expect_in "a rate-limited CodeRabbit beside a silent Greptile still prints its retry line" out "coderabbit retry: 2020-01-01T00:44:00Z"
expect_count "a silent Greptile prevents the fallback candidate" out "coderabbit fallback candidate" 0

case_dir
SUITES='[]' response OPEN $SHA "[$(review greptile-apps $SHA "Rate limit exceeded")]" > "$dir/1.json"
WATCH_GRACE=60 run 7 $SHA --repo o/r --bot greptile --interval 0 --deadline 1
expect_exit "a rate-limited bot inside the grace window with no checks registered does not exit 6" 4
expect_in "no checks are registered" out "no checks registered"
expect_in "the grace window is still open" out "60-second wait for late checks"

case_dir
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" \
  "$(check_run "Greptile Review" COMPLETED SUCCESS)" > "$dir/2.json"
run 7 $SHA --repo o/r --bot coderabbit --bot greptile --interval 0
expect_exit "a rate-limited CodeRabbit exits 6 once Greptile settles" 6
expect_count "it waits out the pending Greptile before exit 6" gh.log "api graphql" 2
expect_in "the rate-limited CodeRabbit is named once Greptile settles" out "verdict: unavailable: coderabbit rate-limited: Review rate limited"

case_dir
response OPEN $SHA '[]' "$(check_run test IN_PROGRESS)" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0 --deadline 1
expect_exit "a rate-limited bot with a check in progress does not exit 6 before the deadline" 4
expect_in "the check in progress reaches the deadline" out "verdict: deadline:"

case_dir
response OPEN $SHA '[]' "$(check_run test IN_PROGRESS)" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" > "$dir/1.json"
response OPEN $SHA '[]' "$(check_run test COMPLETED SUCCESS)" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" > "$dir/2.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a rate-limited bot exits 6 once the check finishes" 6
expect_count "it waits until the check finishes before exit 6" gh.log "api graphql" 2

case_dir
response OPEN $SHA "[$(review greptile-apps $OLD "$CREDIT")]" "$BUILD" "$(check_run "Greptile Review" COMPLETED SUCCESS)" > "$dir/1.json"
run 7 $SHA --repo o/r --bot greptile --interval 0
expect_exit "a credit-limit review on an older commit is ignored" 0

case_dir
response OPEN $SHA "[$(review greptile-apps $SHA "Looks good. One rate limiter comment inline.")]" "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --bot greptile --interval 0
expect_exit "Greptile settles on a review of the SHA with no check run" 0

case_dir
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --bot greptile --interval 0 --deadline 1
expect_exit "a bot that shows nothing on the SHA by the deadline exits 6" 6
expect_in "the silent bot is named" out "verdict: unavailable: greptile silent: no status, check, review, or comment on $SHA"

case_dir
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --bot greptile --silent-after 0 --interval 0 --deadline 30
expect_exit "a bot that shows nothing by --silent-after exits 6 before the deadline" 6
expect_in "the silent wait is named" out "greptile silent: no status, check, review, or comment on $SHA within 0s"
expect_count "it ends on the first poll" gh.log "api graphql" 1

case_dir
response OPEN $SHA '[]' "$BUILD" "$(check_run test IN_PROGRESS)" > "$dir/1.json"
run 7 $SHA --repo o/r --bot greptile --interval 0 --deadline 1
expect_exit "a silent bot beside a pending check is a plain deadline" 4

case_dir
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit PENDING "Review in progress")" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0 --deadline 1
expect_exit "a bot whose review is in progress is not silent" 4

case_dir
echo '[{"type": "required_status_checks", "parameters": {"required_status_checks": [{"context": "lint"}]}}]' > "$dir/rules.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
WATCH_GRACE=60 run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "a required check that never reports keeps it waiting" 4
expect_in "the missing required check is printed" out "required checks not reported: lint"

case_dir
echo '[{"type": "required_status_checks", "parameters": {"required_status_checks": [{"context": "lint"}]}}]' > "$dir/rules.json"
response OPEN $SHA '[]' "$BUILD" "$(check_run lint COMPLETED SUCCESS)" > "$dir/1.json"
WATCH_GRACE=60 run 7 $SHA --repo o/r --interval 0
expect_exit "every required check finished settles without the grace period" 0
expect_count "it settles on the first poll" gh.log "api graphql" 1

case_dir
echo '{"contexts": ["build"], "checks": [{"context": "e2e"}]}' > "$dir/protection.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
WATCH_GRACE=60 run 7 $SHA --repo o/r --interval 0 --deadline 1
expect_exit "branch protection's required checks count too" 4
expect_in "a protection check that never reports is printed" out "required checks not reported: e2e"

case_dir
FILES='["src/a.ts"]' response OPEN $SHA '[]' "$BUILD" "$(check_run test IN_PROGRESS)" > "$dir/1.json"
FILES='["src/a.ts"]' BASE=$BASE_B response OPEN $SHA '[]' "$BUILD" > "$dir/2.json"
echo '{"files": [{"filename": "README.md"}, {"filename": "src/a.ts"}]}' > "$dir/compare.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a base that moved onto this pull request's files exits 8" 8
expect_in "the moved base and the shared file are printed" out "base moved: aaaaaaa..bbbbbbb touches src/a.ts"
expect_in "it compares the first base with the new one" gh.log "api repos/o/r/compare/$BASE_A...$BASE_B"

case_dir
FILES='["src/a.ts"]' response OPEN $SHA '[]' "$BUILD" "$(check_run test IN_PROGRESS)" > "$dir/1.json"
FILES='["src/a.ts"]' BASE=$BASE_B response OPEN $SHA '[]' "$BUILD" > "$dir/2.json"
echo '{"files": [{"filename": "README.md"}]}' > "$dir/compare.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a base that moved elsewhere still passes" 0

case_dir
FILES='["src/a.ts"]' response OPEN $SHA '[]' "$BUILD" "$(check_run test IN_PROGRESS)" > "$dir/1.json"
FILES='["src/a.ts"]' BASE=$BASE_B response OPEN $SHA '[]' "$BUILD" > "$dir/2.json"
jq -n '{files: [range(300) | {filename: "other/\(.).ts"}]}' > "$dir/compare.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a moved base at the compare file limit counts as touching" 8
expect_in "a capped compare names the file limit" out "the base changed 300 or more files"

case_dir
FILES='["src/a.ts"]' response OPEN $SHA '[]' "$BUILD" "$(check_run test IN_PROGRESS)" > "$dir/1.json"
FILES='["src/a.ts"]' BASE=$BASE_B response OPEN $SHA '[]' "$(check_run test COMPLETED FAILURE)" > "$dir/2.json"
echo '{"files": [{"filename": "src/a.ts"}]}' > "$dir/compare.json"
run 7 $SHA --repo o/r --interval 0
expect_exit "a failed check beside a moved base still exits 1" 1
expect_in "the moved base is printed beside the failure" out "base moved: aaaaaaa..bbbbbbb touches src/a.ts"

case_dir
run 7 abc123 --repo o/r --interval 0
expect_exit "a short SHA is a usage error" 2
expect_count "a usage error never calls gh" gh.log "api graphql" 0

case_dir
run 7 $SHA --interval 0
expect_exit "a missing --repo is a usage error" 2

case_dir
WATCH_GRACE=soon run 7 $SHA --repo o/r --interval 0
expect_exit "a WATCH_GRACE that is not whole seconds is a usage error" 2

case_dir
run 7 $SHA --repo o/r --bot coderabbitai
expect_exit "an unknown bot is a usage error" 2

case_dir
got=0
PATH="$tmp/bin" FIXTURES=$dir "$BASH" "$WATCH" 7 $SHA --repo o/r --interval 0 --deadline 1 > "$dir/out" 2> "$dir/err" || got=$?
expect_exit "a missing jq is a usage error" 2
expect_in "the missing tools are named" out "needs gh and jq"

case_dir
response OPEN "$SHA" '[]' "$(status CI PENDING running)" > "$dir/1.json"
response OPEN "$SHA" '[]' "$(status CI SUCCESS 'done')" > "$dir/2.json"
XDG_STATE_HOME="$dir/state" run 7 $SHA --repo o/r --interval 0
expect_exit "a watched head passes" 0
expect_count "a watched head is recorded once" state/full-send/watch.log "$SHA " 1

case_dir
response OPEN "$OLD" '[]' "$(status CI SUCCESS 'done')" > "$dir/1.json"
mkdir -p "$dir/state/full-send"
touch "$dir/state/full-send/watch.log"
XDG_STATE_HOME="$dir/state" run 7 $SHA --repo o/r --interval 0
expect_exit "a head that moved exits 3" 3
expect_count "a head that moved is not recorded" state/full-send/watch.log "$SHA " 0

case_dir
response CLOSED "$SHA" '[]' "$(status CI SUCCESS 'done')" > "$dir/1.json"
mkdir -p "$dir/state/full-send"
touch "$dir/state/full-send/watch.log"
XDG_STATE_HOME="$dir/state" run 7 $SHA --repo o/r --interval 0
expect_exit "a closed pull request exits 7" 7
expect_count "a closed pull request is not recorded" state/full-send/watch.log "$SHA " 0

case_dir
response OPEN "$SHA" '[]' "$(status CI SUCCESS 'done')" > "$dir/1.json"
XDG_STATE_HOME=/dev/null run 7 $SHA --repo o/r --interval 0
expect_exit "a log that cannot be written does not change the exit" 0
expect_in "a log that cannot be written is named" err "could not record this watch"

case_dir
response OPEN "$SHA" '[]' "$(status CI SUCCESS 'done')" > "$dir/1.json"
HOME="$dir/home" XDG_STATE_HOME=relative run 7 $SHA --repo o/r --interval 0
expect_count "a relative XDG_STATE_HOME falls back to the home directory" home/.local/state/full-send/watch.log "$SHA " 1

case_dir
response OPEN "$SHA" '[]' "$(status CI SUCCESS 'done')" > "$dir/1.json"
(
  unset HOME XDG_STATE_HOME
  run 7 $SHA --repo o/r --interval 0
  echo "$got" > "$dir/got"
)
got=$(cat "$dir/got")
expect_exit "an unset HOME does not change the exit" 0

# A Windows jq writes CRLF, and Git Bash's $(...) drops the last line's CR. The
# cases below give watch.sh that on any system: CRLF between lines, LF at the end.
mkdir "$tmp/crlf"
cat > "$tmp/crlf/jq" <<'STUB'
#!/usr/bin/env bash
set -o pipefail
"$REAL_JQ" "$@" | awk '{ sub(/\r$/, ""); printf "%s%s", (NR > 1 ? "\r\n" : ""), $0 } END { if (NR) printf "\n" }'
STUB
chmod +x "$tmp/crlf/jq"
REAL_JQ=$(command -v jq)
export REAL_JQ

case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MINOR"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
PATH="$tmp/crlf:$PATH" run 7 $SHA --repo o/r --rerequest coderabbit --rerequest greptile --interval 0 --deadline 5
expect_exit "a CRLF jq does not let the first of two --rerequest bots skip the label check" 2

case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MAJOR"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" "$(check_run "Greptile Review" COMPLETED SUCCESS)" > "$dir/2.json"
PATH="$tmp/crlf:$PATH" run 7 $SHA --repo o/r --rerequest coderabbit --rerequest greptile --interval 0 --deadline 5
expect_count "a CRLF jq still posts the first bot's own re-request comment" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1

case_dir
workflow ci.yml 'on: push'
workflow release.yml 'on: push'
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
PATH="$tmp/crlf:$PATH" run 7 $SHA --repo o/r --interval 0 --deadline 5
expect_exit "a CRLF jq still reads every workflow file of the base" 0

case_dir
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
WATCH_GRACE=60 run 7 $SHA --repo o/r --interval 0 --deadline 1 --no-grace
expect_exit "--no-grace settles on the first poll despite WATCH_GRACE" 0
expect_count "--no-grace polls once" gh.log "api graphql" 1

case_dir
echo '[{"type": "required_status_checks", "parameters": {"required_status_checks": [{"context": "build"}, {"context": "e2e"}]}}]' > "$dir/rules.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
WATCH_GRACE=60 run 7 $SHA --repo o/r --interval 0 --deadline 1 --no-grace
expect_exit "--no-grace still waits for missing required checks" 4
expect_in "--no-grace names the missing required check" out "required checks not reported: e2e"

case_dir
workflow ci.yml 'on: pull_request'
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
WATCH_GRACE=60 run 7 $SHA --repo o/r --interval 0 --deadline 1 --no-grace
expect_exit "--no-grace still waits when pull request CI has no checks registered" 4
expect_in "--no-grace prints no checks registered" out "no checks registered"

# --require-clean-bots blocks when an own_severity bot (CodeRabbit) reported Critical or Major on <head-sha>.
case_dir
jq -n --arg s "$SHA" --arg b "$CR_MAJOR" '[{id: 101, user: {login: "coderabbitai[bot]"}, commit_id: $s, original_commit_id: $s, body: ($b + "\n\nFix this.")}]' > "$dir/pr-comments.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 5 --no-grace --require-clean-bots
expect_exit "--require-clean-bots exits 9 on CodeRabbit Major inline comment on head SHA" 9
expect_in "--require-clean-bots names coderabbit on exit 9" out "bot-findings: coderabbit reported Critical or Major findings"

case_dir
jq -n --arg s "$SHA" --arg b "$CR_CRIT" '[{user: {login: "coderabbitai[bot]"}, commit_id: $s, body: ($b + "\n\nFix this.")}]' > "$dir/pr-reviews.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 5 --no-grace --require-clean-bots
expect_exit "--require-clean-bots exits 9 on CodeRabbit Critical review on head SHA" 9

case_dir
jq -n --arg s "$SHA" --arg b "$CR_MAJOR" '[{user: {login: "coderabbitai[bot]"}, body: ("<!-- coderabbit-collapsed-overflow:v1:" + $s + ":0 -->\n" + $b + "\n\nOverflow.")}]' > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 5 --no-grace --require-clean-bots
expect_exit "--require-clean-bots exits 9 on CodeRabbit Major overflow comment on head SHA" 9

case_dir
jq -n --arg s "$SHA" --arg b "$CR_MAJOR" '[{user: {login: "coderabbitai[bot]"}, body: ($b + "\n\nReview for `" + $s[0:7] + "`.")}]' > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 5 --no-grace --require-clean-bots
expect_exit "--require-clean-bots exits 9 on a CodeRabbit Major comment that names the head's short SHA" 9

# clean_head_review: a clean CodeRabbit review of the head, after every finding below.
clean_head_review() { jq -n --arg s "$SHA" '[{user: {login: "coderabbitai[bot]"}, commit_id: $s, state: "COMMENTED", submitted_at: "2020-01-01T00:09:00Z", body: "Nitpicks only."}]' > "$dir/pr-reviews.json"; }

case_dir
jq -n --arg o "$OLD" --arg b "$CR_MAJOR" '[{user: {login: "coderabbitai[bot]"}, created_at: "2020-01-01T00:01:00Z", body: ("<!-- coderabbit-collapsed-overflow:v1:" + $o + ":0 -->\n" + $b + "\n\nOverflow.")}]' > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 5 --no-grace --require-clean-bots
expect_exit "--require-clean-bots needs a later clean review for a Major overflow comment on an older SHA" 6
clean_head_review
run 7 $SHA --repo o/r --interval 0 --deadline 5 --no-grace --require-clean-bots
expect_exit "--require-clean-bots passes a CodeRabbit Major overflow comment for an older SHA after a clean review" 0

case_dir
jq -n --arg old "$OLD" --arg cur "$SHA" --arg maj "$CR_MAJOR" --arg min "$CR_MINOR" \
  '[{user: {login: "coderabbitai[bot]"}, commit_id: $old, created_at: "2020-01-01T00:01:00Z", body: ($maj + "\n\nOld.")}, {user: {login: "coderabbitai[bot]"}, commit_id: $cur, created_at: "2020-01-01T00:02:00Z", body: ($min + "\n\nMinor.")}]' > "$dir/pr-comments.json"
cr_review pr-reviews.json "$SHA" 2020-01-01T00:02:00Z COMMENTED "Actionable comments posted: 1"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
run 7 $SHA --repo o/r --interval 0 --deadline 5 --no-grace --require-clean-bots
expect_exit "--require-clean-bots passes when only older SHA had Major and a later review of the head has a Minor" 0

# GitHub moves commit_id to the head for a comment whose line still exists, so a Major
# posted on an older head blocks only while its review thread is open.
# thread <id> <resolved>: one thread page whose first comment is <id>.
thread() { jq -nc --argjson id "$1" --argjson r "$2" '{data: {repository: {pullRequest: {reviewThreads: {nodes: [{isResolved: $r, comments: {nodes: [{databaseId: $id}]}}]}}}}}'; }
# moved_major <original_commit_id>: CodeRabbit comment 101 now on the head, posted on <original_commit_id>.
# A clean review of the head follows it, so only the comment's own thread decides.
moved_major() {
  jq -n --arg s "$SHA" --arg o "$1" --arg b "$CR_MAJOR" '[{id: 101, user: {login: "coderabbitai[bot]"}, commit_id: $s, original_commit_id: $o, created_at: "2020-01-01T00:01:00Z", body: ($b + "\n\nFixed later.")}]' > "$dir/pr-comments.json"
  clean_head_review
}
clean_bots() { run 7 $SHA --repo o/r --interval 0 --deadline 5 --no-grace --require-clean-bots; }

case_dir
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" > "$dir/1.json"
clean_bots
expect_exit "the final gate without the fallback ignores a CodeRabbit rate limit" 0
expect_count "the final gate without --bot prints no candidate" out "coderabbit fallback candidate" 0

case_dir
moved_major "$OLD"
thread 101 true > "$dir/threads.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "--require-clean-bots passes a Major posted on an older head whose thread is resolved" 0
rm "$dir/pr-reviews.json"
clean_bots
expect_exit "resolving the thread of a Major on an older head does not replace a clean CodeRabbit review" 6

case_dir
moved_major "$OLD"
thread 101 false > "$dir/threads.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "--require-clean-bots exits 9 on the same Major while its thread is unresolved" 9
expect_in "--require-clean-bots names coderabbit for an unresolved thread" out "bot-findings: coderabbit reported Critical or Major findings"

case_dir
moved_major "$SHA"
thread 101 true > "$dir/threads.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "--require-clean-bots exits 9 on a Major posted on the head even when its thread is resolved" 9

case_dir
moved_major "$OLD"
echo "HTTP 502" > "$dir/threads.err"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "--require-clean-bots exits 5 when the review threads cannot be read" 5
expect_in "the failed thread read prints its stderr" out "reading coderabbit review threads failed: HTTP 502"

case_dir
moved_major "$OLD"
echo '{"data": null}' > "$dir/threads.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "--require-clean-bots exits 5 when the answer has no threads" 5

case_dir
moved_major "$OLD"
: > "$dir/threads.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "--require-clean-bots exits 5 when the answer is empty" 5

case_dir
moved_major "$OLD"
{ thread 101 true; thread 999 false; } > "$dir/threads.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "--require-clean-bots ignores an open thread that starts with another comment" 0

case_dir
jq -n --arg s "$SHA" --arg b "$CR_MAJOR" '[{id: 102, in_reply_to_id: 101, user: {login: "coderabbitai[bot]"}, commit_id: $s, original_commit_id: $s, body: ($b + "\n\nStill applies.")}]' > "$dir/pr-comments.json"
thread 101 true > "$dir/threads.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "--require-clean-bots ignores a reply posted on the head, since a reply is never the finding" 0

case_dir
moved_major "$OLD"
thread 999 true > "$dir/threads.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "--require-clean-bots exits 5 when the answer has no thread for the finding" 5

case_dir
jq -n --arg s "$SHA" --arg o "$OLD" --arg b "$CR_MAJOR" '[{id: 102, in_reply_to_id: 101, user: {login: "coderabbitai[bot]"}, commit_id: $s, original_commit_id: $o, body: ($b + "\n\nStill applies.")}]' > "$dir/pr-comments.json"
echo "HTTP 502" > "$dir/threads.err"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "--require-clean-bots reads no review threads for a reply" 0

case_dir
moved_major "$OLD"
{ thread 999 true; thread 101 false; } > "$dir/threads.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "--require-clean-bots reads a thread on a later page" 9

case_dir
jq -n --arg o "$OLD" --arg b "$CR_MAJOR" '[{id: 101, user: {login: "coderabbitai[bot]"}, commit_id: $o, original_commit_id: $o, created_at: "2020-01-01T00:01:00Z", body: ($b + "\n\nOutdated.")}]' > "$dir/pr-comments.json"
clean_head_review
thread 101 false > "$dir/threads.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "--require-clean-bots ignores an open Major whose comment is not on the head" 0

case_dir
jq -n --arg s "$SHA" --arg o "$OLD" --arg b "$CR_MINOR" '[{id: 101, user: {login: "coderabbitai[bot]"}, commit_id: $s, original_commit_id: $o, body: ($b + "\n\nSmall.")}]' > "$dir/pr-comments.json"
echo "HTTP 502" > "$dir/threads.err"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "--require-clean-bots reads no review threads for a Minor" 0

# A late clean review or summary of an older commit never clears a Major on a newer commit.
case_dir
pr_commits "$OLD@2020-01-01T00:00:30Z" "$MID@2020-01-01T00:01:30Z" "$SHA@2020-01-01T00:04:00Z"
cr_inline "$MID" 2020-01-01T00:02:00Z "$CR_MAJOR"
cr_review pr-reviews.json "$OLD" 2020-01-01T00:03:00Z APPROVED "LGTM"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "a late clean review of an older commit does not clear a Major on a newer commit" 6
rm "$dir/polls"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "--rerequest accepts a Major on a newer commit despite a late clean review of an older commit" 0
expect_count "the newer Major re-request posts once" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1

case_dir
pr_commits "$OLD@2020-01-01T00:00:30Z" "$MID@2020-01-01T00:01:30Z" "$SHA@2020-01-01T00:04:00Z"
cr_inline "$MID" 2020-01-01T00:02:00Z "$CR_MAJOR"
summary_clean "$OLD" | jq -s . > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "an edited clean summary of an older commit does not clear a Major on a newer commit" 6

case_dir
pr_commits "$OLD@2020-01-01T00:00:30Z" "$SHA@2020-01-01T00:04:00Z"
cr_inline "$MID" 2020-01-01T00:02:00Z "$CR_MAJOR"
cr_review pr-reviews.json "$OLD" 2020-01-01T00:03:00Z APPROVED "LGTM"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "a late clean review of an ancestor commit does not clear a Major on an amended commit" 6

case_dir
ORPHAN=5555555555555555555555555555555555555555
pr_commits "$MID@2020-01-01T00:01:30Z" "$SHA@2020-01-01T00:04:00Z"
cr_inline "$MID" 2020-01-01T00:02:00Z "$CR_MAJOR"
cr_review pr-reviews.json "$ORPHAN" 2020-01-01T00:03:00Z APPROVED "LGTM"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "a late clean review of an abandoned commit does not clear a Major on an active commit" 6

case_dir
cr_inline "$SHA" 2020-01-01T00:02:00Z "$CR_MAJOR"
cr_review pr-reviews.json "$OLD" 2020-01-01T00:03:00Z APPROVED "LGTM"
response OPEN $SHA '[]' "$BUILD" "$LIMITED_CR" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a late clean review of an older commit does not settle a rate limit after a Major on the head" 6

case_dir
pr_commits "$OLD@2020-01-01T00:00:30Z" "$MID@2020-01-01T00:02:30Z" "$SHA@2020-01-01T00:04:00Z"
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
cr_review pr-reviews.json "$MID" 2020-01-01T00:03:00Z APPROVED "LGTM"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "a clean review of a strictly later commit in PR order still clears an older Major" 0

# A check run or status context from another app or user cannot spoof CodeRabbit.
case_dir
marked_pr "$SHA" | jq --argjson cr "$(check_run CodeRabbit COMPLETED SUCCESS Finished 2020-01-01T00:07:00Z github-actions)" \
  '.data.repository.object.statusCheckRollup = {contexts: {nodes: [$cr]}}' > "$dir/1.json"
clean_bots
expect_exit "a workflow job named CodeRabbit cannot satisfy a marked pull request" 6
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
clean_bots
expect_exit "a workflow job named CodeRabbit cannot clear an open Major" 6

case_dir
marked_pr "$SHA" | jq --argjson st "$(status CodeRabbit SUCCESS "Review completed" 2020-01-01T00:07:00Z someone)" \
  '.data.repository.object.statusCheckRollup = {contexts: {nodes: [$st]}}' > "$dir/1.json"
clean_bots
expect_exit "a commit status named CodeRabbit from another creator cannot satisfy a marked pull request" 6

# Non-Major issue comments never count as clean reviews, even if they mention a commit SHA.
case_dir
marked_pr "$SHA" > "$dir/1.json"
jq -n --arg o "$OLD" '[{user: {login: "coderabbitai[bot]"}, created_at: "2020-01-01T00:03:00Z", body: ("Walkthrough note for `" + $o[0:7] + "`.")}]' > "$dir/pr-issue-comments.json"
clean_bots
expect_exit "a CodeRabbit issue comment mentioning a SHA without a clean summary cannot satisfy a marked pull request" 6
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
jq -n --arg m "$MID" '[{user: {login: "coderabbitai[bot]"}, created_at: "2020-01-01T00:03:00Z", body: ("Walkthrough note for `" + $m[0:7] + "`.")}]' > "$dir/pr-issue-comments.json"
clean_bots
expect_exit "a CodeRabbit issue comment mentioning a SHA cannot clear an open Major" 6
jq -n --arg m "$MID" --arg b "$CR_MINOR" '[{user: {login: "coderabbitai[bot]"}, created_at: "2020-01-01T00:03:00Z", body: ("<!-- coderabbit-collapsed-overflow:v1:" + $m + ":0 -->\n" + $b + "\n\nMinor overflow.")}]' > "$dir/pr-issue-comments.json"
clean_bots
expect_exit "a Minor-only overflow comment alone does not count as a clean review" 6

# Only evidence that a review finished and covered a later commit clears a Major.
case_dir
ORPHAN=5555555555555555555555555555555555555555
for i in $(seq 1 250); do printf '%040x@2020-01-01T00:00:01Z\n' "$i"; done > "$dir/list"
mapfile -t listed < "$dir/list"
pr_commits "${listed[@]}"
cr_inline "$(printf '%040x' 200)" 2020-01-01T00:02:00Z "$CR_MAJOR"
cr_review pr-reviews.json "$ORPHAN" 2020-01-01T00:03:00Z APPROVED "LGTM"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "a late clean review of a commit missing from a truncated list does not clear a Major" 6
pr_commits "$SHA@2020-01-01T00:04:00Z"
cr_inline "$OLD" 2020-01-01T00:02:00Z "$CR_MAJOR"
clean_bots
expect_exit "a late clean review of a commit gone from the history does not clear a Major on another gone commit" 6

case_dir
pr_commits "$OLD@2020-01-01T00:00:30Z" "$SHA@2020-01-01T00:04:00Z"
jq -n --arg o "$OLD" --arg s "$SHA" --arg maj "$CR_MAJOR" --arg min "$CR_MINOR" \
  '[{id: 201, user: {login: "coderabbitai[bot]"}, commit_id: $o, original_commit_id: $o, created_at: "2020-01-01T00:01:00Z", body: $maj},
    {id: 202, pull_request_review_id: 9, user: {login: "coderabbitai[bot]"}, commit_id: $s, original_commit_id: $s, created_at: "2020-01-01T00:05:00Z", body: $min}]' > "$dir/pr-comments.json"
jq -n --arg s "$SHA" '[{id: 9, user: {login: "coderabbitai[bot]"}, commit_id: $s, state: "DISMISSED", submitted_at: "2020-01-01T00:05:00Z", body: "Actionable comments posted: 1"}]' > "$dir/pr-reviews.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "a Minor inline comment of a dismissed review does not clear a Major" 6
jq '.[0].state = "COMMENTED"' "$dir/pr-reviews.json" > "$dir/reviews" && mv "$dir/reviews" "$dir/pr-reviews.json"
clean_bots
expect_exit "the same review once completed clears the Major" 0

case_dir
pr_commits "$OLD@2020-01-01T00:00:30Z" "$SHA@2020-01-01T00:04:00Z"
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
jq -n --arg s "$SHA" '[{id: 9, user: {login: "coderabbitai[bot]"}, commit_id: $s, state: "COMMENTED", submitted_at: "2020-01-01T00:05:00Z", body: ""}]' > "$dir/pr-reviews.json"
jq -n --arg s "$SHA" '{id: 202, in_reply_to_id: 201, pull_request_review_id: 9, user: {login: "coderabbitai[bot]"}, commit_id: $s, original_commit_id: $s, created_at: "2020-01-01T00:05:00Z", body: "Thanks for the fix."}' |
  jq -s --slurpfile c "$dir/pr-comments.json" '$c[0] + .' > "$dir/comments" && mv "$dir/comments" "$dir/pr-comments.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
clean_bots
expect_exit "a CodeRabbit reply in a thread does not clear a Major" 6
jq -n --arg s "$SHA" '[{user: {login: "coderabbitai[bot]"}, commit_id: $s, state: "COMMENTED", submitted_at: "2020-01-01T00:05:00Z", body: ""}]' > "$dir/pr-reviews.json"
clean_bots
expect_exit "an empty review without an id does not match an inline comment without a review id" 6

case_dir
jq -n --arg s "$SHA" '[{user: {login: "coderabbitai[bot]"}, commit_id: $s, state: "DISMISSED", submitted_at: "2020-01-01T00:05:00Z", body: "Actionable comments posted: 0"}]' > "$dir/pr-reviews.json"
response OPEN $SHA '[]' "$BUILD" "$LIMITED_CR" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_in "a dismissed review leaves the first review owed" out "coderabbit fallback candidate: $SHA"

# A request waits only on an answer for this head, and only from after this head's commit.
case_dir
pr_commits "$OLD@2020-01-01T00:00:30Z" "$MID@2020-01-01T00:01:30Z" "$SHA@2020-01-01T00:04:00Z"
cr_inline "$MID" 2020-01-01T00:02:00Z "$CR_MAJOR"
{ request 2020-01-01T00:05:00Z; summary_limit "$OLD" 2020-01-01T00:06:30Z; } | jq -s . > "$dir/pr-issue-comments.json"
cr_review pr-reviews.json "$OLD" 2020-01-01T00:06:00Z APPROVED "LGTM"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "a request answered only for other commits still waits" 0
expect_count "a request answered only for other commits is never posted again" gh.log "pr comment" 0
request 2020-01-01T00:03:00Z | jq -s . > "$dir/pr-issue-comments.json"
rm "$dir/polls" "$dir/gh.log"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "a request from before this head's commit does not block this head" 0
expect_count "a request from before this head's commit leaves one post for this head" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1

# A completed CodeRabbit check on an earlier commit still counts after a push.
case_dir
pr_commits "$OLD@2020-01-01T00:00:30Z" "$MID@2020-01-01T00:02:30Z" "$SHA@2020-01-01T00:04:00Z"
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
response OPEN $SHA '[]' "$BUILD" | jq --arg m "$MID" --argjson cr "$(check_run CodeRabbit COMPLETED SUCCESS "" 2020-01-01T00:03:00Z)" \
  '.data.repository.pullRequest.commits = {nodes: [{commit: {oid: $m, statusCheckRollup: {contexts: {nodes: [$cr]}}}}]}' > "$dir/1.json"
clean_bots
expect_exit "a completed check of a later commit with no review object clears an older Major" 0
response OPEN $SHA '[]' "$BUILD" | jq --arg m "$MID" --argjson cr "$(check_run CodeRabbit COMPLETED SUCCESS "" 2020-01-01T00:03:00Z github-actions)" \
  '.data.repository.pullRequest.commits = {nodes: [{commit: {oid: $m, statusCheckRollup: {contexts: {nodes: [$cr]}}}}]}' > "$dir/1.json"
clean_bots
expect_exit "a check named CodeRabbit from another app on an earlier commit clears nothing" 6

case_dir
response OPEN $SHA '[]' "$BUILD" "$LIMITED_CR" | jq --arg o "$OLD" --argjson cr "$(status CodeRabbit SUCCESS "Review completed" 2020-01-01T00:03:00Z)" \
  '.data.repository.pullRequest.commits = {nodes: [{commit: {oid: $o, statusCheckRollup: {contexts: {nodes: [$cr]}}}}]}' > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a rate limit after a check-only review of an earlier commit settles" 0
expect_count "a check-only review of an earlier commit rules out the candidate" out "coderabbit fallback candidate" 0

# Only a line that is exactly the marker opens a notice, even after a quoted one.
case_dir
{ summary_limit "$OLD" 2020-01-01T00:06:00Z "coderabbitai[bot]" "> "; summary_limit "$SHA"; } | jq -s '[{user: .[0].user, created_at: .[0].created_at, updated_at: .[1].updated_at, body: (.[0].body + "\n\n" + .[1].body)}]' > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" "$SKIPPED_CR" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a notice after a quoted one in the same comment is read" 6
expect_in "the notice after a quoted one names this head" out "coderabbit rate-limited: Review limit reached on ${SHA:0:7}"

# A CodeRabbit check completed before this pull request existed belongs to another pull request.
case_dir
PR_CREATED=2020-01-01T00:04:00Z response OPEN $SHA '[]' "$BUILD" "$LIMITED_CR" | jq --arg o "$OLD" --argjson cr "$(status CodeRabbit SUCCESS "Review completed" 2020-01-01T00:03:00Z)" \
  '.data.repository.pullRequest.commits = {nodes: [{commit: {oid: $o, statusCheckRollup: {contexts: {nodes: [$cr]}}}}]}' > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a check completed before the pull request was created does not settle the first review" 6
expect_in "a check from before the pull request leaves the first review owed" out "coderabbit fallback candidate: $SHA"
response OPEN $SHA '[]' "$BUILD" "$LIMITED_CR" | jq --arg o "$OLD" --argjson cr "$(status CodeRabbit SUCCESS "Review completed" 2020-01-01T00:03:00Z)" \
  'del(.data.repository.pullRequest.createdAt) | .data.repository.pullRequest.commits = {nodes: [{commit: {oid: $o, statusCheckRollup: {contexts: {nodes: [$cr]}}}}]}' > "$dir/1.json"
rm "$dir/polls"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "with no creation time no check counts as a review" 6

# A rate-limited check run answers an earlier request, so --retry can still post once.
case_dir
request 2020-01-01T00:05:00Z | jq -s . > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited" 2020-01-01T00:06:00Z)" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/2.json"
run 7 $SHA --repo o/r --retry coderabbit --interval 0
expect_exit "a request answered by a rate-limited check run does not block --retry" 0
expect_count "a request answered by a rate-limited check run gets one retry" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1
response OPEN $SHA '[]' "$BUILD" "$(status CodeRabbit SUCCESS "Review rate limited" 2020-01-01T00:06:00Z)" > "$dir/1.json"
rm "$dir/polls" "$dir/gh.log"
run 7 $SHA --repo o/r --retry coderabbit --interval 0
expect_count "a request answered by a rate-limited status gets one retry" gh.log "pr comment 7 --repo o/r --body @coderabbitai review" 1
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited" 2020-01-01T00:06:00Z)" > "$dir/1.json"
request 2020-01-01T00:07:00Z | jq -s . > "$dir/pr-issue-comments.json"
rm "$dir/polls" "$dir/gh.log"
run 7 $SHA --repo o/r --retry coderabbit --interval 0
expect_exit "a request after the rate-limited check run is waited on" 0
expect_count "a request after the rate-limited check run is never posted twice" gh.log "pr comment" 0

# The deadline retry line reads the summary again, since CodeRabbit edits it to a later reset.
# The start and the first poll read the history before the deadline read, which is the third.
case_dir
cr_inline "$OLD" 2020-01-01T00:01:00Z "$CR_MAJOR"
summary_limit "$SHA" 2099-01-01T01:00:00Z | jq -s . > "$dir/pr-issue-comments.json"
summary_limit "$SHA" 2099-01-01T00:00:00Z | jq -s . > "$dir/read1.pr-issue-comments.json"
cp "$dir/read1.pr-issue-comments.json" "$dir/read2.pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" "$SKIPPED_CR" > "$dir/1.json"
run 7 $SHA --repo o/r --retry coderabbit --interval 0 --deadline 0
expect_exit "a retry held past the deadline by an edited summary exits 4" 4
expect_in "the deadline retry line names the reset the summary names now" out "coderabbit retry: 2099-01-01T01:38:00Z"
echo null > "$dir/pr-reviews.json"
echo '[]' > "$dir/read1.pr-reviews.json"
cp "$dir/read1.pr-reviews.json" "$dir/read2.pr-reviews.json"
rm "$dir/polls" "$dir"/reads.*
run 7 $SHA --repo o/r --retry coderabbit --interval 0 --deadline 0
expect_exit "a failed read at the deadline still exits 4" 4
expect_count "a failed read at the deadline prints no retry line" out "coderabbit retry:" 0

# A CodeRabbit report on the head from before the pull request opened settles nothing.
case_dir
PR_CREATED=2020-01-01T00:06:00Z response OPEN $SHA '[]' "$BUILD" "$CR_DONE" > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0 --deadline 0
expect_exit "a CodeRabbit status from before the pull request does not settle it" 4
PR_CREATED=2020-01-01T00:06:00Z response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED SUCCESS)" > "$dir/1.json"
rm "$dir/polls"
run 7 $SHA --repo o/r --bot coderabbit --interval 0 --deadline 0
expect_exit "a CodeRabbit check run from before the pull request does not settle it" 4
PR_CREATED=2020-01-01T00:06:00Z response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED SUCCESS "" 2020-01-01T00:07:00Z)" > "$dir/1.json"
rm "$dir/polls"
run 7 $SHA --repo o/r --bot coderabbit --interval 0 --deadline 0
expect_exit "a CodeRabbit check run after the pull request opened settles it" 0

# The pull request is read again right before a re-request, since the comment names no commit.
case_dir
finding pr-comments.json "coderabbitai[bot]" "$CR_MAJOR"
response OPEN $SHA '[]' "$BUILD" "$SKIPPED_CR" > "$dir/1.json"
echo "OPEN $OLD" > "$dir/pr-view.txt"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "a head that moved during the history read exits 3" 3
expect_count "a head that moved during the history read posts nothing" gh.log "pr comment" 0
echo "CLOSED $SHA" > "$dir/pr-view.txt"
rm "$dir/polls" "$dir/gh.log"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0
expect_exit "a pull request closed during the history read exits 7" 7
expect_count "a pull request closed during the history read posts nothing" gh.log "pr comment" 0

# --rerequest posts only while CodeRabbit still owes the fix review.
case_dir
finding 0.pr-comments.json "coderabbitai[bot]" "$CR_MAJOR"
response OPEN $SHA '[]' "$BUILD" "$SKIPPED_CR" > "$dir/1.json"
run 7 $SHA --repo o/r --rerequest coderabbit --interval 0 --deadline 0
expect_exit "a --rerequest whose Major is gone before the post waits" 4
expect_count "a --rerequest whose Major is gone before the post posts nothing" gh.log "pr comment" 0

# A review that lands while CI runs, with the same notice, is read before the candidate line.
case_dir
echo '[]' > "$dir/1.pr-reviews.json"
cr_review pr-reviews.json "$OLD" 2020-01-01T00:02:00Z COMMENTED "$CR_MINOR"
response OPEN $SHA '[]' "$(check_run build IN_PROGRESS)" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" > "$dir/1.json"
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" > "$dir/2.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a review read before the candidate line settles CodeRabbit" 0
expect_count "a review read before the candidate line rules out the candidate" out "coderabbit fallback candidate" 0

# A pull request over 100 commits names no candidate, since the poll reads the checks of the last 100.
case_dir
response OPEN $SHA '[]' "$BUILD" "$(check_run CodeRabbit COMPLETED NEUTRAL "Review rate limited")" |
  jq '.data.repository.pullRequest.commits = {totalCount: 101, nodes: []}' > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0
expect_exit "a rate limit on a pull request over 100 commits exits 6" 6
expect_count "a pull request over 100 commits names no fallback candidate" out "coderabbit fallback candidate" 0

# A CodeRabbit that owes no review is settled, not silent.
case_dir
workflow ci.yml $'on:\n  pull_request:'
cr_review pr-reviews.json "$OLD" 2020-01-01T00:02:00Z COMMENTED "$CR_MINOR"
SUITES='[]' response OPEN $SHA '[]' > "$dir/1.json"
run 7 $SHA --repo o/r --bot coderabbit --interval 0 --silent-after 0 --deadline 1
expect_exit "a CodeRabbit that owes no review is never named silent" 4
expect_in "the deadline names the missing checks instead" out "still pending: no checks registered"

[ "$failures" = 0 ]
