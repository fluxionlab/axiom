#!/bin/bash
# The time of a dispatch before (79a9b9ce) and after the fix, in turns, so that a busy machine shows.
# usage (repository root): bash dispatch-time.sh build <scratch dir> <rev after>, then: bash dispatch-time.sh run <scratch dir> <rev after> <native|js>
D=$2/time; F=$(pwd)/docs/write-surface-closure/evidence/oos-09/dispatch-time.mbt.txt
if [ "$1" = build ]; then
  rm -rf "$D"; mkdir -p "$D"
  for r in 79a9b9ce "$3"; do
    git clone -q --shared . "$D/$r"; git -C "$D/$r" checkout -q "$r"
    if [ "$r" = 79a9b9ce ]; then a='@core.MatchOp::In'; b='@core.MatchOp::Ne'; else a='@core.MatchOp::in_'; b='@core.MatchOp::ne'; fi
    sed "s/ONE_OF(/$a(/; s/OTHER_THAN(/$b(/" "$F" > "$D/$r/src/zz_time_test.mbt"
    perl -0pi -e 's/(\n\} for "test")/\n  "moonbitlang\/core\/env",$1/' "$D/$r/src/moon.pkg"
    for t in native js; do (cd "$D/$r" && moon test --release --target $t --build-only src/zz_time_test.mbt 2>&1 | grep -A8 'rror' | head -30); done &
  done; wait; exit
fi
for n in 1 2 3; do for r in 79a9b9ce "$3"; do
  (cd "$D/$r" && moon test --release --target "$4" src/zz_time_test.mbt 2>&1) | grep -aE 'TIME|failed:' > "$D/$r.$4.$n"; done; done
echo "# $4, 12 rounds of 2000 dispatches, ms per dispatch"
for k in list/1 list/200 object/1 object/200 read/1 read/200; do for r in 79a9b9ce "$3"; do
  cat "$D/$r.$4".? | grep "TIME $k " | awk '{print $(NF-1)}' | sort -n | awk -v h="$k $r" '{l[NR]=$1}END{print h ": least " l[1] ", middle " l[int((NR+1)/2)] ", most " l[NR]}'; done; done
