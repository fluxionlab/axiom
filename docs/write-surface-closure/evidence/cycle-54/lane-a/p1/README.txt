P1 of D-19 on M4 (4219524; before it a71651b and 39cf46a), M-04 step (7), run again at the start of batch A1 of step (8).

run.sh is evidence/cycle-53/lane-a-rework/p1/run.sh with the output directory changed. read-sites.tsv holds the judged read sites with the lines of a71651b;
read_sites_at.py moves them to the commit asked for, and stops when a block that holds one has changed.
Command (repository root): TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-54/lane-a/p1/run.sh 4219524
Output: p1.txt (stale_check first, then the two groups of entries), dispatch-log.txt, chain/.

The stop points whose text changed since a71651b, read on 4219524 branch by branch. The other guarded declarations are unchanged.
ComputationContext::create_owned_entity (src/runtime/protocol.mbt:856), upsert_owned_entity_by_key (:975), create_owned_relation (:1066) and
  ensure_group_host_by_key (:1164): one argument of the row entrance is now the context's now_ms, which was its insert_clock_ms; that field is gone with the
  second clock (8adf0d1). What the caller gives is copied (:862, :982 and :983, :1074, :1171 and :1172), then the rule is asked for the copy (:863, :984,
  :1075, :1173), before anything is read or written; refused, it raises. The only write is the row entrance with the copies (:868, :1018, :1080, :1181);
  in upsert_owned_entity_by_key the settled values of a sequence column are taken out of the copy first (:991) and compared after (:1032).
apply_computation_output (src/runtime/scheduler.mbt:1520), a declaration that makes requests and is not a stop: on_async_scheduled is given a copy of the
  target (:1539; 69ce3fb). Nothing else in it changed.

Read on a71651b, unchanged since: update_owned_entity (:930) copies the condition and the patch (:938, :939), then asks the rule for the columns of the copy
  (:940); no settled value: the copies go to update_in_tx (:953); settled values: the rows found are compared first, a patch that is then empty returns
  without a write, and the rows are compared again after the write. delete_owned_entity (:1041) copies the condition (:1047), asks the rule (:1048) and
  calls delete_in_tx with the copy (:1051).
