# usage: ci-run.sh <clone> <out prefix>: ci.sh once, under the lock of the full runs, with the table sampled every second
W=/private/tmp/claude-501/s/189661908435/scratchpad/c55ac-worker
s() { zprint pfstatepl | awk '$1 == "pfstatepl" { print $(NF-2) }'; }
w=0; while [ "$(s)" -ge 2000 ] && [ $w -lt 300 ]; do sleep 2; w=$((w + 2)); done
( while :; do echo "$(date +%H:%M:%S) $(s)"; sleep 1; done > "$2-pf.txt" ) & p=$!
b=$(date +%H:%M:%S); from=$(s)
(cd "$1" && bash scripts/ci.sh) > "$2-out.txt" 2>&1; code=$?
kill $p; wait $p 2>/dev/null
{ echo "ci.sh at $(git -C "$1" rev-parse --short HEAD), src $(git -C "$1" rev-parse HEAD:src): exit $code, $b to $(date +%H:%M:%S); waited $w s; pf states $from at the start, $(awk '{print $2}' "$2-pf.txt" | sort -n | tail -1) at the most, full for $(awk '$2 >= 10000' "$2-pf.txt" | wc -l | tr -d ' ') s"
  grep -a '^==>\|^Total\|^error' "$2-out.txt"; grep -a '^\[fluxionlab.* failed' "$2-out.txt" | cut -c1-600; } > "$2-summary.txt"
