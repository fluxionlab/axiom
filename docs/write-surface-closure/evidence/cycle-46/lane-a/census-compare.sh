#!/usr/bin/env bash
# Cycle 46 lane A worker: the 29 statement sites of census.txt section (0) (step commit) against the cycle-45
# acceptor's census-statements-04e0447.txt, site by site: file, enclosing function and statement text, line
# numbers left out. Usage (lane worktree root): bash docs/write-surface-closure/evidence/cycle-46/lane-a/census-compare.sh
D=docs/write-surface-closure/evidence
norm() { grep -E '^src/' | sed -E 's/^(src\/[^:]+):[0-9]+:? in \[(.*)\]: *(.*)$/\1 | \2 | \3/' | sed -E 's/ +/ /g'; }
diff <(norm < $D/cycle-45/lane-a/acceptor/census-statements-04e0447.txt) \
     <(sed -n '/^## (0)/,/^statement sites/p' $D/cycle-46/lane-a/census.txt | norm) \
  && echo "sites compared: $(sed -n '/^## (0)/,/^statement sites/p' $D/cycle-46/lane-a/census.txt | norm | wc -l | tr -d ' '); file, enclosing function and statement text identical"
