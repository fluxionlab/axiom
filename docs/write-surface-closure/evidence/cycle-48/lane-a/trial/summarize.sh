#!/usr/bin/env bash
# Cycle 48 lane A: summary of one run of the instrumented tree (instrument.py).
# usage: bash summarize.sh <raw output of `moon test` in the instrumented tree>
# The raw output is not kept (one TRIAL48 line per statement); this prints the
# test totals, the comparisons counted by result and by site, and every line
# whose result is not `binding=same` with `manifest=same` or `no-manifest`.
set -uo pipefail
RAW=${1:?raw output}
echo "## test totals"
grep -E '^Total tests:' "$RAW"
echo "## comparisons: $(grep -c '^TRIAL48 ' "$RAW")"
echo "## by result (binding, manifest)"
grep '^TRIAL48 ' "$RAW" | sed -E 's/^TRIAL48 site=[^ ]+ target=[^ ]+ used=[^ ]+ //; s/MISMATCH\([^)]*\)/MISMATCH/g' | sort | uniq -c
echo "## by site"
grep '^TRIAL48 ' "$RAW" | sed -E 's/^TRIAL48 site=([^ ]+) .*/\1/' | sort | uniq -c
echo "## targets of kind properties, with the name used (distinct)"
grep '^TRIAL48 ' "$RAW" | grep ' target=properties:' | sed -E 's/^TRIAL48 site=[^ ]+ //' | sort | uniq -c
echo "## every line that is not (binding=same, manifest=same|no-manifest), distinct with count"
grep '^TRIAL48 ' "$RAW" | grep -vE 'binding=same manifest=(same|no-manifest)$' | sort | uniq -c
exit 0
