#!/bin/bash
# Builds databases with `main`, upgrades them the way section 1 of the upgrade
# notes says, and compares them with databases the new version makes itself.
# The functions that rewrite the keys are taken out of the notes, not copied.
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
put() { # workspace, target file name, source
  sed "s#@DIR@#$work/db/#" "$3" > "$work/$1/app/src/up/$2_test.mbt"
}
run() { # workspace, target, test file, output
  local out
  out=$(cd "$work/$1" && lockf -k "$lock" moon test --target "$2" "./app/src/up/$3_test.mbt" 2>&1) || { echo "$out"; exit 1; }
  echo "$out" | grep -v 'Warning\|^ *[│╭·]\|^ *[0-9]* │\|^─*╯\|^ *─*╯\|^Finished\|^Found code\|^ *$' > "$here/$4"
  tail -1 "$here/$4"
}
copy() { sqlite3 "$work/db/$1.db" ".backup $work/db/$2.db"; }

make_ws ws-old e225a675
make_ws ws-new "$(git -C "$repo" rev-parse HEAD)"
p=$here/probes
python3 "$here/snippets.py" "$repo/docs/write-surface-closure/upgrade-notes.md" "$work/keys" "$work/example"
for w in ws-old ws-new; do put $w common "$p/both-common.mbt.txt"; put $w acommon "$p/both-acommon.mbt.txt"; done
put ws-old own "$p/main-own.mbt.txt"; put ws-new own "$p/new-own.mbt.txt"
for f in seed seedu aseed; do put ws-old $f "$p/main-$f.mbt.txt"; done
put ws-new keys "$work/keys"; put ws-new example "$work/example"
for f in walk aup redo redo2 undecl base; do put ws-new $f "$p/new-$f.mbt.txt"; done

run ws-old native seed main-state.txt
run ws-old native seedu main-undeclared.txt
run ws-old native aseed main-async.txt 
for target in native js; do
  rm -f "$work"/db/{walk,plain,fresh,plainfresh}.db*
  copy old walk; copy old plain
  run ws-new $target walk "walk-$target.txt"
done
for k in name-nb nb-name name-code zz-a-bbb named-nb-name global-nb-name; do
  for w in renamed-Unchanged renamed-StateOnly renamed-Changed kept-Unchanged kept-Changed renamed-only-Unchanged renamed-only-plain renamed-plain kept-plain; do
    copy "a-$k" "u-$k-$w"
  done
done
run ws-new native aup async-decisions.txt
for d in changed unchanged state-only; do copy undeclared "undeclared-$d"; done
run ws-new native undecl declared-with-the-upgrade.txt
run ws-new native redo computed-again.txt
run ws-new native redo2 computed-again-choices.txt
run ws-new native base computed-again-baseline.txt
run ws-new native example example.txt
rm -rf "$work"/ws-*/_build
