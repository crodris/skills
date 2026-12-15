#!/usr/bin/env bash
# test-check-version-bumps.sh - run bin/check-version-bumps.ts in a scratch git
# repository and check that it fails when a skill or mod changes with its
# plugin version unchanged, including a file with a non-ASCII name and a skill
# folder a plugin gains or loses, and an uncommitted or untracked file. It
# passes when the version changes, when the plugin is new, or when the change is
# outside every plugin, and it skips when the base is not in the repository.
set -euo pipefail

SCRIPT="$(cd "$(dirname "$0")" && pwd)/check-version-bumps.ts"
dir=$(mktemp -d)
outside=$(mktemp -d)
trap 'rm -rf "$dir" "$outside"' EXIT
failures=0

# The mod's source ends in a slash, which must still match the files inside it.
marketplace() {
  printf '{"plugins": [{"name": "kit", "version": "%s", "source": "./skills", "skills": [%s]}, {"name": "band", "version": "%s", "source": "./mods/band/"}]}\n' "$1" "${3:-"\"./build\", \"./lint\""}" "$2" > "$dir/.claude-plugin/marketplace.json"
}

commit() {
  git -C "$dir" add -A
  git -C "$dir" -c user.name=t -c user.email=t@t commit -q -m "$1"
}

git -C "$dir" init -q -b main
mkdir -p "$dir/.claude-plugin" "$dir/skills/build" "$dir/skills/lint" "$dir/mods/band"
marketplace 1.0.0 0.1.0
printf 'Build.\n' > "$dir/skills/build/SKILL.md"
printf 'Lint.\n' > "$dir/skills/lint/SKILL.md"
printf 'Band.\n' > "$dir/mods/band/hook.ts"
printf 'Readme.\n' > "$dir/README.md"
commit base

branch() { git -C "$dir" checkout -q -B change main; }

# A case can also name text the output must hold, so a crash or a skipped plugin
# does not count as the expected result. check runs on the working tree as it
# is, and expect commits it first. Fourth and fifth arguments name the base and
# working directory.
check() {
  name=$1 want=$2 text=${3:-} base=${4:-main} cwd=${5:-$dir} got=0
  out=$(cd "$cwd" && node "$SCRIPT" "$base" 2>&1) || got=$?
  if [ "$got" = "$want" ] && [[ $out == *"$text"* ]]; then echo "ok: $name"; else echo "FAIL: $name (exit $got, want $want)"; printf '%s\n' "$out"; failures=$((failures + 1)); fi
}

expect() {
  commit change
  check "$@"
}

branch
printf 'More.\n' >> "$dir/skills/build/SKILL.md"
expect "a skill change with the same plugin version fails" 1 "kit: 1 path(s) changed"

branch
printf 'More.\n' >> "$dir/skills/build/SKILL.md"
marketplace 1.1.0 0.1.0
expect "a skill change with a new plugin version passes" 0

branch
printf 'More.\n' >> "$dir/mods/band/hook.ts"
expect "a mod change with the same version fails" 1 "band: 1 path(s) changed"

branch
printf 'New.\n' > "$dir/skills/build/"$'r\303\251sum\303\251.md'
expect "a new file with a non-ASCII name and the same plugin version fails" 1 "kit: 1 path(s) changed"

branch
marketplace 1.0.0 0.1.0 '"./build"'
rm -r "$dir/skills/lint"
expect "a skill removed from its plugin with the same version fails" 1 "kit: 2 path(s) changed"

branch
printf '{"plugins": [{"name": "kit", "version": "1.0.0", "source": "./skills", "skills": ["./build"]}, {"name": "band", "version": "0.1.0", "source": "./mods/band/"}, {"name": "lint", "version": "1.0.0", "source": "./skills", "skills": ["./lint"]}]}\n' > "$dir/.claude-plugin/marketplace.json"
expect "an unchanged skill moved to another plugin with the same version fails" 1 "kit: 1 path(s) changed but the version is still 1.0.0, such as skills/lint/."

branch
printf '{"plugins": [{"name": "kit", "version": "1.1.0", "source": "./skills", "skills": ["./build"]}, {"name": "band", "version": "0.1.0", "source": "./mods/band/", "skills": [".", "../../skills/lint"]}]}\n' > "$dir/.claude-plugin/marketplace.json"
expect "a plugin that gains an unchanged skill with the same version fails" 1 "band: 1 path(s) changed but the version is still 0.1.0, such as skills/lint/."

branch
printf '{"plugins": [{"name": "kit", "version": "1.0.0", "source": "./skills", "skills": ["./build", "./lint"]}, {"name": "band", "version": "0.1.0", "source": "./mods/band/"}, {"name": "new", "version": "0.1.0", "source": "./mods/new"}]}\n' > "$dir/.claude-plugin/marketplace.json"
mkdir -p "$dir/mods/new"
printf 'New.\n' > "$dir/mods/new/hook.ts"
expect "a plugin the base does not have passes" 0 "ok: new changed"

branch
printf 'More.\n' >> "$dir/README.md"
mkdir -p "$dir/skills/build2"
printf 'Other.\n' > "$dir/skills/build2/SKILL.md"
expect "a change outside every plugin, beside a folder with the same prefix, passes" 0

branch
printf 'More.\n' >> "$dir/skills/build/SKILL.md"
check "an uncommitted skill change with the same plugin version fails" 1 "kit: 1 path(s) changed"
marketplace 1.1.0 0.1.0
check "an uncommitted skill change with an uncommitted new version passes" 0 "ok: kit changed"
git -C "$dir" checkout -q -- .

branch
printf 'New.\n' > "$dir/mods/band/new.ts"
check "an untracked mod file with the same version fails" 1 "band: 1 path(s) changed"
check "an untracked mod file fails when run from a subdirectory" 1 "band: 1 path(s) changed" main "$dir/skills"
rm "$dir/mods/band/new.ts"

branch
git -C "$dir" rm -q --cached skills/build/SKILL.md
check "a tracked file removed from the index counts once" 1 "kit: 1 path(s) changed"
git -C "$dir" reset -q HEAD -- skills/build/SKILL.md

# A shallow CI clone has no origin/main, so the check has nothing to compare with.
branch
printf 'More.\n' >> "$dir/skills/build/SKILL.md"
expect "a base that is not in the repository skips" 0 "skip: origin/main is not in this checkout" origin/main

check "running outside a git repository fails instead of skipping" 1 "not a git repository" main "$outside"

# full-send rewrites the verify line when a command stops resolving, so pin that
# it still runs the check on its own, for quick send pushes that skip CI.
config="$(dirname "$SCRIPT")/../.full-send/config.md"
if sed -n 's/^verify: //p' "$config" | grep -qE '(^| && )node bin/check-version-bumps\.ts origin/main( && | *#|$)'; then
  echo "ok: the verify line runs the check against origin/main"
else
  echo "FAIL: the verify line in .full-send/config.md does not run node bin/check-version-bumps.ts origin/main"
  failures=$((failures + 1))
fi

if [ "$failures" -gt 0 ]; then
  echo "$failures check(s) failed." >&2
  exit 1
fi
echo "All version bump checks passed."
