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
all=$(printf '%s\n' "$line" | sed 's/ && /\n/g')

every=$(for i in 0 1 2; do printf '%s\n' "$line" | bash "$SHARD" "$i" 3; done | sort)
check "three shards together hold every command once" "$every" "$(printf '%s\n' "$all" | sort)"
check "shard 1 of 3 takes every third command from the second" \
  "$(printf '%s\n' "$line" | bash "$SHARD" 1 3)" "$(printf '%s\n' 'b.sh x' 'e.sh')"
check "one shard runs the whole line in order" "$(printf '%s\n' "$line" | bash "$SHARD" 0 1)" "$all"
check "a shard past the last command is empty" "$(printf '%s\n' 'a.sh && b.sh' | bash "$SHARD" 3 4)" ""

for args in "1 1" "x 2" "0 0" "-1 2" "0"; do
  got=0
  # shellcheck disable=SC2086 # the arguments are split on purpose
  echo a.sh | bash "$SHARD" $args >/dev/null 2>&1 || got=$?
  check "refuses the arguments '$args'" "$got" 2
done

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
