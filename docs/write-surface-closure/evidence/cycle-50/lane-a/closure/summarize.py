#!/usr/bin/env python3
"""usage: python3 -I summarize.py <log file per package>...   Follows every recorded event (see instrument.py)."""
import sys
from collections import Counter, defaultdict
from pathlib import Path
rec, taken, hook, host = Counter(), Counter(), Counter(), Counter()
dropped, at_commit, no_end = Counter(), Counter(), Counter()
tests = []
bad = 0
for f in sys.argv[1:]:
    open_ = {}                      # ledger -> [kind, tx, [(owner, mode)...]] still in the ledger
    by_tx = defaultdict(set)
    hook_tx = defaultdict(int)
    for l in Path(f).read_text(encoding="utf-8", errors="replace").splitlines():
        if l.startswith("Total tests"): tests.append(f"{Path(f).stem}: {l}")
        i = l.find("W50|")
        if i < 0: continue
        p = l[i:].split("|")
        if p[1] == "rec":
            _, _, led, kind, tx, owner, mode, n = p
            n = int(n); rec[(kind, mode)] += n
            open_.setdefault(led, [kind, tx, []])[2] += [(owner, mode)] * n
            by_tx[tx].add(led)
        elif p[1] == "take":
            _, _, led, site, n = p
            got = open_.pop(led, [None, None, []])
            if len(got[2]) != int(n): bad += 1; print("MISMATCH", f, l)
            for owner, mode in got[2]: taken[(got[0], site, mode)] += 1
        elif p[1] == "hook": hook_tx[p[2]] += int(p[3])
        elif p[1] == "host": host["automatically created hosts"] += int(p[3])
        elif p[1] == "end":
            _, _, op, tx = p
            if tx in hook_tx: hook["hook context, " + op] += hook_tx.pop(tx)
            for led in by_tx.pop(tx, ()):
                if led in open_:
                    k, _, evs = open_.pop(led)
                    for owner, mode in evs: (at_commit if op == "commit" else dropped)[(k, mode, owner)] += 1
    for led, (k, tx, evs) in open_.items():
        for owner, mode in evs: no_end[(k, mode, owner)] += 1
    for tx, n in hook_tx.items(): hook["hook context, no end"] += n
def show(title, c):
    print(f"\n## {title}: {sum(c.values())}")
    for k, v in sorted(c.items(), key=lambda x: str(x[0])): print(f"{v:8d}  {' | '.join(k) if isinstance(k, tuple) else k}")
for t in tests: print(t)
show("recorded (context | who wrote)", rec)
show("taken for propagation (context | take site | who wrote)", taken)
show("dropped: still in the ledger when its transaction rolled back (context | who wrote | owner)", dropped)
show("still in the ledger when its transaction committed", at_commit)
show("still in the ledger, transaction never ended in the log", no_end)
show("not recorded: phase-1 hook contexts", hook)
show("not recorded: buffer of automatically created hosts", host)
r = sum(rec.values()); t = sum(taken.values()); d = sum(dropped.values()); c = sum(at_commit.values()); e = sum(no_end.values())
print(f"\nrecorded {r} = taken {t} + dropped on rollback {d} + left at commit {c} + no end {e} + residual {r - t - d - c - e}; take/ledger mismatches {bad}")
