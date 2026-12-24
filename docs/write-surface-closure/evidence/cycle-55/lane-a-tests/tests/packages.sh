# usage: packages.sh <clone> <file>: each package by itself, native and js, from a table below 500 states, with the states it adds
# Under the lock of the full runs, taken once for each package.
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
cd "$1"; export out=$2; : > "$out"
states() { zprint pfstatepl | awk '$1 == "pfstatepl" { print $(NF-2) }'; }
sessions() { PGPASSWORD=axiom psql -h 127.0.0.1 -p 55439 -U axiom -d axiom_default -Atqc "select sessions from pg_stat_database where datname = 'axiom_default'"; }
one() {
  local t=$1 d=$2 w=0; while [ "$(states)" -ge 500 ] && [ $w -lt 200 ]; do sleep 2; w=$((w + 2)); done
  local from adm b; from=$(states); adm=$(sessions); b=$(date +%s)
  ( while :; do states; sleep 1; done > "$out.pf" ) & local s=$!
  moon test --target "$t" "$d" > "$out.out" 2>&1; local code=$?
  kill $s; wait $s 2>/dev/null
  echo "$t $d: $(grep -a '^Total' "$out.out") exit $code, $(($(date +%s) - b)) s; states $from at the start, $(sort -n "$out.pf" | tail -1) at the most; connections to axiom_default $(($(sessions) - adm))" >> "$out"
}
export -f states sessions one
for t in native js; do for d in $(git ls-files 'src/**/moon.pkg' src/moon.pkg | xargs -n1 dirname); do
  grep -lq with_isolated_pg_db "$d"/*test.mbt 2>/dev/null || continue
  lockf -k /private/tmp/claude-501/s/189661908435/scratchpad/full-run.lock bash -c "one $t $d"
done; done
