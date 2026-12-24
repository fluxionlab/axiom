#!/bin/bash
# Databases made by `main`, whose computations were registered and declared
# nowhere, upgraded the way section 1 of the upgrade notes says and other ways.
# usage: bash run.sh <empty directory>     outputs go beside this script
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
work=$1
lock=${LOCK:-$work/lock}
mkdir -p "$work/db"
make_ws() { # name, commit
  mkdir -p "$work/$1/app/src/up"
  git clone -q --shared "$repo" "$work/$1/axiom"
  git -C "$work/$1/axiom" checkout -q "$2"
  echo 'members = ["./axiom", "./app"]' > "$work/$1/moon.work"
  printf 'name = "outsider/app"\n\nversion = "0.1.0"\n\nsource = "src"\n\nimport {\n  "fluxionlab/axiom@0.1.0",\n}\n' > "$work/$1/app/moon.mod"
  { printf 'supported_targets = "native+js"\n\nimport {\n'
    for p in "" /core /storage /driver /runtime /migration /computations /async_computations; do echo "  \"fluxionlab/axiom$p\","; done
    for p in async debug json; do echo "  \"moonbitlang/core/$p\","; done
    printf '} for "test"\n'; } > "$work/$1/app/src/up/moon.pkg"
}
put() { sed "s#@DIR@#$work/db/#" "$3" > "$work/$1/app/src/up/$2_test.mbt"; }
run() { # workspace, target, test file, output
  local out
  out=$(cd "$work/$1" && lockf -k "$lock" moon test --target "$2" "./app/src/up/$3_test.mbt" 2>&1) || { echo "$out" | grep -A12 'Error\|failed' ; [ -n "${KEEP:-}" ] || exit 1; }
  echo "$out" | grep -v 'Warning\|^ *[│╭·]\|^ *[0-9]* │\|^─*╯\|^ *─*╯\|^Finished\|^Found code\|^ *$' > "$here/$4"
  tail -1 "$here/$4"
}
probes=$here/probes
if [ ! -d "$work/ws-old" ]; then make_ws ws-old e225a675; make_ws ws-new "$(git -C "$repo" rev-parse HEAD)"; fi
rm -f "$work"/db/*
python3 "$here/snippets.py" "$repo/docs/write-surface-closure/upgrade-notes.md" "$work/keys" "$work/example"
for w in ws-old ws-new; do put $w common "$probes/both-late.mbt.txt"; put $w small_common "$probes/both-small.mbt.txt"; done
put ws-old late "$probes/main-late.mbt.txt"
put ws-new keys "$work/keys"; put ws-new late "$probes/new-late.mbt.txt"
put ws-old small "$probes/main-small.mbt.txt"
put ws-new small "$probes/new-small.mbt.txt"
run ws-old native late main-late.txt
run ws-old native small main-small.txt
run ws-new native late late-native.txt
run ws-new native small small-native.txt
rm "$work"/db/[A-G]*
run ws-new js late late-js.txt
