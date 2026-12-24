#!/usr/bin/env bash
# compare.txt: each output of run-gates.sh against the cycle-50 acceptor's on 374a350 (b7: the cycle-50 worker's on 8e161af, whose summary equals the acceptor's), or the cycle-48 acceptor's on
# 7b1c270 where cycle 50 kept none. Revision names, scratch paths, times, line numbers of src/ and the closing "exit 0" of a
# log aside.  usage (repository root): bash .../compare-gates.sh <step-commit>
set -uo pipefail
R=$1; E=docs/write-surface-closure/evidence; N=$E/cycle-50/lane-a/acceptor; A=$E/cycle-48/lane-a/acceptor; O=$E/cycle-51/lane-a/gates
norm() { sed -E "s#$R|7b1c270|374a350|8e161af|85caee0#REV#g; s#/private/tmp/[^ :]*/(src|outsider|axiom)/#.../\1/#g; s#/private/tmp/[^ :]*##g; s#[0-9.]+ ?(ms|s)\b#T#g; s#(\.mbti?:)[0-9]+(:[0-9]+)?#\1N#g; /^exit 0\$/d; /^\# .* on src\/ of REV\$/d" "$1"; }
one() { # <counterpart> <file> <name>
  local d; if d=$(diff <(norm "$1") <(norm "$2")); then echo "same: $3  [$1]"
  elif diff <(norm "$1" | sort) <(norm "$2" | sort) >/dev/null; then echo "same lines, other order: $3  [$1]"
  else echo "DIFFERS: $3  [$1]"; sed -n '1,60p' <<<"$d" | cut -c1-240 | sed 's/^/    /'; fi
}
{ for f in "$O"/*.txt; do b=$(basename "$f"); [ "$b" = compare.txt ] && continue
    c=""; for o in "$N/gates/${b//$R/374a350}" "$A/${b//$R/7b1c270}" "$A/$(sed 's/42-adapted/42/' <<<"$b")"; do [ -f "$o" ] && { c=$o; break; }; done
    if [ -n "$c" ]; then one "$c" "$f" "$b"; else echo "no counterpart: $b"; fi; done
  for f in "$O"/b7-$R/*; do one "$E/cycle-50/lane-a/gates/b7-8e161af/$(basename "$f")" "$f" "b7/$(basename "$f")"; done
} > $O/compare.txt
