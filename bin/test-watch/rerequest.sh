#!/usr/bin/env bash
# rerequest.sh - check slow polls, --rerequest, bot notices, and CI check suites.
# shellcheck source=bin/test-watch-lib.sh
. "$(dirname "$0")/../test-watch-lib.sh"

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

[ "$failures" = 0 ]
