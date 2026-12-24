#!/usr/bin/env bash
# Acceptor's independent reverse substitution, contract 3 class B rules 1-3 in order (cycle 27).
set -u
S=/private/tmp/claude-501/s/189661908435/scratchpad/c27acc
H=${1:-b536eba}; ACC=storage   # accessor name as a constant
cd $S/clone
L=$(git diff --name-only e225a67 "$H" -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**')
echo "population files: $(echo "$L" | wc -l)"
echo "precondition: baseline occurrences of '.${ACC}(' in tests and executable docs:"
git grep -c "\.${ACC}(" e225a67 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**' | wc -l | sed 's/^/  files with a hit: /'
git grep -o "\.${ACC}(" e225a67 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**' | wc -l | sed 's/^/  occurrences: /'
rm -rf $S/rev; mkdir -p $S/rev; git archive "$H" | tar -x -C $S/rev
cd $S/rev
for f in $L; do
  [ -f "$f" ] || continue
  # rule 2: drop the extra capability argument with its trailing comma and whitespace
  perl -0pi -e 's/\@kernel\.Cap::mint\(\),\s*//g; s/\@kernel\.Cap::mint\(\)//g' "$f"
  # rule 1: accessor call -> field read (newlines / trailing comma allowed inside the parens)
  ACC=$ACC perl -0pi -e 'my $a=$ENV{ACC}; s/\.\Q$a\E\(\s*\@kernel\.Cap::mint\(\)\s*,?\s*\)/.$a/g' "$f"
done
# rule 3: facade form only in the three named files
for f in src/facade_test.mbt src/mesh_reference_archetype_test.mbt src/v2_routing_realtime_hierarchy_e2e_test.mbt; do
  perl -0pi -e 's/\@driver\.with_transaction\(/\@axiom.with_transaction(/g' "$f"
done
echo "files still mentioning kernel after reversal:"; grep -l 'kernel\.Cap' $L 2>/dev/null
export PATH="$HOME/.moon/bin:$PATH"; moon fmt >/dev/null 2>&1; echo "fmt=$?"
cd $S/clone
same=0; new=0; differ=0
for f in $L; do
  if ! git cat-file -e e225a67:"$f" 2>/dev/null; then echo "NEW $f"; new=$((new+1)); continue; fi
  if git show e225a67:"$f" | cmp -s - "$S/rev/$f"; then same=$((same+1)); else
    differ=$((differ+1)); echo "DIFFERS $f"; git show e225a67:"$f" | diff -U0 - "$S/rev/$f" | grep '^@@'
    if git show a54b1dd:"$f" | cmp -s - "$S/rev/$f"; then echo "  equals a54b1dd (pre-M-03) version after reversal"; else echo "  DIFFERS from a54b1dd version too"; fi
  fi
done
echo "identical=$same differ=$differ new=$new"
