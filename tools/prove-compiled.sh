#!/bin/sh
# Compiles Prolog files and proves the generated clause code with gnatprove:
# no run-time errors, and every argument the code reads or writes lies
# inside its structure's arity (see src/prolog-clause_api.ads, including
# what is trusted).
#
#   tools/prove-compiled.sh FILE.pl... [-- GNATPROVE_ARGS]
set -u
cd "$(dirname "$0")/.." || exit 1
files=""
while [ $# -gt 0 ] && [ "$1" != "--" ]; do files="$files $(realpath "$1")"; shift; done
[ "${1:-}" = "--" ] && shift
[ -n "$files" ] || { echo "usage: $0 FILE.pl... [-- GNATPROVE_ARGS]"; exit 2; }
dir=$(mktemp -d)
# shellcheck disable=SC2086
if ! bin/adaprolog --compile "$dir" -o prog $files > "$dir/build.log" 2>&1; then
  cat "$dir/build.log"; echo "FAIL: compile"; exit 1
fi
gnatprove -P "$dir/program.gpr" --level=2 -j0 --checks-as-errors=on \
  -u compiled_clauses.adb "$@"
status=$?
rm -rf "$dir"
exit $status
