#!/usr/bin/env bash
# retry.sh - check rate limits, --retry, and re-requests of an owed CodeRabbit review.
# shellcheck source=bin/test-watch-lib.sh
. "$(dirname "$0")/../test-watch-lib.sh"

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

[ "$failures" = 0 ]
