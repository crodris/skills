#!/usr/bin/env bash
# test-sync-versions.sh - run bin/sync-versions.sh in a scratch repository and
# check that plugin versions reach README headings and claimed SKILL.md
# frontmatter, that a mod's version reaches its plugin.json, that nothing else
# in those files or their line endings changes, and that a skill with no version
# line, no frontmatter, or no plugin entry fails. Then run
# bin/hooks/pre-commit in a scratch git repository and check that it stages
# only the files the sync wrote.
set -euo pipefail

BIN="$(cd "$(dirname "$0")" && pwd)"
failures=0

check() {
  name=$1 file=$2 line=$3
  if grep -qxF -- "$line" "$dir/$file"; then echo "ok: $name"; else echo "FAIL: $name ($file has no line '$line')"; failures=$((failures + 1)); fi
}

skill() {
  mkdir -p "$dir/skills/$1"
  printf -- '---\nname: %s\ndescription: Demo ←.\n%b---\n\n# %s\n' "$1" "$2" "$1" > "$dir/skills/$1/SKILL.md"
}

fails() {
  name=$1 file=$2 got=0
  out=$("$dir/bin/sync-versions.sh" 2>&1) || got=$?
  if [ "$got" = 1 ] && [[ $out == *"$file has no version: line"* ]]; then echo "ok: $name"; else echo "FAIL: $name (exit $got)"; failures=$((failures + 1)); fi
}

# The ← in each fixture fails a script that reads or writes in the Windows code page.
marketplace() {
  printf -- '{"description": "Demo ←.", "plugins": [{"name": "kit", "version": "%s", "source": "./skills", "skills": ["./build"]}, {"name": "lint", "version": "1.4.2", "source": "./skills", "skills": ["./lint"]}, {"name": "band", "version": "%s", "source": "./mods/band"}]}\n' "$1" "${2:-0.3.0}" > "$dir/.claude-plugin/marketplace.json"
}

manifest() {
  mkdir -p "$dir/mods/band/.claude-plugin"
  printf -- '{\n  "name": "band",\n%b  "description": "Demo ←."\n}\n' "$1" > "$dir/mods/band/.claude-plugin/plugin.json"
}

fixture() {
  mkdir -p "$dir/bin" "$dir/.claude-plugin"
  cp "$BIN/sync-versions.sh" "$dir/bin/sync-versions.sh"
  marketplace 2.3.0
  cat > "$dir/README.md" <<'MD'
# Demo

## Available Plugins

### kit (v2.2.0)

### band (v0.2.0)

### lint (v1.4.2)

Back to top ←

## License
MD
  skill build 'version: 1.0.0\n'
  skill lint 'version: 1.4.2\n'
  manifest '  "version": "0.2.0",\n'
}

root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT

dir="$root/sync"
fixture

# Compared byte for byte, so rewritten line endings or text fail it.
sed 's/^### kit (v2\.2\.0)$/### kit (v2.3.0)/; s/^### band (v0\.2\.0)$/### band (v0.3.0)/' "$dir/README.md" > "$root/README.expected"
out=$("$dir/bin/sync-versions.sh")
if cmp -s "$root/README.expected" "$dir/README.md"; then echo "ok: only the outdated README headings change"; else echo "FAIL: the sync changed more of README.md than the outdated headings"; failures=$((failures + 1)); fi
# grep in Git Bash ignores a CR before the line end, so these count the bytes.
written=$(cat "$dir/skills/build/SKILL.md" "$dir/mods/band/.claude-plugin/plugin.json" | tr -dc '\r' | wc -c)
if [ "$written" -eq 0 ]; then echo "ok: the written SKILL.md and plugin.json keep LF line endings"; else echo "FAIL: the sync wrote CRLF line endings"; failures=$((failures + 1)); fi
if [[ $out != *$'\r'* ]]; then echo "ok: the report has no CR"; else echo "FAIL: the report holds a CR"; failures=$((failures + 1)); fi
check "plugin heading takes the marketplace version" README.md '### kit (v2.3.0)'
check "claimed skill frontmatter takes the plugin version" skills/build/SKILL.md 'version: 2.3.0'
check "a mod's plugin.json takes the marketplace version" mods/band/.claude-plugin/plugin.json '  "version": "0.3.0",'

out=$("$dir/bin/sync-versions.sh")
if [[ $out == *"All versions already up to date."* ]]; then echo "ok: a second run changes nothing"; else echo "FAIL: a second run changed something"; failures=$((failures + 1)); fi

skill build ''
fails "a claimed skill with no version line fails" skills/build/SKILL.md
skill build 'version: 2.3.0\n'

# Two orphans make a two-line report, so a CR on its first line fails the match,
# and the ← in a name fails a report written in the Windows code page.
skill orphan 'version: 1.0.0\n'
skill orphan← 'version: 1.0.0\n'
got=0
out=$("$dir/bin/sync-versions.sh" 2>&1) || got=$?
if [ "$got" = 1 ] && [[ $out == *"skills/orphan is in no plugin entry"* ]]; then echo "ok: a skill no plugin claims fails"; else echo "FAIL: a skill no plugin claims (exit $got)"; failures=$((failures + 1)); fi
rm -r "$dir/skills/orphan" "$dir/skills/orphan←"

printf -- '# build\n' > "$dir/skills/build/SKILL.md"
fails "a claimed skill with no frontmatter fails" skills/build/SKILL.md
skill build 'version: 2.3.0\n'

manifest ''
got=0
out=$("$dir/bin/sync-versions.sh" 2>&1) || got=$?
if [ "$got" = 1 ] && [[ $out == *'mods/band/.claude-plugin/plugin.json has no "version" field'* ]]; then echo "ok: a mod's plugin.json with no version fails"; else echo "FAIL: a mod's plugin.json with no version (exit $got)"; failures=$((failures + 1)); fi
manifest '  "version": "0.3.0",\n'

dir="$root/hook"
fixture
mkdir -p "$dir/bin/hooks"
cp "$BIN/hooks/pre-commit" "$dir/bin/hooks/pre-commit"
"$dir/bin/sync-versions.sh" > /dev/null
git -C "$dir" init -q
git -C "$dir" config user.name test
git -C "$dir" config user.email test@example.com
git -C "$dir" add -A
git -C "$dir" commit -q --no-verify --no-gpg-sign -m fixture
marketplace 2.4.0 0.4.0
printf -- 'Unrelated edit.\n' >> "$dir/skills/lint/SKILL.md"
got=0
(cd "$dir" && "$dir/bin/hooks/pre-commit") > /dev/null 2>&1 || got=$?
staged=$(git -C "$dir" diff --cached --name-only)
if [ "$got" = 0 ]; then echo "ok: the hook exits 0"; else echo "FAIL: the hook exited $got"; failures=$((failures + 1)); fi
if grep -qxF skills/build/SKILL.md <<< "$staged"; then echo "ok: the hook stages the SKILL.md the sync wrote"; else echo "FAIL: the hook did not stage skills/build/SKILL.md"; failures=$((failures + 1)); fi
if grep -qxF mods/band/.claude-plugin/plugin.json <<< "$staged"; then echo "ok: the hook stages the plugin.json the sync wrote"; else echo "FAIL: the hook did not stage mods/band/.claude-plugin/plugin.json"; failures=$((failures + 1)); fi
if ! grep -qxF skills/lint/SKILL.md <<< "$staged"; then echo "ok: the hook leaves an unrelated SKILL.md edit unstaged"; else echo "FAIL: the hook staged skills/lint/SKILL.md"; failures=$((failures + 1)); fi

git -C "$dir" add -A
git -C "$dir" commit -q --no-verify --no-gpg-sign -m synced
git -C "$dir" worktree add -q "$root/hook-wt" 2>/dev/null
marketplace 2.5.0
cp "$dir/.claude-plugin/marketplace.json" "$root/hook-wt/.claude-plugin/marketplace.json"
git -C "$dir" checkout -q -- .claude-plugin/marketplace.json
(cd "$root/hook-wt" && "$dir/bin/hooks/pre-commit" > /dev/null 2>&1)
if grep -qxF 'version: 2.5.0' "$root/hook-wt/skills/build/SKILL.md" &&
  grep -qxF skills/build/SKILL.md <(git -C "$root/hook-wt" diff --cached --name-only); then
  echo "ok: the hook syncs and stages the linked worktree it runs in"
else echo "FAIL: the hook did not sync the linked worktree"; failures=$((failures + 1)); fi
if git -C "$dir" diff --quiet && git -C "$dir" diff --cached --quiet; then echo "ok: the hook leaves the hook file's own checkout alone"; else
  echo "FAIL: the hook changed the checkout that holds it"; failures=$((failures + 1)); fi

[ "$failures" -eq 0 ] || { echo "$failures failure(s)"; exit 1; }
echo "all passed"
