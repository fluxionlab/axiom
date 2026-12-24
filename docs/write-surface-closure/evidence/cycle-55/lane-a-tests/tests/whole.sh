# usage: [J=<programs at a time>] whole.sh <clone> <out dir> <rounds> <first round>: whole package native and js, under the lock of the full runs;
# begins each run once the pf table has fewer than 500 states, or after 300 s, and samples it.
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
cd "$1"; out=$2; mkdir -p "$out"
states() { zprint pfstatepl | awk '$1 == "pfstatepl" { print $(NF-2) }'; }
sessions() { PGPASSWORD=axiom psql -h 127.0.0.1 -p 55439 -U axiom -d axiom_default -Atqc "select sessions from pg_stat_database where datname = 'axiom_default'"; }
one() {
  local i=$1 t=$2 w=0
  while [ "$(states)" -ge 500 ] && [ $w -lt 300 ]; do sleep 2; w=$((w + 2)); done
  local from; from=$(states)
  local adm; adm=$(sessions)
  ( while :; do states; sleep 1; done > "$out/pf-$i-$t.txt" ) & local s=$!
  local b; b=$(date +%H:%M:%S)
  moon test --target "$t" ${J:+-j $J} > "$out/out-$i-$t.txt" 2>&1; local code=$?
  kill $s; wait $s 2>/dev/null
  grep -a '^\[fluxionlab.* failed' "$out/out-$i-$t.txt" > "$out/failed-$i-$t.txt"
  echo "== run $i $t${J:+ -j $J}: $(grep -a '^Total' "$out/out-$i-$t.txt")  exit $code from $b to $(date +%H:%M:%S)  waited $w s; pf states $from at the start, $(sort -n "$out/pf-$i-$t.txt" | tail -1) at the most  full for $(awk '$1 >= 10000' "$out/pf-$i-$t.txt" | wc -l | tr -d " ") s  connections to axiom_default $(($(sessions) - adm))  connection failures $(grep -c 'ConnectionFailed' "$out/failed-$i-$t.txt")" >> "$out/summary.txt"
}
export -f states sessions one; export out
for i in $(seq "$4" $(($4 + $3 - 1))); do for t in native js; do
  lockf -k /private/tmp/claude-501/s/189661908435/scratchpad/full-run.lock bash -c "one $i $t"
done; done
