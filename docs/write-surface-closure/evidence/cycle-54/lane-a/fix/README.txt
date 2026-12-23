What the application hands over, or is handed, while the kernel goes on using it. Ledger entry: docs/escaped-defects/2026-12-23-values-handed-over-stay-the-applications.md
Before the fix 5f3fc84; the fix 8e4231b; the last test 39cf46a. All commands from the repository root.

boundary.py [list]     Derives from the .mbti files every place where the kernel calls code of an application (callbacks, callback types and
                       fields, open traits), and what each returns; boundary.tsv has the verdict for each that returns something
                       changeable: the declaration that takes the copy, or why none is needed. Exit 1 when an entry has no verdict or a
                       call site named in boundary.tsv is not there. Output: boundary.txt (positions of 39cf46a).
variants.py <tree> <clone> [name...]
                       Takes away one copy at a time and runs the two test files. Output: variants.txt.
red-first.txt          escape-proof.sh of every new test on 5f3fc84, native and js.
nearest-5f3fc84.txt    escape-proof.sh of the nearest tests there were: green on 5f3fc84.
green.txt              The two test files on 39cf46a. ci.txt: the last lines of scripts/ci.sh on it.

The rework after the acceptance (lane-a-fix-acceptor/acceptance.md): red tests aa457b1, ee15767; fix 0738710; two cells added 0145ea2, a71651b.
inputs.py [tree] [list]
                       Derives from the .mbti files every parameter of a public function through which an application hands over something
                       changeable; inputs.tsv has the verdict for each. A row that says 副本 names the text the declaration must have, so a copy
                       that is taken out makes it exit 1; so does a parameter without a row. Output: inputs.txt.
                       What a verdict of reading rests on is written in the row: 没有用探针试 where no probe was run.
boundary.tsv           The two rows that said 登记 (external process handlers, after_dispatch) now say 副本.
green-given.txt        The four test files on a71651b, and that the locked ones and the interface files did not change.
red-first-given.txt    escape-proof.sh of the twelve new tests on 39cf46a, native and js. ci-given.txt: scripts/ci.sh on a71651b.
nearest-5f3fc84.txt    now has the nearest test of the write methods too.
variants-given.txt     66 variants, all caught. variants-again.txt: ten of earlier steps whose edit lies in a declaration this rework changed.

The rework after card 4 and the review c54 (N-134, N-138): red tests 31d75e2, b048bed; fixes 6aadde9, 286972c; tests of what had none 0e555f9.
Its proofs, probes and variants are in ../../lane-a-rework2/, its proposal.md says which is which.
rule-sites.tsv         Every call place of the five groups of rules (135, the output of ../../review-c54/rule_sites.py on 286972c) with where the
                       values the rule reads come from, and why. A row that says 副本 names the declaration and the locked test. The last two
                       rows are found from the sources of what is secret instead (../../lane-a-rework2/secret_readers.py).
                       Whether a value handed over is still used by a rule is answered here; inputs.tsv and boundary.tsv only say what is copied.
inputs.tsv             lookups of hydrate_lookups and the order of a Get query have rows of their own (副本); the rows that say 只读 now say why
                       no rule reads them. inputs.txt is of 286972c.

What is left open and only registered (N-128, OOS-38; the first is one row for the ledger):
  entry                                           what happens                                                         output
  OutboxEngine::claim_outbox_batch, topics        changed before the first of 3 statements: the changed topic is       probes/given-39cf46a.txt, ZG claim
                                                  claimed (claimed b). Only which rows this call takes.                (the same after the fix)
  Controller::dispatch and dispatch_internal      a payload item declared secret, changed before statements 1 to 7     probes/given-39cf46a.txt, ZG dispatch
    (dispatch_with_post_commit_depth)             of 19: the changed value is stored in clear in                       with a secret (the same after the fix)
                                                  _DispatchIdempotency_.context_json and returned; the audit row
                                                  is not affected.
  Controller::dispatch_event_source               the same order: secrets are collected at the start, the action       none: read only
    (dispatch_event_source_with_post_commit_depth)  reads the payload after statements have run
  BusinessTransactionScope::dispatch, inside      the same order                                                       none: read only
    Controller::run_in_business_transaction
  the read-only branch of the first and the       the same order, but this branch stores nothing: only what the call   none: read only
    last one (execute_readonly_get_dispatch)      returns can hold the changed value in clear
