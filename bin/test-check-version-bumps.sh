#!/usr/bin/env bash
# test-check-version-bumps.sh - run bin/check-version-bumps.ts in a scratch git
# repository and check that it fails when a skill or mod changes with its
# plugin version unchanged, and passes when the version changes or when the
# change is outside every plugin.
set -euo pipefail

SCRIPT="$(cd "$(dirname "$0")" && pwd)/check-version-bumps.ts"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
failures=0

marketplace() {
  printf '{"plugins": [{"name": "kit", "version": "%s", "source": "./skills", "skills": ["./build"]}, {"name": "band", "version": "%s", "source": "./mods/band"}]}\n' "$1" "$2" > "$dir/.claude-plugin/marketplace.json"
}

commit() {
  git -C "$dir" add -A
  git -C "$dir" -c user.name=t -c user.email=t@t commit -q -m "$1"
}

git -C "$dir" init -q -b main
mkdir -p "$dir/.claude-plugin" "$dir/skills/build" "$dir/mods/band"
marketplace 1.0.0 0.1.0
printf 'Build.\n' > "$dir/skills/build/SKILL.md"
printf 'Band.\n' > "$dir/mods/band/hook.ts"
printf 'Readme.\n' > "$dir/README.md"
commit base

branch() { git -C "$dir" checkout -q -B change main; }

expect() {
  name=$1 want=$2 got=0
  commit change
  out=$(cd "$dir" && node "$SCRIPT" main 2>&1) || got=$?
  if [ "$got" = "$want" ]; then echo "ok: $name"; else echo "FAIL: $name (exit $got, want $want)"; printf '%s\n' "$out"; failures=$((failures + 1)); fi
}

branch
printf 'More.\n' >> "$dir/skills/build/SKILL.md"
expect "a skill change with the same plugin version fails" 1

branch
printf 'More.\n' >> "$dir/skills/build/SKILL.md"
marketplace 1.1.0 0.1.0
expect "a skill change with a new plugin version passes" 0

branch
printf 'More.\n' >> "$dir/mods/band/hook.ts"
expect "a mod change with the same version fails" 1

branch
printf 'More.\n' >> "$dir/README.md"
expect "a change outside every plugin passes" 0

if [ "$failures" -gt 0 ]; then
  echo "$failures check(s) failed." >&2
  exit 1
fi
echo "All version bump checks passed."
