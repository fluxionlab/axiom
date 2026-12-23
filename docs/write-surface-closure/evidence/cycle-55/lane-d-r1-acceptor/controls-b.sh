# G8: the other path of AGAIN, a row locked in calibration.py (TR-115). usage (clone at fdca4de9): controls-b.sh <scratch>
D=docs/write-surface-closure/evidence/cycle-6/derive; P=docs/write-surface-closure/population.md; S=$1
rg(){ bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE $S/g8 2>&1 | tail -1; }
changed(){ git show fdca4de9:$P | diff - $S/g8/population.md | grep '^>' | cut -c1-12; }
C="'交互之内的写（属第 2、3 项）'"
echo '## G8 a text for TR-115 (locked in calibration.py), new classified.py'
printf "AGAIN = {'TR-115': ($C, 'CONTROL')}\n" > $D/classified.d/zz-control.py; rg; changed; cp $S/g8/population.md $S/g8-text.md
echo 'old classified.py, without the input of this step, against the new one without it'
mv $D/classified.d/c55-r1.py $S/; rg; cp $S/g8/population.md $S/g8-new.md; git show 21e7066f:$D/classified.py > $D/classified.py; rg; cmp $S/g8/population.md $S/g8-new.md && echo identical
git checkout -q fdca4de9 -- docs
echo 'a function for TR-115'
printf "AGAIN = {'TR-115': ($C, lambda b: b[:20] + 'CONTROL' + b[20:])}\n" > $D/classified.d/zz-control.py; rg; changed
rm $D/classified.d/zz-control.py
