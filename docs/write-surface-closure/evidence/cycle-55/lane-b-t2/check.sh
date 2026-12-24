#!/usr/bin/env bash
# The rows of this step in population.md against BASE: exactly these rows and the four of the deletion before it differ, and only in the basis;
# each row of the step has one marker, 3292a25, and each position after it names, on src/ of that commit, a line that is code (positions.py; printed).
# usage (repository root): check.sh BASE
set -uo pipefail
python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py | python3 -B -c '
import re, subprocess, sys
A = "docs/write-surface-closure/population.md"
step = {"TR-101", "TR-164", "HX-002", "HX-042", *(f"HX-{n:03}" for n in range(44, 52)), "HX-056", "HX-057", "HX-063", "HX-064", "HX-065", "HX-071", "HX-072",
        "HX-075", "HX-120", "HX-124", "SN-007"}
only_deleted = {"TR-001", "TR-113", "TR-128", "TR-129"}
old = subprocess.run(["git", "show", f"{sys.argv[1]}:{A}"], capture_output=True, text=True, check=True).stdout.split("\n")
new, bad, changed = open(A, encoding="utf-8").read().split("\n"), 0, set()
def err(*a):
    global bad
    bad += 1; print("ERROR", *a)
if len(old) != len(new): err("number of lines")
for a, b in zip(old, new):
    if a == b: continue
    r = b.split(" | ")[0][2:]; changed.add(r)
    if a.split(" | ")[:6] != b.split(" | ")[:6]: err(r, "changed outside the basis")
    if r in step and re.findall("裁定：第 (\\d+) 圈，位置取自 ([0-9a-f]+)", b) != [("55", "3292a25")]: err(r, "marker")
if changed != step | only_deleted: err("rows changed:", sorted(changed ^ (step | only_deleted)))
blocks = [x for x in sys.stdin.read().split("## ") if x.split(" ")[0] in step]
n = 0
for x in blocks:
    head, *pos = x.strip().split("\n"); pos = [p for p in pos if p.startswith("src/")]; n += len(pos)
    print("##", head); print("\n".join(pos))
    if any("\tERROR" in p for p in pos): err(head, "names no code")
if len(blocks) != len(step): err("rows with positions", len(blocks))
print(f"rows of the step {len(step)}, of the deletion {len(only_deleted)}; positions {n}; errors {bad}")
sys.exit(bad > 0)' "$1"
