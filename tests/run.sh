#!/bin/bash
# Runs tests/queries.pl through the toplevel and compares with expected.txt,
# then the garbage collector tests (tests/gc.pl).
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

# The garbage collector: collecting before every goal must change nothing
# (variable numbers aside), and a long loop must run in bounded space.
gnorm() { sed -e 's/_[0-9][0-9]*/_G/g' -e '/collected$/d'; }
off=$(ADAPROLOG_GC_THRESHOLD=2000000000 bin/adaprolog tests/gc.pl -g main </dev/null 2>&1 | gnorm)
on=$(ADAPROLOG_GC_THRESHOLD=1 bin/adaprolog tests/gc.pl -g main </dev/null 2>&1)
if [ "$off" = "$(echo "$on" | gnorm)" ] && [ "$(echo "$on" | tail -1)" = collected ]; then
  echo "ok: garbage collection ($(echo "$off" | wc -l) results)"
else
  diff <(echo "$off") <(echo "$on" | gnorm); echo "FAIL: garbage collection"; status=1
fi
if [ "$(bin/adaprolog tests/gc.pl -g long </dev/null 2>&1)" = long_loop_done ]; then
  echo "ok: long loop in bounded heap"
else
  echo "FAIL: long loop"; status=1
fi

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
