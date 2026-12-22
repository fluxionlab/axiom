#!/usr/bin/env bash
# Cycle 48 lane A worker: two inherited artifacts that stop short on the step commit, run once in adapted form.
#  (1) The cycle-46 acceptor's variant P9 (mut46.py: the pin removed on handle_async_return). Its anchor ends with
#      the first words of the comment this step deletes, so it matches 0 times on the step commit. The adapted
#      variant is the same replacement with the anchor ending at the next line that is still there
#      (`  let use_for_update`); nothing else of mut46.py is changed.
#  (2) The review's probe 04 (evidence/cycle-46/review-c46/04-manifest-order-probe_wbtest.mbt.txt). Its scenario E1
#      starts by installing a schema that declares both Properties(Acct, [note, name]) and Acct_name.note without
#      catching an error, so the test stops there on the step commit and scenario E2 never runs. The adapted probe
#      prints the outcome of that install instead of raising, skips the rest of E1 when it is refused, and runs E2
#      unchanged.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-48/lane-a/adapted-runs.sh <step-commit> <absolute scratch-dir>
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
R=$1; S=$2
REPO=$(git rev-parse --show-toplevel); cd "$REPO"
E=docs/write-surface-closure/evidence
O=$E/cycle-48/lane-a/gates; W=$S/adapted48
mkdir -p "$O" "$W"

# (1)
python3 -I - "$E/cycle-46/lane-a/acceptor/mut46.py" "$W/mut46-p9-adapted.py" <<'PY'
import sys
src = open(sys.argv[1]).read()
old = '\\n  // The result is applied'
assert src.count(old) == 2, src.count(old)  # the anchor and its replacement, both in the P9 entry
open(sys.argv[2], "w").write(src.replace(old, '\\n  let use_for_update'))
PY
{ echo "# mut46.py with P9's anchor ending at '  let use_for_update' instead of the deleted comment, on $R";
  python3 -I "$W/mut46-p9-adapted.py" "$REPO" "$R" "$W/mut46" "P9" 2>&1; echo "exit=$?"; } > $O/mut46-p9-adapted-on-$R.txt
tail -n 2 $O/mut46-p9-adapted-on-$R.txt

# (2)
T=$W/tree-probe04; rm -rf "$T"; mkdir -p "$T"; git archive "$R" | tar -x -C "$T"
python3 -I - "$E/cycle-46/review-c46/04-manifest-order-probe_wbtest.mbt.txt" "$T/src/migration/rc46_manifest_order_probe_adapted_wbtest.mbt" <<'PY'
import sys
src = open(sys.argv[1]).read()
old = "  let _ = MigrationEngine::new().setup(ctrl1, options=SetupMigrationOptions::install())\n"
new = ("  let installed = try {\n"
       "    let _ = MigrationEngine::new().setup(ctrl1, options=SetupMigrationOptions::install())\n"
       "    \"accepted\"\n"
       "  } catch {\n"
       "    e => \"raised \" + @debug.to_string(e)\n"
       "  }\n"
       "  println(label + \" \" + scenario + \": v1 setup(install) \" + installed)\n"
       "  if installed != \"accepted\" {\n"
       "    println(label + \" \" + scenario + \": the rest of this scenario is skipped\")\n"
       "    return\n"
       "  }\n")
assert src.count(old) == 1, src.count(old)
open(sys.argv[2], "w").write(src.replace(old, new))
PY
cp "$T/src/migration/rc46_manifest_order_probe_adapted_wbtest.mbt" $O/rc46_manifest_order_probe_adapted_wbtest.mbt.txt
{ echo "# review probe 04, adapted (the install of v1 is caught and printed; E2 unchanged), on src/ of $R";
  (cd "$T" && moon test --target native src/migration/rc46_manifest_order_probe_adapted_wbtest.mbt 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│|^ *$'); echo "exit=$?"; } > $O/rc46_manifest_order_probe_adapted-$R.txt
grep -E '^Total tests' $O/rc46_manifest_order_probe_adapted-$R.txt
