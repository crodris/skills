#!/usr/bin/env bash
# clean-bots.sh - check the watch log, a jq that writes CRLF, --no-grace, and --require-clean-bots.
# shellcheck source=bin/test-watch-lib.sh
. "$(dirname "$0")/../test-watch-lib.sh"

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

# A pull request CodeRabbit never touched needs no node to read its history.
mkdir "$tmp/nonode"
printf '#!/usr/bin/env bash\nexit 1\n' > "$tmp/nonode/node"
chmod +x "$tmp/nonode/node"
case_dir
jq -n '[{user: {login: "crodris"}, created_at: "2020-01-01T00:03:00Z", body: "Looks good."}]' > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
PATH="$tmp/nonode:$PATH" clean_bots
expect_exit "--require-clean-bots passes a pull request CodeRabbit never touched without running node" 0
marked_pr "$SHA" > "$dir/1.json"
PATH="$tmp/nonode:$PATH" clean_bots
expect_exit "a marked pull request CodeRabbit never touched still owes its first review without node" 6
echo '{}' > "$dir/pr-issue-comments.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
PATH="$tmp/nonode:$PATH" clean_bots
expect_exit "a malformed comments page still goes to coderabbit.ts and fails" 5
echo '[]' > "$dir/pr-issue-comments.json"
echo '{}' > "$dir/pr-commits.json"
response OPEN $SHA '[]' "$BUILD" > "$dir/1.json"
PATH="$tmp/nonode:$PATH" clean_bots
expect_exit "a malformed commits page still goes to coderabbit.ts and fails" 5

# CR_UNTOUCHED must stay what coderabbit.ts answers for an empty history.
want=$(sed -n "s/^CR_UNTOUCHED='\(.*\)'$/\1/p" "$WATCH")
got=$(jq -nc --arg h "$SHA" '{head: $h, login: "coderabbitai", pattern: "x", reviews: [], comments: [], issueComments: [], commits: [], checks: [], limitChecks: []}' |
  node "$(dirname "$WATCH")/coderabbit.ts")
if [ -n "$want" ] && [ "$(jq -c . <<<"$got")" = "$(jq -c . <<<"$want")" ]; then
  echo "ok: CR_UNTOUCHED matches coderabbit.ts on an empty history"
else
  echo "FAIL: CR_UNTOUCHED ($want) differs from coderabbit.ts ($got)"; failures=$((failures + 1))
fi

[ "$failures" = 0 ]
