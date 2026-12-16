#!/usr/bin/env bash
# test-verify-shard.sh - check that bin/verify-shard.sh puts every command of a verify
# line in exactly one shard, and refuses a bad index or count, and that the Windows
# shards of this repository's own verify line run every command and test group once.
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

# The configured pipeline: the verify line in .full-send/config.md runs each watch.sh
# test group in bin/test-watch/ once, each slow command gets a Windows shard of its own,
# and no shard is idle. The shard count is the size of the Windows job's matrix.
# TEST_VERIFY_SHARD_ROOT points these checks at a fixture repository instead.
root=${TEST_VERIFY_SHARD_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}
verify=$(awk 'sub(/^verify: */, "") { sub(/[[:space:]]+#.*$/, ""); print }' "$root/.full-send/config.md")
shard_count() {
  awk '/^ +shard: \[/ { sub(/#.*/, ""); count += gsub(/[0-9]+/, "&") } END { print count + 0 }'
}
check "a number in a matrix comment adds no shard" "$(shard_count <<< '  shard: [1, 2] # add 3 later')" 2
check "a workflow without a matrix has no shards" "$(shard_count <<< 'jobs:')" 0
shards=$(shard_count < "$root/.github/workflows/frontmatter.yml" || echo 0)
groups=$(cd "$root" && shopt -s nullglob && printf '%s\n' bin/test-watch/*.sh | sort)
slow=$(printf '%s\n' "$groups" bin/scan-skills.sh bin/test-land.sh)
cmds=$(bash "$SHARD" 0 1 <<< "$verify")

check "bin/test-watch/ holds test groups that each have a case" \
  "$([ -n "$groups" ] || echo none; for g in $groups; do grep -q '^case_dir' "$root/$g" || echo "$g"; done)" ""
check "the verify line runs each test group once, and not bin/test-watch.sh" \
  "$(grep '^bin/test-watch' <<< "$cmds" | sort)" "$groups"
check "no verify command runs twice" "$(sort <<< "$cmds" | uniq -d)" ""

placed='' crowded='' idle=''
for ((i = 0; i < shards; i++)); do
  shard=$(bash "$SHARD" "$i" "$shards" <<< "$verify")
  [ -n "$shard" ] || idle+="$((i + 1)) "
  mine=$(grep -xF -- "$slow" <<< "$shard" || true)
  placed+="$mine"$'\n'
  [ "$(wc -l <<< "$mine")" -le 1 ] || crowded+="shard $((i + 1)): ${mine//$'\n'/ } "
done
check "the Windows shards hold each slow command once" "$(grep -v '^$' <<< "$placed" | sort)" "$(sort <<< "$slow")"
check "no Windows shard runs two slow commands" "$crowded" ""
check "every Windows shard has a command" "$idle" ""

# A workflow with no readable shard matrix reaches the checks and fails one by name.
if [ -z "${TEST_VERIFY_SHARD_ROOT:-}" ]; then
  fixture=$(mktemp -d)
  trap 'rm -rf "$fixture"' EXIT
  mkdir -p "$fixture/.full-send" "$fixture/.github/workflows" "$fixture/bin"
  cp "$root/.full-send/config.md" "$fixture/.full-send/"
  cp -R "$root/bin/test-watch" "$fixture/bin/"
  got=0
  out=$(TEST_VERIFY_SHARD_ROOT="$fixture" bash "$0" 2>&1) || got=$?
  check "a missing shard matrix exits 1" "$got" 1
  check "a missing shard matrix fails the slow-command check by name" \
    "$(grep -c '^FAIL: the Windows shards hold each slow command once$' <<< "$out")" 1
fi

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
