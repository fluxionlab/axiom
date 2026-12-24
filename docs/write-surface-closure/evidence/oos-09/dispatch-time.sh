#!/bin/bash
# The time of a dispatch on several trees, in turns, so that a busy machine shows. SQLite in memory, release build.
# usage (repository root): bash dispatch-time.sh build <scratch dir> <rev>..., then: bash dispatch-time.sh run <scratch dir> <native|js> <rev>...
# A rev is a commit, or `tree` for the working tree.
what=$1; D=$2/time; E=$(pwd)/docs/write-surface-closure/evidence/oos-09; shift 2
if [ "$what" = build ]; then
  mkdir -p "$D"
  for r in "$@"; do
    rm -rf "${D:?}/$r"; git clone -q --shared . "$D/$r"
    if [ "$r" = tree ]; then rsync -a --delete --exclude _build src/ "$D/$r/src/"; else git -C "$D/$r" checkout -q "$r"; fi
    if [ -f "$D/$r/src/core/json_literal.mbt" ]; then a='@core.MatchOp::in_'; b='@core.MatchOp::ne'; c='@core.MatchOp::not_in'; else a='@core.MatchOp::In'; b='@core.MatchOp::Ne'; c='@core.MatchOp::NotIn'; fi
    sed "s/NONE_OF(/$c(/; s/ONE_OF(/$a(/; s/OTHER_THAN(/$b(/" "$E/dispatch-time.mbt.txt" > "$D/$r/src/zz_time_test.mbt"
    perl -0pi -e 's/(\n\} for "test")/\n  "moonbitlang\/core\/env",$1/' "$D/$r/src/moon.pkg"
    for t in native js; do (cd "$D/$r" && moon test --release --target $t --build-only src/zz_time_test.mbt 2>&1 | grep -A8 'rror' | head -30); done &
  done; wait; exit
fi
t=$1; shift; rm -f "$D"/*."$t".?
for n in 1 2 3; do for r in "$@"; do
  (cd "$D/$r" && moon test --release --target "$t" src/zz_time_test.mbt 2>&1) | grep -aE 'TIME|failed:' > "$D/$r.$t.$n"; done; done
echo "# $t, ms per dispatch: least / middle of all rounds, three runs in turns; $*"
grep -hoE 'TIME [^ ]+' "$D/$1.$t.1" | awk '!s[$2]++{print $2}' | while read -r k; do
  printf '%-22s' "$k"; for r in "$@"; do cat "$D/$r.$t".? | grep "TIME $k " | awk '{print $(NF-1)}' | sort -n | awk '{l[NR]=$1}END{printf "  %8s / %-8s", l[1], l[int((NR+1)/2)]}'; done; echo; done
grep -h 'failed:' "$D"/*."$t".? ; true
