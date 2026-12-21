#!/usr/bin/env bash
# Cycle 41 lane A acceptor, after the advisor. On a tree with the 85b5b54 FuzzJob fixture: after every Create dispatch,
# count _InteractionEvent_ rows whose text columns contain the job secret the oracle tracks (`sec`); print the rows once
# for job j1. Run without and with V1 (payload-channel.sh: the stored interaction payload keeps secret column keys).
# With V1 the secret is in the stored event payload after every Create, and the unmodified fuzz assertions still pass
# (payload-channel.txt): the baseline assertions never observed this channel.
# usage: bash ie-probe.sh <dir-of-mutate.py> <work tree with the 85b5b54 fixture>
set -u
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
MU="python3 -I $1/mutate.py"; cd "$2" || exit 1
FZ=src/async_computations/managed_effects_generative_fuzz_test.mbt
ANCHOR='      oracle.on_create_job(
        jid,
        aid,
        note,
        sec,'
PROBE='      let probe_ie = controller.find_records(@core.interaction_event_entity_name)
      let mut probe_hits = 0
      for r in probe_ie {
        if jid == "j1" {
          let keys : Array[String] = []
          r.fields.each(fn(k, v) { keys.push(k + "=" + (match v { @driver.SqlValue::Text(t) => t; _ => "<non-text>" })) })
          println("PROBE-SAMPLE " + keys.join(";"))
        }
        r.fields.each(fn(_k, v) {
          match v {
            @driver.SqlValue::Text(t) => if t.contains(sec) { probe_hits = probe_hits + 1 }
            _ => ()
          }
        })
      }
      println("PROBE-IE " + (if probe_hits > 0 { "secret-in-event" } else { "clean" }))
'"$ANCHOR"
OLD='      if !explicit_public.contains(col) {
        secret_set.set(col, true)'
NEW='      if false && !explicit_public.contains(col) {
        secret_set.set(col, true)'
run() { moon test --target native src/async_computations -f 'managed_effects_generative_fuzz (mulberry32*' 2>&1 | sed -E 's/\x1b\[[0-9;]*m//g' | grep -E 'PROBE-IE|PROBE-SAMPLE id=rec_3|Total tests' | cut -c1-330 | sort | uniq -c | sort -rn | head -4; }
git checkout -q -- src
$MU $FZ "$ANCHOR" "$PROBE" || exit 1
echo "### $(git rev-parse --short HEAD): probe only"; run
$MU src/runtime/controller.mbt "$OLD" "$NEW" || exit 1
echo "### $(git rev-parse --short HEAD): probe + V1"; run
git checkout -q -- src
