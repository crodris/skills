#!/usr/bin/env bash
# verify-shard.sh <index> <count> - read a verify line joined by " && " on stdin, and print
# the commands of shard <index> (from 0) of <count>, one per line.
# Command i goes to shard i % count, so every command lands in exactly one shard.
# The Windows CI job runs one shard per runner, since Git Bash starts processes slowly.
set -euo pipefail

usage() { echo "usage: verify-shard.sh <index> <count>" >&2; exit 2; }
[ $# -eq 2 ] || usage
[[ $1 =~ ^[0-9]+$ && $2 =~ ^[1-9][0-9]*$ ]] || usage
[ "$1" -lt "$2" ] || usage

line=$(cat)
# The split would hide a syntax error, such as an empty command that `bash -c` accepts.
bash -n -c "$line" || exit 2
exec awk -F ' && ' -v i="$1" -v n="$2" '{ sub(/\r$/, ""); for (k = 1; k <= NF; k++) if (c++ % n == i) print $k }' <<< "$line"
