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
