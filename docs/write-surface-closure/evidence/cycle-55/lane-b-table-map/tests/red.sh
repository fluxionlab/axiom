. /private/tmp/claude-501/s/189661908435/scratchpad/c55at-worker/env.sh
cd $W/red
for t in native js; do
 for f in 'the mapping *' 'the graph a controller*' 'timers set at once*' 'a timer: the context*'; do
  echo "== $t src ee694b70 '$f'"; bash scripts/escape-proof.sh --target $t src ee694b70 "$f" 2>&1 | grep -aE '^Total|ESCAPE-PROOF|\("[^"]*"\) failed' | sed -E 's/FAILED:.*//'
 done
done
