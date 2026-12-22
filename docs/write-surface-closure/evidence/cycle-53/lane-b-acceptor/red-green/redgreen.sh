#!/usr/bin/env bash
# Reruns the red and green proofs of lane B in a clone. usage: TMPDIR=<scratch> bash redgreen.sh <clone to check out in> <clone with the records> <output>
cd "$1" || exit 2; P=$2/docs/write-surface-closure/evidence/cycle-53/lane-b; R=$3; : > "$R"
run(){ c=$1; shift; git checkout -q -f --detach "$c"; git clean -fdq src; bash "$P/proof.sh" "$c" "$@" >> "$R" 2>&1; }
run afe1f0c '*returns a patch with a column*' '*writes no column its target*' '*returns a patch of all or some*' '*writes the state column its target has*' '*whose target has their existence*' '*without a handle writes*'
run 7c46de1 '*asks for the rows it deletes*' '*nobody approved deletes nothing*' '*deletes the jobs approved*'
run 248dadb 'a computation that moves to another target*' 'a state machine that moves*' 'a Transform that moves*' 'two Transforms that trade*' 'a Transform declared in place of another makes*' 'a Transform declared in place of another deletes*' 'rows of an earlier computation*'
git checkout -q -f --detach 926e60e; bash "$P/proof.sh" c8616c4 '*for an operator to decide on*' '*takes no notice of the account*' >> "$R" 2>&1
run 2b96e69 '*computation output window migration*' '*cascade-aware destructive deletion scope*' '*TakeoverWithBackfill (incl. discard-and-rebuild*'
git checkout -q -f --detach edb1d33; bash "$P/green.sh" 78f75ad >> "$R" 2>&1; echo done
