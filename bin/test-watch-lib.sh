# shellcheck shell=bash disable=SC2034 # the groups that source this file use its variables.
# test-watch-lib.sh - the setup and helpers that the skills/babysit/watch.sh test
# groups in bin/test-watch/ source. It holds a fake gh that replays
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
set -euo pipefail
export WATCH_GRACE=0

WATCH="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/skills/babysit/watch.sh"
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

# The helpers and fixtures below came from between the cases of the original single file.
# marked_pr <head>: a passing poll of a pull request whose body asks for a review of its head.
marked_pr() {
  response OPEN "$1" '[]' "$BUILD" | jq '.data.repository.pullRequest.body = "<!-- coderabbit:require-head-review -->"'
}
# fable and astra are two low-risk recommendations for the head.
# fallback <recommendation>...: the final check with the CodeRabbit fallback.
fable="fable:high:$SHA:low:merge"
astra="astra:high:$SHA:low:merge"
fallback() { run 7 $SHA --repo o/r --no-grace --coderabbit-fallback "$@"; }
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
CR_SKIPPED=$(status CodeRabbit SUCCESS "Review skipped: 574 files exceed the limit of 150")
CI_QUEUED="[$(suite github-actions QUEUED CI)]"
CI_RUNNING="[$(suite github-actions IN_PROGRESS CI)]"
CI_DONE="[$(suite github-actions COMPLETED CI)]"
# workflow <file> <text>: a workflow file on the base branch.
workflow() { mkdir -p "$dir/workflows"; printf '%s\n' "$2" > "$dir/workflows/$1"; }
# clean_head_review: a clean CodeRabbit review of the head, later than every finding a case writes.
clean_head_review() { jq -n --arg s "$SHA" '[{user: {login: "coderabbitai[bot]"}, commit_id: $s, state: "COMMENTED", submitted_at: "2020-01-01T00:09:00Z", body: "Nitpicks only."}]' > "$dir/pr-reviews.json"; }
# thread <id> <resolved>: one thread page whose first comment is <id>.
thread() { jq -nc --argjson id "$1" --argjson r "$2" '{data: {repository: {pullRequest: {reviewThreads: {nodes: [{isResolved: $r, comments: {nodes: [{databaseId: $id}]}}]}}}}}'; }
# moved_major <original_commit_id>: CodeRabbit comment 101 now on the head, posted on <original_commit_id>.
# A clean review of the head follows it, so only the comment's own thread decides.
moved_major() {
  jq -n --arg s "$SHA" --arg o "$1" --arg b "$CR_MAJOR" '[{id: 101, user: {login: "coderabbitai[bot]"}, commit_id: $s, original_commit_id: $o, created_at: "2020-01-01T00:01:00Z", body: ($b + "\n\nFixed later.")}]' > "$dir/pr-comments.json"
  clean_head_review
}
# clean_bots: the final check that needs clean bot reviews.
clean_bots() { run 7 $SHA --repo o/r --interval 0 --deadline 5 --no-grace --require-clean-bots; }
