#!/usr/bin/env bash
# codex-usage.sh - print the token use and Codex plan usage of the Codex
# session that ran in one worktree, or the latest active Codex rate-limit usage
# across all sessions with --current.
#
# usage: codex-usage.sh <worktree-path>
#        codex-usage.sh --current
#
# Reads Codex's own session logs under $CODEX_HOME (default ~/.codex), in
# sessions/ and archived_sessions/.
# With <worktree-path>, a log belongs to the worktree when its first line is a
# session_meta record whose cwd equals <worktree-path>, with a trailing slash
# ignored. With several, the one whose file name sorts last wins, since Codex
# names each log rollout-<start time>-<id>.jsonl. Prints one line from that
# log's last token_count event that carries a numeric token total:
#
#   tokens=<total> 5h=<percent>% week=<percent>%
#
# With --current, reads every rollout log, selects the newest active value per
# window label by event timestamp across all sessions (falling back to the
# rollout filename timestamp), drops any window whose resets_at (or event
# timestamp plus window_minutes) is at or before the current time (override
# with CODEX_NOW for tests), and prints:
#
#   5h=<percent>% week=<percent>%
#
# Each rate-limit window is labeled by its length: 5h for 300 minutes, week for
# 10080 minutes, and <minutes>m for any other. A window with no numeric percent
# or no numeric length is left out, so a worktree log with no rate limits prints
# tokens=<total> alone. A line that is not JSON, or an event whose fields have
# the wrong type, is skipped. The percents are read when the session ended, so
# other Codex sessions running at the same time count toward them too.
#
# | Exit | Meaning                                                        |
# | ---- | -------------------------------------------------------------- |
# | 0    | printed the usage line                                         |
# | 1    | no matching log, or no usable active token_count / rate limits |
# | 2    | usage error, or jq missing                                     |
set -euo pipefail

[ $# -eq 1 ] && [ -n "$1" ] || { echo "usage: codex-usage.sh <worktree-path> | --current" >&2; exit 2; }
command -v jq >/dev/null || { echo "codex-usage.sh: jq is required" >&2; exit 2; }
home=${CODEX_HOME:-$HOME/.codex}

if [ "$1" = "--current" ]; then
  now=${CODEX_NOW:-$(date +%s)}
  [[ $now =~ ^[0-9]+$ ]] || { echo "codex-usage.sh: CODEX_NOW must be epoch seconds" >&2; exit 2; }
  found=0
  rows=""
  while IFS= read -r -d '' log; do
    found=1
    base=$(basename "$log")
    file_ts=0
    if [[ $base =~ ^rollout-([0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2})-([0-9]{2})-([0-9]{2}) ]]; then
      iso="${BASH_REMATCH[1]}:${BASH_REMATCH[2]}:${BASH_REMATCH[3]}Z"
      file_ts=$(jq -rn --arg s "$iso" 'try ($s | fromdateiso8601) catch 0' 2>/dev/null) || file_ts=0
    fi
    out=$(jq -R -r --argjson now "$now" --argjson fallback "$file_ts" --arg name "$base" '
      def window: if .window_minutes == 300 then "5h" elif .window_minutes == 10080 then "week" else "\(.window_minutes)m" end;
      def parse_ts: if type == "string" then (try (sub("\\.[0-9]+"; "") | fromdateiso8601) catch 0) else 0 end;
      def active($ts):
        if (.resets_at | type) == "number" then .resets_at > $now
        elif $ts > 0 then ($ts + (.window_minutes * 60)) > $now
        else false end;
      try (
        fromjson
        | select(.type == "event_msg" and .payload.type == "token_count")
        | ((.timestamp | parse_ts) | if . > 0 then . else $fallback end) as $ts
        | (.payload.rate_limits | objects) | .primary, .secondary
        | objects
        | select((.used_percent | type) == "number" and (.window_minutes | type) == "number")
        | select(active($ts))
        | "\($ts)\t\($name)\t\(.window_minutes)\t\(window)=\(.used_percent)%"
      ) catch empty' "$log" 2>/dev/null) || true
    [ -z "$out" ] || rows+="$out"$'\n'
  done < <(find "$home/sessions" "$home/archived_sessions" -name 'rollout-*.jsonl' -type f -print0 2>/dev/null || true)

  [ "$found" -eq 1 ] || { echo "codex-usage.sh: no Codex session log found" >&2; exit 1; }
  line=$(printf '%s' "$rows" | awk -F'\t' '
    NF == 4 {
      mins = $3 + 0
      ts = $1 + 0
      name = $2
      if (!(mins in best_ts) || ts > best_ts[mins] || (ts == best_ts[mins] && name >= best_name[mins])) {
        best_ts[mins] = ts
        best_name[mins] = name
        best_val[mins] = $4
      }
    }
    END {
      for (m in best_val) printf "%d\t%s\n", m, best_val[m]
    }' | LC_ALL=C sort -t $'\t' -k1,1n | cut -f 2 | paste -sd ' ' -)
  [[ $line =~ ^[0-9a-z]+=[0-9.]+%(\ [0-9a-z]+=[0-9.]+%)*$ ]] || {
    echo "codex-usage.sh: no usable active rate_limits in Codex session logs" >&2
    exit 1
  }
  printf '%s\n' "$line"
  exit 0
fi

want=${1%/}
matches=""
while IFS= read -r -d '' log; do
  cwd=$({ head -n 1 "$log" | jq -R -r 'try (fromjson | select(.type == "session_meta") | .payload.cwd | strings) catch empty'; } 2>/dev/null) || continue
  [ "${cwd%/}" = "$want" ] || continue
  matches+="$(basename "$log")"$'\t'"$log"$'\n'
done < <(find "$home/sessions" "$home/archived_sessions" -name 'rollout-*.jsonl' -type f -print0 2>/dev/null || true)

[ -n "$matches" ] || { echo "codex-usage.sh: no Codex session log for that worktree" >&2; exit 1; }
newest=$(printf '%s' "$matches" | LC_ALL=C sort | tail -n 1 | cut -f 2)

line=$(jq -R -r '
  def window: if .window_minutes == 300 then "5h" elif .window_minutes == 10080 then "week" else "\(.window_minutes)m" end;
  try (
    fromjson
    | select(.type == "event_msg" and .payload.type == "token_count")
    | select((.payload.info.total_token_usage.total_tokens | type) == "number")
    | "tokens=\(.payload.info.total_token_usage.total_tokens)"
      + ([(.payload.rate_limits | objects) | .primary, .secondary
          | objects | select((.used_percent | type) == "number" and (.window_minutes | type) == "number")
          | " \(window)=\(.used_percent)%"] | join(""))
  ) catch empty' "$newest" 2>/dev/null | tail -n 1)

# Only digits, labels, and percents reach the caller, whatever a log holds.
[[ $line =~ ^tokens=[0-9]+(\ [0-9a-z]+=[0-9.]+%)*$ ]] || {
  echo "codex-usage.sh: no usable token_count in the matched log" >&2
  exit 1
}
printf '%s\n' "$line"
