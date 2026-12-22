#!/usr/bin/env bash
# compare.txt: each output of run-gates.sh against the acceptor's output on 7b1c270 (cycle-48/lane-a/acceptor), revision
# names, scratch paths, times, line numbers of src/ and the closing "exit 0" of a log aside. "same lines, other order":
# the two databases of a probe print in turn, and the turn is not fixed.
# usage (repository root): bash .../compare-gates.sh <step-commit>
set -uo pipefail
R=$1; E=docs/write-surface-closure/evidence; A=$E/cycle-48/lane-a/acceptor; O=$E/cycle-50/lane-a/gates
norm() { sed -E "s#$R|7b1c270|85caee0#REV#g; s#/private/tmp/[^ :]*/(src|outsider|axiom)/#.../\1/#g; s#/private/tmp/[^ :]*##g; s#[0-9.]+ ?(ms|s)\b#T#g; s#(\.mbti?:)[0-9]+(:[0-9]+)?#\1N#g; /^exit 0\$/d; /^\# .* on src\/ of REV\$/d" "$1"; }
one() { # <counterpart> <file> <name>
  local d; if d=$(diff <(norm "$1") <(norm "$2")); then echo "same: $3"
  elif diff <(norm "$1" | sort) <(norm "$2" | sort) >/dev/null; then echo "same lines, other order: $3"
  else echo "DIFFERS: $3"; sed -n '1,40p' <<<"$d" | cut -c1-240 | sed 's/^/    /'; fi
}
{ for f in "$O"/*.txt; do b=$(basename "$f"); [ "$b" = compare.txt ] && continue; o=$A/${b//$R/7b1c270}; o=${o/42-adapted/42}
    if [ -f "$o" ]; then one "$o" "$f" "$b"; else echo "no counterpart: $b"; fi; done
  for f in "$O"/b7-$R/*; do one "$A/b7-7b1c270/$(basename "$f")" "$f" "b7/$(basename "$f")"; done
} > $O/compare.txt
