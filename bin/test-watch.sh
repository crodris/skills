#!/usr/bin/env bash
# test-watch.sh - run every group of skills/babysit/watch.sh tests in bin/test-watch/,
# each in its own process with its own temporary folder, and fail when any group fails.
# The groups share the fake gh and helpers in bin/test-watch-lib.sh.
# CI on Windows runs each group as its own verify command, one per shard, instead.
set -euo pipefail

failed=()
for group in "$(dirname "$0")"/test-watch/*.sh; do
  "$group" || failed+=("$group")
done
[ ${#failed[@]} = 0 ] || { printf 'FAIL: group %s\n' "${failed[@]}"; exit 1; }
