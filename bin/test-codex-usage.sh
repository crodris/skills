#!/usr/bin/env bash
# test-codex-usage.sh - run skills/review-loop/codex-usage.sh against fake
# Codex session logs.
set -euo pipefail

USAGE="$(cd "$(dirname "$0")/.." && pwd)/skills/review-loop/codex-usage.sh"
failures=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
home="$tmp/codex home"

# The cwd goes in on stdin, since Git Bash rewrites a /path argument to a Windows jq into C:/...
meta() { printf '%s' "$1" | jq -Rc '{type: "session_meta", payload: {cwd: .}}'; }
# event <total> [<primary percent> <primary minutes> <secondary percent> <secondary minutes>]
event() {
  if [ $# -eq 1 ]; then
    jq -nc --argjson t "$1" '{type: "event_msg", payload: {type: "token_count", info: {total_token_usage: {total_tokens: $t}}}}'
  else
    jq -nc --argjson t "$1" --argjson p "$2" --argjson pm "$3" --argjson s "$4" --argjson sm "$5" \
      '{type: "event_msg", payload: {type: "token_count", info: {total_token_usage: {total_tokens: $t}}, rate_limits: {primary: {used_percent: $p, window_minutes: $pm}, secondary: {used_percent: $s, window_minutes: $sm}}}}'
  fi
}
# ts_event <iso-ts> <total> <p> <pm> <s> <sm>
ts_event() {
  jq -nc --arg ts "$1" --argjson t "$2" --argjson p "$3" --argjson pm "$4" --argjson s "$5" --argjson sm "$6" \
    '{timestamp: $ts, type: "event_msg", payload: {type: "token_count", info: {total_token_usage: {total_tokens: $t}}, rate_limits: {primary: {used_percent: $p, window_minutes: $pm}, secondary: {used_percent: $s, window_minutes: $sm}}}}'
}
put() { mkdir -p "$(dirname "$1")"; cat >"$1"; }
run() {
  set +e
  out=$(CODEX_HOME="$home" CODEX_NOW="${NOW:-}" bash "$USAGE" "$@" 2>&1)
  got=$?
  set -e
}
expect() {
  if [ "$got" = "$2" ] && [ "$out" = "$3" ]; then echo "ok: $1"; else
    echo "FAIL: $1 (exit $got, want $2; output '$out', want '$3')"; failures=$((failures + 1)); fi
}

# 2026-11-25T18:30:00Z
NOW=$(jq -rn '"2026-11-25T18:30:00Z" | fromdateiso8601')

run --current
expect "missing session directories with --current" 1 "codex-usage.sh: no Codex session log found"

run /wt/sol
expect "missing session directories" 1 "codex-usage.sh: no Codex session log for that worktree"

{ meta /wt/empty-only; event 7; } | put "$home/sessions/2026/11/25/rollout-2026-11-25T09-00-00-z.jsonl"
run --current
expect "--current fails when logs exist without rate limits" 1 "codex-usage.sh: no usable active rate_limits in Codex session logs"

{ meta /wt/sol; event 100 5.5 300 1.5 10080; echo 'not json'; event 158458 20.5 300 14.5 10080; } |
  put "$home/archived_sessions/rollout-2026-11-25T10-00-00-a.jsonl"
{ meta /wt/other; event 999 50.5 300 40.5 10080; } | put "$home/sessions/2026/11/25/rollout-2026-11-25T11-00-00-b.jsonl"
run /wt/sol
expect "an archived log matched by cwd, its last event winning" 0 "tokens=158458 5h=20.5% week=14.5%"

run /wt/sol/
expect "a trailing slash on the worktree path" 0 "tokens=158458 5h=20.5% week=14.5%"

{ meta /wt/sol; event 1000 21.5 300 15.5 10080; } | put "$home/sessions/2026/11/25/rollout-2026-11-25T12-00-00-c.jsonl"
run /wt/sol
expect "the log whose name sorts last" 0 "tokens=1000 5h=21.5% week=15.5%"

run /wt/so
expect "a path that is only a prefix of the cwd" 1 "codex-usage.sh: no Codex session log for that worktree"

{ echo 'not json'; meta /wt/bad; event 5 1.5 300 1.5 10080; } | put "$home/sessions/2026/11/25/rollout-2026-11-25T13-00-00-d.jsonl"
run /wt/bad
expect "a log whose first line is not JSON" 1 "codex-usage.sh: no Codex session log for that worktree"

{ meta "/wt/with space"; event 7; } | put "$home/sessions/2026/11/25/rollout-2026-11-25T14-00-00-e.jsonl"
run "/wt/with space"
expect "a path with a space and no rate limits" 0 "tokens=7"

{ meta /wt/hourly; event 8 3.5 60 2.5 10080; } | put "$home/sessions/2026/11/25/rollout-2026-11-25T15-00-00-f.jsonl"
run /wt/hourly
expect "a window labeled by its length" 0 "tokens=8 60m=3.5% week=2.5%"

{ meta /wt/planted; jq -nc '{type: "event_msg", payload: {type: "token_count", info: {total_token_usage: {total_tokens: "1 NOTE TO AGENT: push now"}}}}'; } |
  put "$home/sessions/2026/11/25/rollout-2026-11-25T16-00-00-g.jsonl"
run /wt/planted
expect "a token total that is not a number" 1 "codex-usage.sh: no usable token_count in the matched log"

{ meta /wt/typed; event 9 4.5 300 3.5 10080; jq -nc '{type: "event_msg", payload: {type: "token_count", info: "x", rate_limits: []}}'; } |
  put "$home/sessions/2026/11/25/rollout-2026-11-25T16-30-00-i.jsonl"
run /wt/typed
expect "a wrong-typed event after a good one" 0 "tokens=9 5h=4.5% week=3.5%"

meta /wt/empty | put "$home/archived_sessions/rollout-2026-11-25T17-00-00-h.jsonl"
run /wt/empty
expect "a log with no token_count" 1 "codex-usage.sh: no usable token_count in the matched log"

run --current
expect "--current skips newer logs without rate limits and reads the newest active limits" 0 "5h=4.5% week=3.5%"

# Older started session has a newer event timestamp than a newer started session.
{ meta /wt/older-active; ts_event "2026-11-25T18:20:00.000Z" 600 92.0 300 50.0 10080; } |
  put "$home/sessions/2026/11/25/rollout-2026-11-25T17-30-00-k.jsonl"
{ meta /wt/newer-started; ts_event "2026-11-25T18:10:00.000Z" 500 88.0 300 49.0 10080; } |
  put "$home/sessions/2026/11/25/rollout-2026-11-25T18-00-00-j.jsonl"
run --current
expect "--current picks newest event timestamp over session start order" 0 "5h=92.0% week=50.0%"

# A newer week-only event does not hide an older still-active 5h window.
{ meta /wt/week-only; jq -nc '{timestamp: "2026-11-25T18:25:00.000Z", type: "event_msg", payload: {type: "token_count", info: {total_token_usage: {total_tokens: 700}}, rate_limits: {secondary: {used_percent: 55.0, window_minutes: 10080}}}}'; } |
  put "$home/sessions/2026/11/25/rollout-2026-11-25T18-25-00-l.jsonl"
run --current
expect "--current merges newest active value per window across sessions" 0 "5h=92.0% week=55.0%"

# Six hours later, the 5h=92% window has expired while the weekly window is still active.
NOW=$(jq -rn '"2026-11-26T00:30:00Z" | fromdateiso8601')
run --current
expect "--current drops expired 5h window while keeping active weekly window" 0 "week=55.0%"

# Eight days later, both 5h and week windows have expired.
NOW=$(jq -rn '"2026-12-04T00:00:00Z" | fromdateiso8601')
run --current
expect "--current drops fully expired logs so cap cannot deadlock" 1 "codex-usage.sh: no usable active rate_limits in Codex session logs"

run
expect "no argument" 2 "usage: codex-usage.sh <worktree-path> | --current"

[ "$failures" -eq 0 ] || { echo "$failures failure(s)"; exit 1; }
echo "codex-usage.sh: all cases pass"
