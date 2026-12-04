#!/usr/bin/env bash
# test-verify-shard.sh - check that bin/verify-shard.sh puts every command of a verify
# line in exactly one shard, and refuses a bad index or count.
set -euo pipefail

SHARD="$(cd "$(dirname "$0")" && pwd)/verify-shard.sh"
failures=0

check() {
  if [ "$2" = "$3" ]; then echo "ok: $1"; else
    echo "FAIL: $1"; printf '  got:  %s\n  want: %s\n' "$2" "$3"; failures=$((failures + 1)); fi
}

line='a.sh && b.sh x && c.sh && claude plugin validate --strict . && e.sh && f.sh && g.sh'
all=$(printf '%s\n' 'a.sh' 'b.sh x' 'c.sh' 'claude plugin validate --strict .' 'e.sh' 'f.sh' 'g.sh')

every=$(for i in 0 1 2; do bash "$SHARD" "$i" 3 <<< "$line"; done | sort)
check "three shards together hold every command once" "$every" "$(printf '%s\n' "$all" | sort)"
check "shard 1 of 3 takes every third command from the second" \
  "$(bash "$SHARD" 1 3 <<< "$line")" "$(printf '%s\n' 'b.sh x' 'e.sh')"
check "one shard runs the whole line in order" "$(bash "$SHARD" 0 1 <<< "$line")" "$all"
check "a shard past the last command is empty" "$(bash "$SHARD" 3 4 <<< 'a.sh && b.sh')" ""
check "an empty line outputs nothing" "$(bash "$SHARD" 0 4 <<< ''; printf .)" "."
check "strips a trailing carriage return" "$(bash "$SHARD" 1 2 <<< $'a.sh && b.sh\r')" "b.sh"

got=0
bash "$SHARD" 0 1 <<< 'true &&  && true' >/dev/null 2>&1 || got=$?
check "refuses a line bash cannot parse, such as an empty command" "$got" 2

for args in "1 1" "x 2" "0 0" "-1 2" "0"; do
  got=0
  # shellcheck disable=SC2086 # the arguments are split on purpose
  bash "$SHARD" $args </dev/null >/dev/null 2>&1 || got=$?
  check "refuses the arguments '$args'" "$got" 2
done

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
