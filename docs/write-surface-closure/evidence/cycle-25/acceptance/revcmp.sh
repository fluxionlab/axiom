#!/bin/bash
# Acceptor's independent reverse substitution for contract 3 class B (cycle 25).
S=/private/tmp/claude-501/s/189661908435/scratchpad/acc25
cd $S/head
rm -rf $S/rev; mkdir -p $S/rev; git archive HEAD | tar -x -C $S/rev
L=$(cat $S/out/rev-files.txt)
cd $S/rev
for f in $L; do perl -0pi -e 's/\@kernel\.Cap::mint\(\),\s*//g; s/\@kernel\.Cap::mint\(\)//g' "$f"; done
echo "files still mentioning kernel after reversal:"; grep -l kernel $L < /dev/null
moon fmt >/dev/null 2>&1; echo "fmt=$?"
cd $S/head
same=0; new=0; differ=0
for f in $L; do
  if ! git cat-file -e e225a67:"$f" 2>/dev/null; then echo "NEW $f"; new=$((new+1)); continue; fi
  if git show e225a67:"$f" | cmp -s - "$S/rev/$f"; then same=$((same+1)); else
    differ=$((differ+1)); echo "DIFFERS $f"; git show e225a67:"$f" | diff -U0 - "$S/rev/$f" | grep '^@@'
    # same file reversed vs the pre-step commit a54b1dd version
    if git show a54b1dd:"$f" | cmp -s - "$S/rev/$f"; then echo "  equals a54b1dd version after reversal"; else echo "  DIFFERS from a54b1dd version too"; fi
  fi
done
echo "identical=$same differ=$differ new=$new"
