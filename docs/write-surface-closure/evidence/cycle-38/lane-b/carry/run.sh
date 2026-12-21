#!/usr/bin/env bash
# M-04 step (2a0): the control of the carry.py --bases fix (review ledger N-49 (3)). One-off, not a gate.
# usage (from the repository root): bash run.sh <out-dir> <scratch-dir>
# Runs the cycle 29 script and this directory's copy with the same arguments as the M-03-end comparison of cycle 34
# (population and target 9043118, default base 0a81e35, --bases evidence/cycle-34/bases.tsv) and writes, per script,
# the verdict and reasons of every row (rows-<script>.tsv) and the summary of the copy; control.txt lists the 12 rows of
# the control (HX-002, HX-042, HX-044-HX-051, HX-124, SN-007), every row whose verdict differs between the two runs,
# and the number of rows with an `unresolved-*` reason in each run.
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
mkdir -p "$1" "$2"; OUT=$(cd "$1" && pwd); SC=$(cd "$2" && pwd)
E=docs/write-surface-closure/evidence
ARGS=(--pop 9043118:docs/write-surface-closure/population.md --base 0a81e35 --bases $E/cycle-34/bases.tsv --target 9043118)
for s in cycle-29 cycle-38/lane-b/carry; do
  tag=$( [ $s = cycle-29 ] && echo cycle29 || echo lane-b)
  rm -rf "$SC/$tag"
  echo "\$ python3 -I $E/$s/carry.py ${ARGS[*]} --work <scratch> --out <scratch>" >> "$OUT/run.txt"
  python3 -I $E/$s/carry.py "${ARGS[@]}" --work "$SC/work" --out "$SC/$tag" > "$SC/$tag.log" 2>&1
  echo "exit=$?" >> "$OUT/run.txt"
  cut -f1-3 "$SC/$tag/rows.tsv" > "$OUT/rows-$tag.tsv"
  grep -E '^rows [0-9]+:' "$SC/$tag/summary.txt" | sed "s/^/$tag: /" >> "$OUT/run.txt"
done
cp "$SC/lane-b/summary.txt" "$OUT/summary-lane-b.txt"
{
  echo "# the 12 rows of the control: cycle 29 script, then this copy (id, verdict, reasons)"
  for id in HX-002 HX-042 HX-044 HX-045 HX-046 HX-047 HX-048 HX-049 HX-050 HX-051 HX-124 SN-007; do
    grep -P "^$id\t" "$OUT/rows-cycle29.tsv" | sed 's/^/cycle29\t/'
    grep -P "^$id\t" "$OUT/rows-lane-b.tsv" | sed 's/^/lane-b\t/'
  done
  echo "# every row whose verdict differs between the two runs (id, cycle 29, this copy)"
  join -t$'\t' <(cut -f1,2 "$OUT/rows-cycle29.tsv" | sort) <(cut -f1,2 "$OUT/rows-lane-b.tsv" | sort) | awk -F'\t' '$2!=$3'
  echo "# rows with an unresolved-* reason"
  for t in cycle29 lane-b; do echo "$t $(grep -c 'unresolved-' "$OUT/rows-$t.tsv" || true)"; done
} > "$OUT/control.txt"
cat "$OUT/control.txt"
