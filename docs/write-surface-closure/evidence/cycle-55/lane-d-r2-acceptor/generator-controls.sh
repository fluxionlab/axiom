#!/usr/bin/env bash
# The acceptor's own controls for AGAIN of classified.py (cycle 55 lane D, second step). One-off, not a gate.
# usage (repository root): generator-controls.sh <commit with the new classified.py> <commit with the former one>
set -o pipefail
repo=$(git rev-parse --show-toplevel); D=docs/write-surface-closure/evidence/cycle-6/derive
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git -C "$repo" archive 0a81e35 src | tar -x -C "$tmp"; git -C "$repo" archive "$1" docs/write-surface-closure | tar -x -C "$tmp"
cd "$tmp" && git init -q . && git add -A && git -c user.name=c -c user.email=c@localhost commit -qm c
cp $D/classified.py new.py; git -C "$repo" show "$2:$D/classified.py" > old.py
gen() { cp "$1.py" $D/classified.py; python3 -B $D/gen_population.py $D > "$2" 2> err; }
gen new base.md || { cat err; exit 1; }
cmp base.md docs/write-surface-closure/population.md && echo 'new classified.py, inputs as they are: population.md as committed'
gen old o.md && cmp o.md base.md && echo 'former classified.py, inputs as they are: the same'
run() { echo "== $1"; shift; local n=() a; for a in "$@"; do printf '%s\n' "${a#*=}" > "$D/classified.d/${a%%=*}"; n+=("$D/classified.d/${a%%=*}"); done
  if gen new out.md; then diff base.md out.md | grep -E '^> [|] [A-Z]+-[0-9]+ ' | python3 -c 'import sys,re
for l in sys.stdin: c=l[4:].split(" | "); print("  row", c[0], "| class", c[5], "| marks in order", re.findall("#[0-9]#", l))'
  else echo "  refused: $(tail -1 err | sed 's|/[^ ]*classified.d/|classified.d/|')"; fi; rm -f "${n[@]}"; }
F="由声明驱动的框架写"
run 'A1 three later files in a row, the class of the last' "c55-z1.py=AGAIN = {'SC-007': ('x1', '#1#')}" "c55-z2.py=AGAIN = {'SC-007': ('x2', '#2#')}" "c55-z3.py=AGAIN = {'SC-007': ('x3', lambda b: b + '#3#')}"
run 'A2 a row locked in calibration.py: a text, then a function that sees it' "c55-z1.py=AGAIN = {'TR-115': ('$F', '#1#')}" "c55-z2.py=def f(b):
    assert b.endswith('#1#')
    return b[:-3] + '#2#'
AGAIN = {'TR-115': ('$F', f)}"
run 'A3 a later file whose function expects what c55-r2 left of AD-003' "c55-r3.py=def f(b):
    assert b.startswith('裁定：第 55 圈，位置取自 f921c81。')
    return b + '#3#'
AGAIN = {'AD-003': ('$F', f)}"
run 'A4 the same function in c55-r10, which sorts before c55-r2' "c55-r10.py=def f(b):
    assert b.startswith('裁定：第 55 圈，位置取自 f921c81。'), 'not after c55-r2'
    return b + '#3#'
AGAIN = {'AD-003': ('$F', f)}"
run 'A5 twice in one file, with equal values' "c55-z1.py=AGAIN = {'AD-003': ('$F', ''), 'AD-003': ('$F', '')}"
run 'A6 twice in one file, in two AGAIN displays joined by **' "c55-z1.py=X = {'AD-003': ('$F', '#1#')}
AGAIN = {**X, 'AD-003': ('$F', '#2#')}"
run 'A7 not covered, as its comment says: |=' "c55-z1.py=AGAIN = {'AD-003': ('$F', '#1#')}
AGAIN |= {'AD-003': ('$F', '#2#')}"
run 'A8 an annotated assignment' "c55-z1.py=AGAIN : dict = {'AD-003': ('$F', '#1#'), 'AD-003': ('$F', '#2#')}"
run 'A9 a row nobody has adjudicated' "c55-z1.py=AGAIN = {'TR-072': ('$F', '#1#')}"
run 'A10 a row defined by a file after the one that adjudicates it again' "c55-z1.py=AGAIN = {'TR-072': ('$F', '#1#')}" "c55-z2.py=GROUPS = [('s', 'gz', 'c', 'x', 1)]
ROWS = {'TR-072': ('gz', 'reserve_sequence_range', '$F', 'b')}"
