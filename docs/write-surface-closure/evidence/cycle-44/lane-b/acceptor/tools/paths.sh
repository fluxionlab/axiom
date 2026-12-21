#!/bin/bash
# writes 05-paths.txt; run from the clean clone root. usage: paths.sh <scratch>
S=$1
NEW="src/async_computations/engine.mbt:123 src/async_computations/engine.mbt:168 src/async_computations/engine.mbt:301 src/async_computations/external_process.mbt:908 src/async_computations/outbox.mbt:1790 src/async_computations/scheduled_trigger.mbt:376 src/async_computations/scheduled_trigger.mbt:524 src/async_computations/scheduled_trigger.mbt:568 src/migration/fault_injector.mbt:490 src/migration/fault_injector.mbt:502 src/migration/fault_injector.mbt:550 src/migration/fault_injector.mbt:565"
MIG=$(sed -n '/^== union/,$p' $S/p1-after.txt | awk -F'\t' '$1=="REPORT"{print $2}' | grep '^src/migration/' | grep -v fault_injector | grep -v ':2784$')
echo "# 1. one shortest P1 path (extended tables) to each of the 12 new reports"
python3 -I $S/tools/path.py $S/disp/tables $NEW
echo; echo "# 2. cycle-41 'reached, not reported' dispatch points: reached by entries? and reports below each"
python3 -I $S/tools/below.py $S/disp/tables src/async_computations/engine.mbt:380 src/async_computations/engine.mbt:408 src/async_computations/engine.mbt:432 src/async_computations/external_process.mbt:1057 src/async_computations/external_process.mbt:1278 src/async_computations/outbox.mbt:1983 src/async_computations/scheduled_trigger.mbt:1006 src/async_computations/scheduled_trigger.mbt:1042
echo; echo "# 3. population rows reaching each third-batch migration declaration (static edges of chain tables, upward); recompute_executor.mbt:2784 is first-batch row 6"
python3 -I $S/tools/up.py $S/chain/tables "src/migration/diff.mbt:3963=TR-086,src/migration/diff_validation.mbt:1459=TR-087,src/migration/migrate.mbt:389=TR-093" $MIG
