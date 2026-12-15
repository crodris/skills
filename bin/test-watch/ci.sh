#!/usr/bin/env bash
# ci.sh - check pull request CI on the base, failed polls, silent bots, required checks, a moved base, and usage errors.
# shellcheck source=bin/test-watch-lib.sh
. "$(dirname "$0")/../test-watch-lib.sh"

# A SHA with no check run or status at all passes only when the base has no
# workflow that runs on pull requests.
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

[ "$failures" = 0 ]
