#!/bin/sh
# Runs tests/queries.pl through the toplevel and compares with expected.txt.
# Variable numbers (_123) are part of the expected text, so a change in heap
# layout shows up here too; regenerate expected.txt after checking the diff.
cd "$(dirname "$0")/.." || exit 1
out=$(mktemp)
bin/adaprolog < tests/queries.pl > "$out" 2>&1
if diff -u tests/expected.txt "$out"; then
  echo "ok: toplevel queries"
  rm -f "$out"
else
  rm -f "$out"
  exit 1
fi
