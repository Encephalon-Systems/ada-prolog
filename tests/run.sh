#!/bin/bash
# Runs tests/queries.pl through the toplevel and compares with expected.txt.
# Variable numbers (_123) are part of the expected text, so a change in heap
# layout shows up here too; regenerate expected.txt after checking the diff.
#
# Then compiles tests/compile.pl to a native executable and checks that
# each goal of tests/compile_goals.txt prints the same as in the
# interpreter (variable numbers aside). Set NO_COMPILE=1 to skip.
cd "$(dirname "$0")/.." || exit 1
status=0
out=$(mktemp)
bin/adaprolog < tests/queries.pl > "$out" 2>&1
if diff -u tests/expected.txt "$out"; then
  echo "ok: toplevel queries"
else
  status=1
fi
rm -f "$out"

[ -n "${NO_COMPILE:-}" ] && exit $status
dir=$(mktemp -d)
if ! bin/adaprolog --compile "$dir" -o prog tests/compile.pl > "$dir/build.log" 2>&1; then
  cat "$dir/build.log"; echo "FAIL: compile"; exit 1
fi
args=()
while IFS= read -r g; do args+=(-g "$g"); done < tests/compile_goals.txt
norm() { sed -e 's/_[0-9][0-9]*/_G/g'; }
bin/adaprolog tests/compile.pl "${args[@]}" 2>&1 </dev/null | norm > "$dir/interp.txt"
"$dir/prog" "${args[@]}" 2>&1 </dev/null | norm > "$dir/native.txt"
if diff -u "$dir/interp.txt" "$dir/native.txt"; then
  echo "ok: compiled program ($(wc -l < "$dir/native.txt") lines)"
else
  status=1
fi
rm -rf "$dir"
exit $status
