#!/usr/bin/env bash
# compare.txt: each output of run-gates.sh on bc2eda5 against the previous one: cycle-51/lane-a-acceptor/gates (d60b266), and where that
# has none, cycle-51/lane-a2/gates (cc6e9c7). Revision names, scratch paths, times and line numbers aside.
# usage (repository root): bash .../compare-gates.sh <commit>
set -uo pipefail
R=$1; E=docs/write-surface-closure/evidence; P1=$E/cycle-51/lane-a-acceptor; P2=$E/cycle-51/lane-a2; O=$E/cycle-52/lane-a-acceptor
norm() { sed -E "s#$R|d60b266|cc6e9c7|bbcd3ee#REV#g; s#/private/tmp/[^ :]*/(src|outsider|axiom)/#.../\1/#g; s#/private/tmp/[^ :]*##g; s#[0-9.]+ ?(ms|s)\b#T#g; s#(\.mbti?:)[0-9]+(:[0-9]+)?#\1N#g; /^exit 0\$/d; /^\# .* on src\/ of REV\$/d" "$1"; }
one() { local d; if d=$(diff <(norm "$1") <(norm "$2")); then echo "same: $3  [$1]"
  elif diff <(norm "$1" | sort) <(norm "$2" | sort) >/dev/null; then echo "same lines, other order: $3  [$1]"
  else echo "DIFFERS: $3  [$1]"; sed -n '1,80p' <<<"$d" | cut -c1-240 | sed 's/^/    /'; fi; }
for f in "$O"/gates/*.txt "$O"/closure/*.txt; do b=$(basename "$f"); case $b in compare.txt|m05*|b7-run*) continue;; esac
  d=$(basename "$(dirname "$f")"); c=""
  for x in "$P1/$d/${b//$R/d60b266}" "$P2/$d/${b//$R/cc6e9c7}" "$P2/gates/$d/$b"; do [ -f "$x" ] && { c=$x; break; }; done
  [ -n "$c" ] && one "$c" "$f" "$d/$b" || echo "no counterpart: $d/$b"; done
for f in "$O"/gates/b7-$R/*; do c="$P2/gates/b7-cc6e9c7/$(basename "$f")"; [ -f "$c" ] && one "$c" "$f" "b7/$(basename "$f")" || echo "no counterpart: b7/$(basename "$f")"; done
