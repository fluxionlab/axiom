patch_alias_wbtest.mbt.txt   run.sh <commit> <dir>: a rebuilt computation changes its patch after the rule was asked; patch-alias.txt on 5f3fc84,
                             patch-alias-with-copy.txt with a copy taken where the migration receives the output.
handed_over_test.mbt.txt, handed_over_wbtest.mbt.txt
                             What the kernel gives to application code, changed there. ZZ DIFF: the row differs from the run that changes nothing.
dispatch_test.mbt.txt        A dispatch: payload, metadata and options changed after the admission, by the caller, by a condition, by a policy
                             (ZZDISP, ZZD); the hooks that are given a transaction (ZZHOOK, ZZI).
handed-over.sh <commit> <dir>  runs the last three, native and js, SQLite and PostgreSQL; handed-over.txt is its output on 5f3fc84.
