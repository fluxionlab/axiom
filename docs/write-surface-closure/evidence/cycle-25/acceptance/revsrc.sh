S=/private/tmp/claude-501/s/189661908435/scratchpad/acc25
cd $S/head
F=$(git diff --name-only a54b1dd 254b1e4 -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/internal/*')
rm -rf $S/revsrc; mkdir -p $S/revsrc; git archive HEAD | tar -x -C $S/revsrc
cd $S/revsrc
for f in $F; do perl -0pi -e 's/^[ \t]*_cap : \@kernel\.Cap,\n//mg; s/\@kernel\.Cap::mint\(\),\s*//g; s/\@kernel\.Cap::mint\(\)//g' "$f"; done
moon fmt >/dev/null 2>&1; echo fmt=$?
cd $S/head
for f in $F; do if git show a54b1dd:"$f" | cmp -s - $S/revsrc/$f; then echo "SAME $f"; else echo "DIFF $f"; git show a54b1dd:"$f" | diff - $S/revsrc/$f | head -10; fi; done
