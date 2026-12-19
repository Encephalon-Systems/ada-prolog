#!/bin/bash
# Compiles every knowledge pack to a native executable and compares each
# predicate's answers with the interpreter's, answer by answer.
#
#   tools/compare-compiled.sh KNOWLEDGE_DIR [WORK_DIR]
#
# Packs are prepared as in compare-packs.sh (initialization/1 directives
# commented out, interactive predicates skipped). Only fresh variable
# numbers are normalised: everything else, including inference counts
# under call_with_inference_limit/3, must match exactly.
set -u
K=$(realpath "$1")
W=$(realpath -m "${2:-$(mktemp -d)}"); mkdir -p "$W"
HERE=$(cd "$(dirname "$0")" && pwd)
ADA="$HERE/../bin/adaprolog"
DUMP="$HERE/dump.pl"
SKIP='command_loop|main/0|handle_command|print_list|print_traits'

rm -rf "$W/packs" && cp -r "$K" "$W/packs"
find "$W/packs" -name '*.pl' -exec sed -i 's/^:- initialization(\(.*\))\./% (removed) initialization(\1)./' {} +

norm() { sed -e 's/_[0-9][0-9]*/_G/g' "$1"; }

status=0
for dir in "$W"/packs/*/; do
  p=$(basename "$dir")
  f=main.pl; [ -f "$dir/$f" ] || f=load.pl
  [ -f "$dir/$f" ] || continue
  preds=$(cd "$dir" && "$ADA" "$f" -g 'forall(current_predicate(P), (writeq(P), nl))' </dev/null 2>/dev/null \
          | grep -v '^$' | grep -Ev "$SKIP" | sort | paste -sd,)
  goal="dump([$preds])"
  if ! (cd "$dir" && "$ADA" --compile "$W/bin-$p" -o "$p" "$f" </dev/null >"$W/$p.build" 2>&1); then
    echo "FAIL  $p: did not compile (see $W/$p.build)"; status=1; continue
  fi
  (cd "$dir" && timeout 300 "$ADA" "$DUMP" "$f" -g "$goal" </dev/null >"$W/$p.interp" 2>"$W/$p.interp.err")
  (cd "$dir" && timeout 300 "$W/bin-$p/$p" "$DUMP" -g "$goal" </dev/null >"$W/$p.native" 2>"$W/$p.native.err")
  diff <(norm "$W/$p.interp") <(norm "$W/$p.native") >"$W/$p.diff"
  a=$(grep -c '^<' "$W/$p.diff"); s=$(grep -c '^>' "$W/$p.diff")
  if [ "$a" = 0 ] && [ "$s" = 0 ]; then
    echo "same  $p ($(grep -vc '^==' "$W/$p.native") answers)"
  else
    echo "DIFF  $p: $a answers only interpreted, $s only compiled (see $W/$p.diff)"
    status=1
  fi
done
exit $status
