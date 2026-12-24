D=docs/write-surface-closure/evidence/cycle-6/derive; P=docs/write-surface-closure/population.md; S=$1
reset(){ git checkout -q fdca4de9 -- docs; rm -f $D/classified.d/zz*.py; }
rg(){ bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE $S/gen-out 2>&1 | tail -3; }
cmpto(){ git show $1:$P | diff - $S/gen-out/population.md | grep '^>' | grep -oE '^> \| [A-Z]+-[0-9]+' | tr '\n' ' '; echo "($(git show $1:$P | diff - $S/gen-out/population.md | grep -c '^[<>]') differing lines against $1)"; }
echo '## G1 new classified.py, without the input of this step: must be the population of the start'
reset; rm $D/classified.d/c55-r1.py; rg; cmpto 21e7066f
echo '## G2 a text for SC-010 and TR-036, by the old and by the new classified.py: must be equal, and change those two rows only'
reset; rm $D/classified.d/c55-r1.py
printf "AGAIN = {'SC-010': ('本项关闭（处置：加闸）', 'CONTROL'), 'TR-036': ('由声明驱动的框架写', 'CONTROL')}\n" > $D/classified.d/zz-control.py
rg; cmpto 21e7066f; cp $S/gen-out/population.md $S/g2-new.md
git show 21e7066f:$D/classified.py > $D/classified.py; rg; cmp $S/gen-out/population.md $S/g2-new.md && echo 'old and new classified.py: identical'
echo '## G3 a function for TR-036: changes that row only'
reset; printf "AGAIN = {'TR-036': ('由声明驱动的框架写', lambda b: b.replace('写集', 'CONTROL', 1))}\n" > $D/classified.d/zz-control.py; rg; cmpto fdca4de9
echo '## G4 a function for a row that is not adjudicated (HX-077), and for a row that does not exist'
reset; printf "AGAIN = {'HX-077': ('由声明驱动的框架写', lambda b: b + 'x')}\n" > $D/classified.d/zz-control.py; rg 
reset; printf "AGAIN = {'SC-999': ('由声明驱动的框架写', lambda b: b + 'x')}\n" > $D/classified.d/zz-control.py; rg
echo '## G5 an old sentence of this step that is not in the basis: must fail'
reset; sed -i '' "s/在那里它只用来派生/在那里它仅用来派生/" $D/classified.d/c55-r1.py; rg
echo '## G6 a function that gives nothing'
reset; printf "AGAIN = {'TR-036': ('由声明驱动的框架写', lambda b: None)}\n" > $D/classified.d/zz-control.py; rg
reset
