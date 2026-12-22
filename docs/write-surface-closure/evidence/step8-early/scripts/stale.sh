SC=docs/write-surface-closure/evidence/cycle-37/review-c36/stale_check.py
for a in '0 sink-encl' '0 all-edges2' '2 all-edges2'; do set -- $a; python3 -B $SC --at $1 $T/$2.tsv ${REV:-HEAD} | tail -1; echo "exit=${PIPESTATUS[0]}"; done
