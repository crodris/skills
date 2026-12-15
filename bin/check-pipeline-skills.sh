#!/usr/bin/env bash
# Check the lock's source against the companion table before cloning.
# Compare installed files with the recorded branch or tag, or the default branch.
# Skip optional skills only when both the lock entry and the install are absent.
#
# __pycache__ folders are ignored, since running a skill's Python scripts writes them,
# and so is a CR at a line end.
# Needs network access. Set SKILL_LOCK and SKILLS_DIR to check another install.

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
lock=${SKILL_LOCK:-$HOME/.agents/.skill-lock.json}
installed=${SKILLS_DIR:-$HOME/.agents/skills}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

python3 -I - "$root/skills/frontend-design-pipeline/SKILL.md" "$lock" "$installed" > "$work/skills" <<'PY'
import json, os, re, sys

table, lock, installed = sys.argv[1:]
sys.stdout.reconfigure(encoding="utf-8", newline="\n")
skills = {}
for line in open(table, encoding="utf-8"):
    cells = line.split("|")
    if len(cells) > 3 and cells[1].strip() in ("Required", "Optional"):
        for name in re.findall(r"`([^`\s]+)`", cells[2]):
            skills[name] = (cells[1].strip(), cells[3].strip())
if not any(use == "Required" for use, source in skills.values()):
    sys.exit(f"No required skills found in the Companion skills table of {table}.")
entries = json.load(open(lock, encoding="utf-8")).get("skills", {})
for name, (use, source) in skills.items():
    if use == "Optional" and name not in entries and not os.path.lexists(os.path.join(installed, name)):
        continue
    entry = entries.get(name, {})
    url = entry.get("sourceUrl", "")
    repo = f"https://github.com/{source}"
    if entry and (entry.get("source") != source or url not in (repo, repo + ".git")):
        sys.exit(f"Wrong source for {name}. Install it from {source}.")
    ref = entry.get("ref") or ""
    path = os.path.dirname(entry.get("skillPath", ""))
    if re.search(r"[\x00-\x1f]", ref + path):
        sys.exit(f"Invalid lock fields for {name}.")
    print(name, url, ref, path, sep="\x1f")
PY

failures=0
# \x1f, since read merges consecutive tabs and an empty ref would shift the fields.
while IFS=$'\x1f' read -r name url ref path; do
  if [ -z "$url" ]; then
    echo "MISSING: $name has no entry in $lock"
    failures=$((failures + 1))
    continue
  fi
  clone="$work/${url//[^A-Za-z0-9]/_}@${ref//[^A-Za-z0-9]/_}"
  [ -d "$clone" ] || git clone -q --depth 1 ${ref:+--branch "$ref"} "$url" "$clone"
  sha=$(git -C "$clone" rev-parse --short HEAD)
  # core.autocrlf can give the clone and the install different line endings.
  if diff -rq --strip-trailing-cr -x __pycache__ -x .git "$clone/$path" "$installed/$name" > "$work/diff" 2>&1; then
    echo "ok: $name matches $url${ref:+#$ref}@$sha"
  else
    echo "DIFFERS: $name from $url${ref:+#$ref}@$sha"
    sed 's/^/  /' "$work/diff"
    failures=$((failures + 1))
  fi
done < "$work/skills"

if [ "$failures" != 0 ]; then
  echo "$failures skill(s) differ from upstream. Update each with: npx skills@latest update <name> -g" >&2
  exit 1
fi
