P1 of D-19 on M4 (a71651b; before the rework 39cf46a, the same but for positions), M-04 step (7).

run.sh is evidence/cycle-53/lane-a-rework/p1/run.sh with the output directory changed; read-sites.tsv has the lines of M4.
Command (repository root): TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-54/lane-a/p1/run.sh a71651b
Output: p1.txt (stale_check first, then the two groups of entries), dispatch-log.txt, chain/.
On 5f3fc84, before the fix of this step, the two union lines were the same.

The stop points whose text changed since 39cf46a, read on a71651b branch by branch. There are two; the other guarded declarations are unchanged.
ComputationContext::update_owned_entity (src/runtime/protocol.mbt:941): the condition and the patch are copied (:949, :950), then the rule is asked
  for the columns of the copy (:951), before anything is read or written. Refused: it raises. No settled sequence value: the copies go to update_in_tx.
  Settled values: the rows the copy of the condition finds are compared first, a patch that is then empty returns without a write, otherwise the same
  update_in_tx, and the rows are compared again. No branch reads the arguments again.
ComputationContext::delete_owned_entity (src/runtime/protocol.mbt:1052): the condition is copied (:1058), then the rule is asked (:1059); the only
  other statement is delete_in_tx with the copy.
