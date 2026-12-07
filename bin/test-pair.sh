#!/usr/bin/env bash
# test-pair.sh - check that skills/review/pair.mjs rejects bad arguments before it
# starts a browser, so a typo in a crop or mark fails loudly instead of drawing a
# wrong box. Rendering needs the target checkout's Playwright, so it is not run here.
set -euo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/skills/review/pair.mjs"
failures=0

expect() {
  name=$1 want=$2 pattern=$3
  shift 3
  if out=$(node "$SCRIPT" "$@" 2>&1); then got=0; else got=$?; fi
  if [ "$got" = "$want" ] && grep -q -- "$pattern" <<<"$out"; then
    echo "ok: $name"
  else
    echo "FAIL: $name (exit $got, want $want; output: $out)"
    failures=$((failures + 1))
  fi
}

expect "missing images print usage" 2 "usage:" out.png
expect "a crop with 3 numbers fails" 1 "not x,y,w,h with a positive width and height: 1,2,3" out.png a.png b.png --crop 1,2,3
expect "a mark that is not a number fails" 1 "positive width and height: 1,2,3,x" out.png a.png b.png --mark 1,2,3,x
expect "a mark with an empty field fails" 1 "positive width and height: 10,20,300," out.png a.png b.png --mark 10,20,300,
expect "a mark with an empty middle field fails" 1 "positive width and height: 10,,300,40" out.png a.png b.png --mark 10,,300,40
expect "a crop with zero width fails" 1 "positive width and height: 0,0,0,10" out.png a.png b.png --crop 0,0,0,10
expect "a flag with no value fails" 1 "--mark-after needs x,y,w,h" out.png a.png b.png --mark-after
expect "an unknown flag fails" 1 "unknown flag --box" out.png a.png b.png --box 1,2,3,4

[ "$failures" = 0 ] || { echo "$failures failed"; exit 1; }
echo "all pair.mjs argument checks passed"
