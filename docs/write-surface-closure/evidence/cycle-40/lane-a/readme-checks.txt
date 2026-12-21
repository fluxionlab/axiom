# README.mbt.md at d9076f6: forms that must not appear (acceptance record lane A next step, item 1)
git grep -c -F '@test_support' d9076f6 -- README.mbt.md: 0
git grep -c -F 'TestCap' d9076f6 -- README.mbt.md: 0
git grep -c -F '@kernel.Cap' d9076f6 -- README.mbt.md: 0
git grep -c -F 'test_writer' d9076f6 -- README.mbt.md: 0
git grep -c -F 'TestWriter' d9076f6 -- README.mbt.md: 0
# direct-write calls left in README code blocks (ctrl./rt./ctrl_v1. ... .create_fact etc. other than wctx.)
[grep done]

# raw README diff (no reversal): git diff -U0 e225a67 d9076f6 -- README.mbt.md, baseline side of each hunk vs the C2-01..C2-06 ranges (55-327, 335-489, 499-700, 708-865, 873-1200, 1215-1236) and lines 314, 322
hunk baseline 97-97 (n=0): C2-01
hunk baseline 101-101 (n=1): C2-01
hunk baseline 227-227 (n=0): C2-01
hunk baseline 232-237 (n=6): C2-01
hunk baseline 239-239 (n=1): C2-01
hunk baseline 241-244 (n=4): C2-01
hunk baseline 246-246 (n=1): C2-01
hunk baseline 251-259 (n=9): C2-01
hunk baseline 287-293 (n=7): C2-01
hunk baseline 314-314 (n=1): C2-01
hunk baseline 322-322 (n=1): C2-01
hunk baseline 374-374 (n=0): C2-02
hunk baseline 387-387 (n=1): C2-02
hunk baseline 420-420 (n=0): C2-02
hunk baseline 423-429 (n=7): C2-02
hunk baseline 517-517 (n=0): C2-03
hunk baseline 578-578 (n=1): C2-03
hunk baseline 600-600 (n=0): C2-03
hunk baseline 606-609 (n=4): C2-03
hunk baseline 611-614 (n=4): C2-03
hunk baseline 717-717 (n=0): C2-04
hunk baseline 719-719 (n=1): C2-04
hunk baseline 720-720 (n=0): C2-04
hunk baseline 728-728 (n=0): C2-04
hunk baseline 733-736 (n=4): C2-04
hunk baseline 738-743 (n=6): C2-04
hunk baseline 745-750 (n=6): C2-04
hunk baseline 775-775 (n=1): C2-04
hunk baseline 784-784 (n=0): C2-04
hunk baseline 845-850 (n=6): C2-04
hunk baseline 977-977 (n=0): C2-05
hunk baseline 983-983 (n=1): C2-05
hunk baseline 1041-1041 (n=0): C2-05
hunk baseline 1044-1050 (n=7): C2-05
hunk baseline 1125-1130 (n=6): C2-05
hunk baseline 1217-1219 (n=3): C2-06
hunk baseline 1221-1221 (n=0): C2-06
hunk baseline 1223-1229 (n=7): C2-06
hunk baseline 1231-1235 (n=5): C2-06
hunks: 39; outside: 0
