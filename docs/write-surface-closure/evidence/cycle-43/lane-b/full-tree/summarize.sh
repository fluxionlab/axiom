#!/usr/bin/env bash
# usage: summarize.sh <log>
# From a full-run log of the C1 tree: the test totals, then per channel the number of check calls, events checked,
# events rejected, events on a record other than the computation's own, and calls whose matched ledger positions do
# not increase; then the ledger entries never matched; then every line with a rejection.
L="$1"
grep -E "^Total tests|exit=" "$L"
grep "^W43|" "$L" | awk -F'|' '
  { ch=$2; calls[ch]++
    for (i=4; i<=NF; i++) { split($i, kv, "="); v[kv[1]]=kv[2] }
    ev[ch]+=v["n"]; rj[ch]+=v["rej"]; un[ch]+=v["unused"]; nt[ch]+=v["nt"]
    if (v["ord"]=="noninc") ni[ch]++
    delete v }
  END { printf "%-20s %8s %8s %6s %8s %10s %8s\n", "channel", "calls", "events", "rej", "unused", "nontarget", "noninc"
        for (c in calls) printf "%-20s %8d %8d %6d %8d %10d %8d\n", c, calls[c], ev[c], rj[c], un[c], nt[c], ni[c] }'
echo "-- unchecked migration outputs (no context passed): $(grep -c '^W43|migration-unchecked' "$L")"
echo "-- lines with rej>0:"
grep "^W43|" "$L" | grep -v "|rej=0|" || true
