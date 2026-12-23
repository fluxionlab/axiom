patch_alias_wbtest.mbt.txt   run.sh <commit> <dir>: a rebuilt computation changes its patch after the rule was asked; patch-alias.txt on 5f3fc84,
                             patch-alias-with-copy.txt with a copy taken where the migration receives the output.
handed_over_test.mbt.txt, handed_over_wbtest.mbt.txt
                             What the kernel gives to application code, changed there. ZZ DIFF: the row differs from the run that changes nothing.
dispatch_test.mbt.txt        A dispatch: payload, metadata and options changed after the admission, by the caller, by a condition, by a policy
                             (ZZDISP, ZZD); the hooks that are given a transaction (ZZHOOK, ZZI).
handed-over.sh <commit> <dir>  runs the last three, native and js, SQLite and PostgreSQL; handed-over.txt is its output on 5f3fc84.
given_test.mbt.txt, given_wbtest.mbt.txt
                             What the application hands over, changed before each statement of the call in turn (ZG: sequence, claim_outbox_batch,
                             fail_outbox, a dispatch with a secret; ZM: the parts of an approved diff, its deletions, the manifest, the handlers).
given.sh <commit> <dir>      runs both and the acceptor's zz_acc_test, native and js; given-39cf46a.txt before the rework, given-0145ea2.txt after it
                             (a71651b differs from 0145ea2 in one test only). FORGED is left in the rows of the two transaction scopes.
