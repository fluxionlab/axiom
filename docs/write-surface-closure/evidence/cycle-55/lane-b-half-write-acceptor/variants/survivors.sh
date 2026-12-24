S=/private/tmp/claude-501/s/189661908435/scratchpad/c55aj-acceptor
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
one() { cd $S/vrun/$1; git checkout -q -- src; python3 -B $S/var/variant.py $2 || return; shift; v=$1; shift
  for f in "$@"; do while [ "$(zprint pfstatepl | awk 'END{print $7}')" -gt 6000 ]; do sleep 5; done
    out=$(perl -e 'alarm 100; exec @ARGV' moon test --target native $f 2>&1 </dev/null); echo "== $v native $f: $(grep -aE '^Total' <<<"$out" || echo none)"; grep -aoE '\("[^"]*"\) failed' <<<"$out" | sort -u | sed 's/^/     /'; done; }
cd $S/vrun/0
B="$(grep -lE 'atomic_compare_and_set|atomic_increment' -r src --include='*test.mbt' | grep -v 'write_takes_effect\|write_whole' | tr '\n' ' ')"
M="$(grep -lE 'emitted' -r src --include='*test.mbt' | grep -v 'write_whole' | tr '\n' ' ')"
one 0 O6-baseline-of-a-comparison-that-failed $B > $S/surv.0 & one 1 O7-baseline-stays-after-a-deletion $B > $S/surv.1 & one 2 O8-emitted-of-a-hook-lost $M > $S/surv.2 & wait; echo done
