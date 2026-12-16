#!/usr/bin/env bash
# history.sh - check which CodeRabbit review history clears a Major, answers a request, or names a fallback candidate.
# shellcheck source=bin/test-watch-lib.sh
. "$(dirname "$0")/../test-watch-lib.sh"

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
