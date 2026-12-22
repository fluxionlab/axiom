#!/usr/bin/env bash
# compare.txt: each output of run-gates.sh on 0ce7c06 against cycle-52/lane-a-acceptor (bc2eda5); a copy of that directory's
# compare-gates.sh. Revision names, scratch paths, times and line numbers aside.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-53/whole-acceptor/compare-gates.sh 0ce7c06
set -uo pipefail
R=$1; E=docs/write-surface-closure/evidence; P=$E/cycle-52/lane-a-acceptor; O=$E/cycle-53/whole-acceptor
norm() { sed -E "s#$R|bc2eda5#REV#g; s#/private/tmp/[^ :]*/(src|outsider|axiom)/#.../\1/#g; s#/private/tmp/[^ :]*##g; s#[0-9.]+ ?(ms|s)\b#T#g; s#(\.mbti?:)[0-9]+(:[0-9]+)?#\1N#g; /^exit 0\$/d; /^\# .* on src\/ of REV\$/d" "$1"; }
one() { local d; if d=$(diff <(norm "$1") <(norm "$2")); then echo "same: $3"
  elif diff <(norm "$1" | sort) <(norm "$2" | sort) >/dev/null; then echo "same lines, other order: $3"
  else echo "DIFFERS: $3"; sed -n '1,80p' <<<"$d" | cut -c1-240 | sed 's/^/    /'; fi; }
for f in "$O"/gates/*.txt "$O"/closure/*.txt; do b=$(basename "$f"); case $b in compare.txt|m05*|b7-run*|outsider5*) continue;; esac
  d=$(basename "$(dirname "$f")"); c="$P/$d/${b//$R/bc2eda5}"
  [ -f "$c" ] && one "$c" "$f" "$d/$b" || echo "no counterpart: $d/$b"; done
