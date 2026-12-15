#!/usr/bin/env bash
set -euo pipefail
# Git Bash's ln -s copies unless asked for real links, which Windows allows in
# Developer Mode. macOS and Linux ignore the variable.
export MSYS=winsymlinks:nativestrict

SCRIPT="$(cd "$(dirname "$0")" && pwd)/check-pipeline-skills.sh"
failures=0

scratch() {
  dir=$(mktemp -d)
  mkdir -p "$dir/repo/bin" "$dir/repo/skills/frontend-design-pipeline" "$dir/upstream/skills/demo" "$dir/upstream/skills/other" "$dir/installed"
  cp "$SCRIPT" "$dir/repo/bin/"
  # shellcheck disable=SC2016 # the backticks are Markdown, not command substitution
  printf '| Use | Skill | Source |\n|---|---|---|\n| Required | `demo` | someone/demo |\n| Optional | `other` | someone/demo |\n' \
    > "$dir/repo/skills/frontend-design-pipeline/SKILL.md"
  printf 'demo skill\n' > "$dir/upstream/skills/demo/SKILL.md"
  printf 'other skill\n' > "$dir/upstream/skills/other/SKILL.md"
  git -C "$dir/upstream" init -q
  git -C "$dir/upstream" add .
  git -C "$dir/upstream" -c user.name=t -c user.email=t@t commit -qm init
  cp -R "$dir/upstream/skills/demo" "$dir/upstream/skills/other" "$dir/installed/"
  printf '{"skills": {"demo": {"source": "someone/demo", "sourceUrl": "https://github.com/someone/demo.git", "skillPath": "skills/demo/SKILL.md"}, "other": {"source": "someone/demo", "sourceUrl": "https://github.com/someone/demo.git", "skillPath": "skills/other/SKILL.md"}}}\n' > "$dir/lock.json"
  echo "$dir"
}

omit_optional_entry() {
  python3 -I -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); del d["skills"]["other"]; json.dump(d,open(p,"w"))' "$1/lock.json"
}

expect() {
  name=$1 want=$2 dir=$3
  if GIT_ALLOW_PROTOCOL=file GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.file://$dir/upstream.insteadOf" \
    GIT_CONFIG_VALUE_0=https://github.com/someone/demo.git \
    SKILL_LOCK="$dir/lock.json" SKILLS_DIR="$dir/installed" "$dir/repo/bin/check-pipeline-skills.sh" >/dev/null 2>&1; then got=0; else got=1; fi
  if [ "$got" = "$want" ]; then echo "ok: $name"; else echo "FAIL: $name (exit $got, want $want)"; failures=$((failures + 1)); fi
  rm -rf "$dir"
}

dir=$(scratch)
expect "matching install passes" 0 "$dir"

dir=$(scratch)
sed '/Optional/s|someone/demo|previous/demo|' "$dir/repo/skills/frontend-design-pipeline/SKILL.md" > "$dir/table"
mv "$dir/table" "$dir/repo/skills/frontend-design-pipeline/SKILL.md"
expect "same name from a different source fails" 1 "$dir"

dir=$(scratch)
sed 's|"source": "someone/demo"|"source": "previous/demo"|g' "$dir/lock.json" > "$dir/lock.new" && mv "$dir/lock.new" "$dir/lock.json"
expect "matching clone URL with a different source fails" 1 "$dir"

dir=$(scratch)
sed "s|https://github.com/someone/demo.git|file://$dir/upstream|g" "$dir/lock.json" > "$dir/lock.new" && mv "$dir/lock.new" "$dir/lock.json"
expect "matching source with a different clone URL fails" 1 "$dir"

dir=$(scratch)
sed 's|skills/demo/|skills/d\\u0000emo/|' "$dir/lock.json" > "$dir/lock.new" && mv "$dir/lock.new" "$dir/lock.json"
expect "control characters in lock fields fail before the shell reads them" 1 "$dir"

dir=$(scratch)
mkdir -p "$dir/installed/demo/__pycache__"
printf 'bytecode\n' > "$dir/installed/demo/__pycache__/x.pyc"
expect "__pycache__ is ignored" 0 "$dir"

dir=$(scratch)
printf 'demo skill\r\n' > "$dir/installed/demo/SKILL.md"
expect "an install that differs only in line endings matches" 0 "$dir"

dir=$(scratch)
git -C "$dir/upstream" branch 'ref←'
sed 's|"source":|"ref":"ref←","source":|g' "$dir/lock.json" > "$dir/lock.new" && mv "$dir/lock.new" "$dir/lock.json"
expect "a ref outside the Windows code page matches" 0 "$dir"

dir=$(scratch)
printf 'local edit\n' >> "$dir/installed/other/SKILL.md"
expect "changed optional install fails" 1 "$dir"

dir=$(scratch)
# shellcheck disable=SC2016 # the backticks are Markdown, not command substitution
printf '| Use | Skill | Source |\n|---|---|---|\n| Required | `demo`, `other` | someone/demo |\n' \
  > "$dir/repo/skills/frontend-design-pipeline/SKILL.md"
printf 'local edit\n' >> "$dir/installed/other/SKILL.md"
expect "changed file in a later skill of the row fails" 1 "$dir"

dir=$(scratch)
mv "$dir/installed/other" "$dir/uninstalled"
omit_optional_entry "$dir"
expect "absent optional skill passes" 0 "$dir"

dir=$(scratch)
mv "$dir/installed/other" "$dir/uninstalled"
expect "missing files for a recorded optional install fail" 1 "$dir"

dir=$(scratch)
mv "$dir/installed/demo" "$dir/uninstalled"
printf '{"skills": {}}\n' > "$dir/lock.json"
mv "$dir/installed/other" "$dir/also-uninstalled"
expect "absent required skill fails" 1 "$dir"

dir=$(scratch)
printf '{"skills": {}}\n' > "$dir/lock.json"
expect "skill missing from the lock file fails" 1 "$dir"

dir=$(scratch)
omit_optional_entry "$dir"
expect "optional files without a lock entry fail" 1 "$dir"

dir=$(scratch)
rm -rf "$dir/installed/other"
ln -s "$dir/nowhere" "$dir/installed/other"
omit_optional_entry "$dir"
expect "a dangling optional link without a lock entry fails" 1 "$dir"

dir=$(scratch)
table="$dir/repo/skills/frontend-design-pipeline/SKILL.md"
grep -v 'Required' "$table" > "$dir/optional-only"
mv "$dir/optional-only" "$table"
expect "table without required skills fails" 1 "$dir"

dir=$(scratch)
printf 'no table here\n' > "$dir/repo/skills/frontend-design-pipeline/SKILL.md"
expect "table with no skills fails" 1 "$dir"

dir=$(scratch)
git -C "$dir/upstream" checkout -qb pinned
printf 'pinned skill\n' > "$dir/upstream/skills/other/SKILL.md"
git -C "$dir/upstream" -c user.name=t -c user.email=t@t commit -qam pinned
git -C "$dir/upstream" checkout -q -
cp "$dir/upstream/skills/demo/SKILL.md" "$dir/installed/demo/SKILL.md"
printf 'pinned skill\n' > "$dir/installed/other/SKILL.md"
python3 -I -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["skills"]["other"]["ref"]="pinned"; json.dump(d,open(p,"w"))' "$dir/lock.json"
expect "pinned skill is compared at its ref" 0 "$dir"

[ "$failures" = 0 ]
