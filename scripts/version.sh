#!/usr/bin/env bash
# Prints Huefin's version for this commit: the VERSION file (e.g. 0.4.9), with the last number
# raised by one for every commit to main since VERSION was last changed. Every app built from the
# same commit gets the same number. To release 0.5, put 0.5.0 in VERSION.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
base=$(tr -d ' \r\n' < VERSION)
last=$(git log -1 --format=%H -- VERSION 2>/dev/null || true)
n=0; [ -n "$last" ] && n=$(git rev-list --count "$last"..HEAD)
# The changelog's own automatic commits ("Changelog: update ...") change no app, so they don't count.
[ -n "$last" ] && n=$(( n - $(git rev-list --count --grep='^Changelog: update' "$last"..HEAD) ))
echo "${base%.*}.$(( ${base##*.} + n ))"
