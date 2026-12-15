#!/usr/bin/env bash
# basics.sh - check the exit codes, CodeRabbit check runs, the fallback, and which reviews CodeRabbit owes.
# shellcheck source=bin/test-watch-lib.sh
. "$(dirname "$0")/../test-watch-lib.sh"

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

case_dir
marked_pr "$SHA" > "$dir/1.json"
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

[ "$failures" = 0 ]
