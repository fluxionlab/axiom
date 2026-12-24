#!/usr/bin/env python3
"""usage: python3 -I compare.py   (next to the <probe>.{base,step}.txt files)

Groups the printed lines by step (the tag in brackets) and says for each step
whether it printed the same before and after the step, and the same on SQLite
and on PostgreSQL. For a step that differs, the lines only one side printed."""
import re
from pathlib import Path
here = Path(__file__).parent

def read(p):
    g, last = {}, {}
    for l in p.read_text(encoding="utf-8").splitlines()[1:]:
        m = re.match(r"(.*?) (sqlite|postgres)\b ?(.*)", l)
        if not m: continue
        lab, db, rest = m.groups()
        t = re.match(r"\[([^\]]*)\] ?(.*)", rest)
        tag = lab + " " + (t.group(1) if t else last.get((lab, db), "0"))
        last[(lab, db)] = t.group(1) if t else last.get((lab, db), "0")
        g.setdefault(tag, {}).setdefault(db, []).append(t.group(2) if t else rest)
    return g

for key in ("c42b", "c43b", "acc43", "c44b"):
    b, s = read(here / f"{key}.base.txt"), read(here / f"{key}.step.txt")
    print(f"== {key}")
    for tag in list(b) + [t for t in s if t not in b]:
        rb, rs = b.get(tag, {}), s.get(tag, {})
        same = rb == rs
        dbs = "sqlite=postgres" if rs.get("sqlite") == rs.get("postgres") else "sqlite/postgres differ"
        dbb = "" if rb.get("sqlite") == rb.get("postgres") else " (they differ before the step too)" 
        print(f"{'same   ' if same else 'CHANGED'} {tag} [{dbs}{dbb if dbs != 'sqlite=postgres' else ''}]")
        if not same:
            for mark, x, y in (("-", rb, rs), ("+", rs, rb)):
                rest = list(y.get("sqlite", []))
                for l in x.get("sqlite", []):
                    if l in rest: rest.remove(l)
                    else: print(f"          {mark} {l[:170]}")
