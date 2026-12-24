#!/usr/bin/env bash
# The rows of this step in population.md against BASE: exactly these rows differ, HX-056 and HX-057 only in the basis, the eight others
# only in the basis and the class, which was 未归类; the counts, the line of group T7 and appendix H follow from them and are not compared here;
# each row of the step has one marker, 3292a25, and each position after it names, on src/ of that commit, a line that is code (positions.py; printed).
# usage (repository root): check.sh BASE
set -uo pipefail
python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py | python3 -B -c '
import re, subprocess, sys
A = "docs/write-surface-closure/population.md"
worded = {"HX-056", "HX-057"}
first = {"HX-066", "HX-067", "HX-068", "HX-069", "HX-070", "HX-076", "TR-072", "AD-009"}
step = worded | first
old = subprocess.run(["git", "show", f"{sys.argv[1]}:{A}"], capture_output=True, text=True, check=True).stdout.split("\n")
new, bad, changed = open(A, encoding="utf-8").read().split("\n"), 0, set()
def err(*a):
    global bad
    bad += 1; print("ERROR", *a)
rows = lambda t: {l.split(" | ")[0][2:]: l for l in t if re.match("\\| [A-Z]+-[0-9]+ \\|", l)}
old, new = rows(old), rows(new)
if list(old) != list(new): err("the rows")
for a, b in zip(old.values(), new.values()):
    if a == b: continue
    r = b.split(" | ")[0][2:]; changed.add(r)
    n = 5 if r in first else 6
    if a.split(" | ")[:n] != b.split(" | ")[:n]: err(r, "changed outside the basis")
    if r in first and a.split(" | ")[5] != "未归类": err(r, "had a class")
    if r in step and re.findall("裁定：第 (\\d+) 圈，位置取自 ([0-9a-f]+)", b) != [("55", "3292a25")]: err(r, "marker")
if changed != step: err("rows changed:", sorted(changed ^ step))
blocks = [x for x in sys.stdin.read().split("## ") if x.split(" ")[0] in step]
n = 0
for x in blocks:
    head, *pos = x.strip().split("\n"); pos = [p for p in pos if p.startswith("src/")]; n += len(pos)
    print("##", head); print("\n".join(pos))
    if any("\tERROR" in p for p in pos): err(head, "names no code")
if len(blocks) != len(step): err("rows with positions", len(blocks))
print(f"rows of the step {len(step)}; positions {n}; errors {bad}")
sys.exit(bad > 0)' "$1"
