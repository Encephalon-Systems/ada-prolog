#!/bin/bash
# Compares every predicate of every knowledge pack between adaprolog and
# Scryer Prolog, answer by answer.
#
#   tools/compare-packs.sh KNOWLEDGE_DIR SCRYER_BINARY [WORK_DIR]
#
# Each pack is loaded on its own from inside its directory (Scryer resolves
# use_module/1 against the working directory), with initialization/1
# directives commented out so interactive packs do not start their menus.
# Interactive predicates (command loops, main/0, printers that recurse on an
# unbound list) are skipped. Answers are compared after two normalisations:
# fresh variable numbers, and call_with_inference_limit's `!` versus `true`
# (which depends on each system's indexing).
set -u
K=$(realpath "$1"); SCRYER=$(realpath "$2")
W=$(realpath -m "${3:-$(mktemp -d)}"); mkdir -p "$W"
HERE=$(cd "$(dirname "$0")" && pwd)
ADA="$HERE/../bin/adaprolog"
DUMP="$HERE/dump.pl"
SKIP='command_loop|main/0|handle_command|print_list|print_traits'

rm -rf "$W/packs" && cp -r "$K" "$W/packs"
find "$W/packs" -name '*.pl' -exec sed -i 's/^:- initialization(\(.*\))\./% (removed) initialization(\1)./' {} +

norm() { sed -e '${/^$/d}' -e 's/-!$/-true/' -e 's/_[0-9][0-9]*/_G/g' "$1"; }

status=0
for dir in "$W"/packs/*/; do
  p=$(basename "$dir")
  f=main.pl; [ -f "$dir/$f" ] || f=load.pl
  [ -f "$dir/$f" ] || continue
  preds=$(cd "$dir" && "$ADA" "$f" -g 'forall(current_predicate(P), (writeq(P), nl))' </dev/null 2>/dev/null \
          | grep -v '^$' | grep -Ev "$SKIP" | sort | paste -sd,)
  goal="dump([$preds])"
  (cd "$dir" && timeout 300 "$ADA" "$DUMP" "$f" -g "$goal" </dev/null >"$W/$p.ada" 2>"$W/$p.ada.err")
  (cd "$dir" && timeout 300 "$SCRYER" "$DUMP" "$f" -g "$goal" -g halt </dev/null >"$W/$p.scryer" 2>"$W/$p.scryer.err")
  diff <(norm "$W/$p.ada") <(norm "$W/$p.scryer") >"$W/$p.diff"
  a=$(grep -c '^<' "$W/$p.diff"); s=$(grep -c '^>' "$W/$p.diff")
  if [ "$a" = 0 ] && [ "$s" = 0 ]; then
    echo "same  $p ($(grep -vc '^==' "$W/$p.scryer") answers)"
  else
    echo "DIFF  $p: $a answers only in adaprolog, $s only in Scryer (see $W/$p.diff)"
    status=1
  fi
done
exit $status
