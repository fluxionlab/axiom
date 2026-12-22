#!/usr/bin/env python3
"""Contract 3 class B for M-06: every difference between the baseline e225a67 and the reversed test files, with the baseline
declaration it lies in, and whether test-changes.md lists that range in a section of M-06 (a cell `<file>` | <name> | <first>-<last>).

The reversed files are those evidence/cycle-51/lane-b/rev_compare.py leaves in <scratch-dir>/tree: contract 3's substitutions
undone, then `moon fmt`. Unlike evidence/cycle-53/lane-b-m06/m06/hunks.py this compares with the baseline itself, so it also holds
for a file an earlier step of M-06 changed, and for declarations renamed since.

usage: python3 -I class_b.py <scratch-dir of rev_compare.py> <file>...     (from the repository root)"""
import re, subprocess, sys
from pathlib import Path

TREE, FILES = Path(sys.argv[1]) / "tree", sys.argv[2:]
doc = Path("docs/write-surface-closure/test-changes.md").read_text()
listed = {}
for title, sec in re.findall(r"(?ms)^### (M-06 第 \(\d+\) 步)(.*?)(?=^##)", doc):
    for f, a, b in re.findall(r"\| `(src/[^`]+)` \| .+? \| (\d+)–(\d+) \|", sec):
        listed.setdefault(f, []).append((int(a), int(b), title[5:]))


def declarations(text):
    """(first, last, header) of every block that starts with ///|; a block ends before the next one or before a section comment."""
    out, start, head, last = [], None, "", 0
    for n, l in enumerate(text.split("\n"), 1):
        if l == "///|":
            if start: out.append((start, last, head))
            start, head = n, ""
        elif start and not head and l and not l.startswith(("///", "#")):
            head = l
        if start and l and not (l.startswith("//") and not l.startswith("///")):
            last = n
    if start: out.append((start, last, head))
    return out


total = missing = 0
for f in FILES:
    base = subprocess.run(["git", "show", "e225a67:" + f], capture_output=True, text=True, check=True).stdout
    tmp = Path(sys.argv[1]) / "baseline.mbt"
    tmp.write_text(base)
    decls = declarations(base)
    for l in subprocess.run(["diff", "-U0", str(tmp), str(TREE / f)], capture_output=True, text=True).stdout.split("\n"):
        m = re.match(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", l)
        if not m: continue
        a, c = int(m[1]), int(m[2] if m[2] is not None else 1)
        b = a + max(c, 1) - 1
        parts = [(max(a, s), min(b, e), f"{s}-{e} {h[:110]}") for s, e, h in decls if s <= b and a <= e]
        covered = {n for x, y, _ in parts for n in range(x, y + 1)}
        rest = [n for n in range(a, b + 1) if n not in covered and base.split("\n")[n - 1]]
        if rest: parts.append((rest[0], rest[-1], "comment outside the declarations"))
        for x, y, name in parts:
            total += 1
            steps = [t for s, e, t in listed.get(f, []) if s <= x and y <= e]
            missing += not steps
            print(f"{'listed ' + '、'.join(dict.fromkeys(steps)) if steps else 'MISSING'}: {f} baseline {x}-{y} in {name}")
print(f"{total} part(s), not listed: {missing}")
